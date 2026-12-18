/* map.h — Generic high-performance hash map (dictionary) for ClassyC
 *
 * Production-ready Map<K, V> with open-addressing + triangular probing,
 * power-of-two sizing, load factor <= 0.7, tombstone deletion, and parallel
 * dense backing arrays for keys and values.  The dense arrays give O(1)
 * indexed access (KeyAt / ValAt) and cheap insertion-ordered iteration, while
 * the index table gives O(1) keyed lookup / update / removal.
 *
 * This is the typed, type-safe sibling of the built-in heterogeneous `dict`:
 * a `dict` mixes value kinds and is keyed by strings, whereas `Map<K, V>` fixes
 * the key and value types at compile time, stores values inline (no boxing),
 * and works for any key type.
 *
 * Performance (average, good distribution):
 *   Set / Get / Contains / Remove : O(1)
 *   KeyAt / ValAt (indexed)       : O(1)
 *
 * Hashing & equality strategy (same approach as set.h):
 *   String keys are hashed and compared by content (keyed SipHash / strcmp), the
 *   same text rule as the language `==`.  Every other key type is hashed and
 *   compared by its raw value bytes.  These helpers cannot call `==`: they
 *   share one void * signature for every specialization.  `_Generic` picks
 *   the pair, so the single call site type-checks for every key K (int,
 *   double, pointers, String, small PODs, ...).
 *
 *     Map<String, V>  -> keys hashed/compared by *content* (keyed SipHash / strcmp)
 *     Map<int, V>, …  -> keys hashed/compared by *value bytes*
 *     Map<MyClass*, V>-> keys hashed/compared by *identity* (pointer bits)
 *
 * Usage:
 *   #include "map.h"
 *
 *   // Stack / value form (preferred locals — ~Map at scope exit):
 *   auto ages = Map<String, int>();
 *   // or:  Map<String, int> ages;  ages = Map... is move-only, use move
 *   ages.Set("Ada", 36);
 *   ages["Ada"] = 37;                       // works on stack Map values
 *   int a = ages["Ada"];
 *
 *   // Heap form when you need a pointer / owned binding:
 *   owned auto heap = new Map<String, int>();
 *   heap["Ada"] = 37;
 *
 *   // string -> object mapping:
 *   auto lib = Map<String, Track*>();
 *   lib.Set("Kashmir", new Track("Kashmir", 508));
 *
 * Subscript & iteration sugar (value or pointer receiver):
 *   map[k]        -> map.Get(k) / map->Get(k)
 *   map[k] = v    -> map.Set(k, v)
 *   for (auto k in map)        -> k over keys, in insertion order
 *   for (auto k, v in map)     -> k = key, v = value
 *     K and V may be by-value classes (same as List.Get for-in); loop vars are
 *     stack slots filled each iteration.  Mutate storage with GetMut/ValMut.
 *
 * Missing keys: Get(k) **throws KeyException**.  Prefer GetOr(k, fallback),
 * TryGet(k, &out), or try/catch when absence is expected.  Contains(k) /
 * ContainsKey(k) test presence without throwing.
 *
 * Memory: Stack Maps own their table; destructor runs at scope exit.
 * Heap Maps: caller owns (owned auto / defer delete / delete).
 * Where / SelectValues / SelectKeys / Copy return new heap maps the caller
 * must free (always non-owning of pointees -- does not copy ownsKeys/ownsValues).
 * Keys()/Values() return new List* the caller must free.
 * For Map of MyClass* the map owns only the pointers after ownsValues()/ownsKeys().
 * Move-only: bare assign of Map is an error; use move to transfer ownership.
 *
 * List/Map GroupBy results own the List* bucket values automatically
 * (ownsValues). Element ownership inside each bucket is still non-owning.
 * Free form `GroupBy(list, keyFn)` / UFCS `list->GroupBy(keyFn)` / ListGroupBy
 * live here to avoid a list.h↔map.h include cycle.
 *
 * Thread safety: None.
 */

#ifndef CLASSYC_MAP_H
#define CLASSYC_MAP_H

#include <stdlib.h>
#include <stdio.h>   /* snprintf for int-key ToDict */
#include <string.h>
#include <stdint.h>
#include "cy_hash.h"   /* keyed SipHash: per-table random key */
#include "list.h"   /* List<T> for Keys()/Values(); shared dict_* declarations
                      and the `dict` type for ToDict()/ToJson() */

/* ───────────────────────────── Hash helpers ───────────────────────────── */


/* The two helpers in each pair share one signature so that
 * `_Generic(key, String: strkey, default: bytes)(&key, ...)` type-checks no
 * matter which concrete type `key` ends up being after specialization. */

static inline uint64_t map_hash_bytes(const cy_hash_key* hk, const void* keyp, size_t n) {
    return cy_hash_bytes(hk, keyp, n);
}

static inline uint64_t map_hash_strkey(const cy_hash_key* hk, const void* keyp, size_t n) {
    (void)n;
    const char* s = *(const char* const*)keyp;   /* keyp points at a String */
    return cy_hash_str(hk, s);
}

static inline int map_eq_bytes(const void* a, const void* b, size_t n) {
    return memcmp(a, b, n) == 0;
}

static inline int map_eq_strkey(const void* a, const void* b, size_t n) {
    (void)n;
    const char* x = *(const char* const*)a;
    const char* y = *(const char* const*)b;
    if (x == y) return 1;
    if (x == NULL) x = "";
    if (y == NULL) y = "";
    return strcmp(x, y) == 0;
}

/* Content-aware hash / equality for a key of any specialization type. */
#define MAP_HASH(hk, k) (_Generic((k), String: map_hash_strkey, default: map_hash_bytes)((hk), &(k), sizeof(k)))
#define MAP_EQ(a, b)  (_Generic((a), String: map_eq_strkey,   default: map_eq_bytes)(&(a), &(b), sizeof(a)))

/* ───────── Grouping<K,V>: key + bucket (result of GroupBy) ────────── */
class Grouping<K, V> {
    K key;
    List<V>* items;
    Grouping(K k) {
        this->key = k;
        this->items = new List<V>();
    }
    ~Grouping() {
        if (this->items) delete this->items;
    }
    K Key() { return this->key; }
    List<V>* Values() { return this->items; }
    int Count() { return this->items->Count(); }
};

/* ───────────────────────────── Map<K, V> ───────────────────────────── */

class Map<K, V> {
    /* Parallel dense arrays of entries, in insertion order.  Remove leaves
     * a hole (as CPython's compact dict does) so order survives and Remove
     * stays O(1): entries occupy [0, top), `holes` of them dead (dead[i]),
     * and `count` is the live count.  compact() squeezes the holes out; it
     * runs before any positional access (KeyAt/ValAt/ValMut, for-in, the
     * bulk methods; gen.c open-codes those and calls it when holes != 0)
     * and when the arrays fill up. */
    K*   keys;
    V*   vals;
    int  count;
    int  capacity;
    int  top;
    int  holes;
    unsigned char* dead;

    /* Hash table: stores indices into keys[]/vals[], or -1 (empty) / -2 (tombstone). */
    int* table;
    cy_hash_key _hkey;  /* this table's random SipHash key (cy_hash.h) */
    int  table_cap;   /* always a power of two */
    int  used;        /* live + tombstones */
    int  _owns_keys;  /* delete pointer keys on dtor: 1 = .OwnsKeys(), 2 = Map<owned K*, V> */
    int  _owns_vals;  /* delete pointer values on dtor: 1 = .OwnsValues(), 2 = Map<K, owned V*> */

    /* ───────────────────── Internal helpers ───────────────────── */

    /* Find the table slot for `key`:
     *   · if the key is present, the slot whose table entry indexes it
     *   · otherwise the first empty slot (-1), or the first tombstone (-2)
     *     along the probe chain (so inserts can reuse tombstones)
     * Load factor is capped below 1, so a free/tomb slot always exists. */
    int find_slot(K key) const {
        uint64_t h = MAP_HASH(&this->_hkey, key);
        int mask = this->table_cap - 1;
        int i = (int)(h & (uint64_t)mask);
        int step = 1;
        int first_tomb = -1;
        for (;;) {
            int idx = this->table[i];
            if (idx == -1)
                return first_tomb >= 0 ? first_tomb : i;            /* free */
            if (idx == -2) {
                if (first_tomb < 0) first_tomb = i;                 /* reusable */
            } else if (MAP_EQ(*(this->keys + (idx)), key)) {
                return i;                                          /* found */
            }
            i = (i + step) & mask;                                  /* triangular probe */
            step++;
        }
    }

    /* Dense index of `key`, or a negative sentinel if absent (-1 empty / -2 tomb). */
    int find_index(K key) const {
        if (this->table_cap == 0) return -1;
        int slot = this->find_slot(key);
        return this->table[slot];
    }

    void grow_table() {
        int old_cap = this->table_cap;
        int* old = this->table;

        /* Double only when live entries need it; a table full of tombstones
         * (repeated Add / Remove) is rehashed at the same size. */
        this->table_cap = old_cap == 0 ? 16 : (this->count + 1) * 10 < old_cap * 7 / 2 ? old_cap : old_cap * 2;
        this->table = (int*)malloc(sizeof(int) * this->table_cap);
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;

        /* Rehash live entries only; tombstones evaporate. */
        this->used = 0;
        for (int i = 0; i < old_cap; i++) {
            int idx = old[i];
            if (idx >= 0) {
                int slot = this->find_slot(*(this->keys + (idx)));
                this->table[slot] = idx;
                this->used++;
            }
        }
        if (old) free((void*)old);
    }

    /* Squeeze out removed entries, keeping order, and rebuild the table. */
    void compact() {
        if (this->holes == 0) return;
        int j = 0;
        for (int i = 0; i < this->top; i++) {
            if (*(this->dead + i)) { *(this->dead + i) = 0; continue; }
            if (i != j) {
                memcpy((void*)(this->keys + j), (void*)(this->keys + i), sizeof(K));
                memcpy((void*)(this->vals + j), (void*)(this->vals + i), sizeof(V));
            }
            j++;
        }
        if (this->top > j) {
            memset((void*)(this->keys + j), 0, sizeof(K) * (this->top - j));
            memset((void*)(this->vals + j), 0, sizeof(V) * (this->top - j));
        }
        this->top = j;
        this->holes = 0;
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;
        this->used = 0;
        for (int i = 0; i < j; i++) {
            int slot = this->find_slot(*(this->keys + i));
            this->table[slot] = i;
            this->used++;
        }
    }

    /* Keep the table below a 0.7 load factor (integer math: used+1 >= cap*0.7).
     * Full arrays with holes are compacted rather than grown. */
    void ensure_table() {
        /* A Map / Set class field is zero-initialized, not constructed:
           set it up on first insert (hash key, storage, owned flags). */
        if (this->capacity == 0) this->init_storage(4);
        if (this->holes > 0 && this->top == this->capacity) this->compact();
        if (this->table_cap == 0 || (this->used + 1) * 10 >= this->table_cap * 7)
            this->grow_table();
    }

    /* Dense keys/vals use *(ptr + i), never ptr[i]: when V is List/Map/Set,
     * V* is a pointer-to-collection and vals[i] would lower to Get() sugar.
     * Capacity is zeroed so move-assign ~V on empty slots is a no-op. */
    void init_storage(int cap) {
        this->_hkey    = cy_hash_new_key();
        this->count    = 0;
        this->capacity = cap > 4 ? cap : 4;
        this->keys     = (K*)malloc(sizeof(K) * this->capacity);
        this->vals     = (V*)malloc(sizeof(V) * this->capacity);
        if (this->keys) memset((void*)this->keys, 0, sizeof(K) * this->capacity);
        if (this->vals) memset((void*)this->vals, 0, sizeof(V) * this->capacity);
        this->_owns_keys = __owns(0) ? 2 : 0;   /* Map<owned K*, V> */
        this->_owns_vals = __owns(1) ? 2 : 0;   /* Map<K, owned V*> */
        this->top   = 0;
        this->holes = 0;
        this->dead  = (unsigned char*)calloc((size_t)this->capacity, 1);

        this->table_cap = 16;
        while (this->table_cap < this->capacity * 2) this->table_cap *= 2;
        this->table = (int*)malloc(sizeof(int) * this->table_cap);
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;
        this->used = 0;
    }

    /* ───────────────────── Constructors / destructor ───────────────────── */

    Map() {
        this->init_storage(4);
    }

    Map(int initialCapacity) {
        this->init_storage(initialCapacity);
    }

    /* Destroy each live key and value, then release the backing buffers.
     *
     * __destroy(x) is a compiler intrinsic: for a by-value class element type
     * with a destructor it runs that destructor on x; for scalars, String, and
     * pointer element types it expands to nothing.  This is what makes
     * `delete map` (or a Map on a `defer delete`) reclaim its by-value class
     * keys/values — owned storage dies with the owner.
     *
     * is_pointer<K>() / is_pointer<V>() are compiler intrinsics returning 1 for
     * pointer types. Combined with the _owns_keys / _owns_vals flags (set via
     * ownsValues() / ownsKeys()), this deletes owned pointer keys/values too. */
    ~Map() {
        for (int i = 0; i < this->top; i++) {
            if (*(this->dead + i)) continue;
            if ((this->_owns_keys || __owns(0)) && is_pointer<K>()) delete *(this->keys + i);
            else                                     __destroy(*(this->keys + i));
            if ((this->_owns_vals || __owns(1)) && is_pointer<V>()) delete *(this->vals + i);
            else                                     __destroy(*(this->vals + i));
        }
        if (this->keys)  free((void*)this->keys);
        if (this->vals)  free((void*)this->vals);
        if (this->table) free((void*)this->table);
        if (this->dead)  free((void*)this->dead);
    }

    /* ───────────────────── Accessors ───────────────────── */

    int Count()    const { return this->count; }
    int Capacity() const { return this->capacity; }
    int IsEmpty()  const { return this->count == 0; }

    /* OwnsValues(): mark this map as owner of its pointer values.
     * Usage: Map<String, Track*>* m = new Map<String, Track*>().OwnsValues();
     * When the map is deleted, it also deletes each V* value. Returns this. */
    Map<K, V>* OwnsValues() {
        this->_owns_vals = 1;
        return this;
    }

    /* OwnsKeys(): mark this map as owner of its pointer keys (rare; keys are
     * usually String/int). When deleted, it also deletes each K* key. Returns this. */
    Map<K, V>* OwnsKeys() {
        this->_owns_keys = 1;
        return this;
    }

    /* Owns(): own both keys and values. Returns this. */
    Map<K, V>* Owns() {
        this->_owns_keys = 1;
        this->_owns_vals = 1;
        return this;
    }

    /* A Map with owned keys or values converts to the plain Map<K, V>* for
     * code that only reads it; adding or removing through that view would
     * mix borrowed and owned pointers (see List._view_write). */
    void _view_write() {
        throw new InvalidOperationException(
            "an owning Map can't be changed through a non-owning Map view");
    }

    /* True if `key` is present.  C# Dictionary vocabulary. */
    bool Contains(K key) const { return this->find_index(key) >= 0; }

    /* Alias for Contains — same as C# ContainsKey. */
    bool ContainsKey(K key) const { return this->Contains(key); }

    /* Value for `key`.
     * throws KeyException if the key is absent.
     * Callers that want silent fallback should use GetOr() or TryGet(). */
    V Get(K key) const {
        int idx = this->find_index(key);
        if (idx >= 0) return __share(*(this->vals + idx)); /* Copy rewrite for move-only V */
        throw new KeyException("missing key in Map");
        V zero;
        memset((void*)&zero, 0, sizeof(V));
        return zero;
    }

    /* Value for `key`, or `fallback` if absent. */
    V GetOr(K key, V fallback) const {
        int idx = this->find_index(key);
        if (idx >= 0) return __share(*(this->vals + idx));
        return fallback;
    }

    /* Fast C++-style lookup.  Returns true and writes *out if present;
     * returns false (leaves *out untouched) if absent.  No exception.
     * Move-only V: storage assign rewrites to deep Copy(). */
    bool TryGet(K key, V* out) const {
        if (out == NULL) return false;
        int idx = this->find_index(key);
        if (idx >= 0) {
            *out = *(this->vals + idx);
            return true;
        }
        return false;
    }

    /* Insertion-ordered indexed access (powers for-in and KeyAt/ValAt loops).
     * Throws OutOfBoundsException if index is not in [0, Count()). */
    K KeyAt(int index) const {
        if (this->holes) this->compact();
        if (index < 0 || index >= this->count)
            throw new OutOfBoundsException("Map.KeyAt oob");
        return __share(*(this->keys + index));
    }
    V ValAt(int index) const {
        if (this->holes) this->compact();
        if (index < 0 || index >= this->count)
            throw new OutOfBoundsException("Map.ValAt oob");
        return __share(*(this->vals + index));
    }

    /* Pointer into the dense value array — mutate class values in place
     * (Get/ValAt return copies).  Invalidated by rehash/growth. */
    V* ValMut(int index) __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        if (index < 0 || index >= this->count)
            throw new OutOfBoundsException("Map.ValMut oob");
        return this->vals + index;
    }

    /* Lookup + mut pointer.  Throws KeyException if missing (same as Get) so
     * [] GetMut-lvalue never builds a MEM op from a null pointer. */
    V* GetMut(K key) __mirc_attribute__((da_ignore)) {
        int idx = this->find_index(key);
        if (idx < 0) throw new KeyException("Map.GetMut missing key");
        return this->vals + idx;
    }

    /* Destroy one key slot (by-value dtor, owned pointer delete, or
     * heap-copied String key release). */
    void destroy_key_at(int i) {
        const char* kt = nameof<K>();
        int k_is_str = strcmp(kt, "char") == 0; /* String keys: __destroy below */
        if (k_is_str) {
            void* stored = NULL;
            memcpy(&stored, (void*)(this->keys + i), sizeof(K));
            if (stored != NULL) free(stored);
        }
        if ((this->_owns_keys || __owns(0)) && is_pointer<K>() && !k_is_str) delete *(this->keys + i);
        else                                                  __destroy(*(this->keys + i));
    }

    /* Destroy one value slot. */
    void destroy_val_at(int i) {
        if ((this->_owns_vals || __owns(1)) && is_pointer<V>()) delete *(this->vals + i);
        else                                     __destroy(*(this->vals + i));
    }

    /* ───────────────────── Mutation ───────────────────── */

    /* Insert a provably-absent key at a slot already found by find_slot().
     * Caller contract: ensure_table() ran *before* the find_slot() that
     * produced `slot`, and nothing rehashed since.  Single-probe primitive
     * shared by Set / TryAdd / GetOrAdd / GroupBy (GEN-OPT-RESEARCH.md R3).
     * Returns 1 (always inserts). */
    int insert_new_at(int slot, K key, V val) {
        int idx = this->table[slot];    /* -1 empty or -2 tombstone */
        if (this->top == this->capacity) {
            int old_cap = this->capacity;
            this->capacity = this->capacity > 0 ? this->capacity * 2 : 4;
            this->keys = (K*)realloc((void*)this->keys, sizeof(K) * this->capacity);
            this->vals = (V*)realloc((void*)this->vals, sizeof(V) * this->capacity);
            this->dead = (unsigned char*)realloc((void*)this->dead, (size_t)this->capacity);
            if (this->dead) memset((void*)(this->dead + old_cap), 0, (size_t)(this->capacity - old_cap));
            if (this->keys)
                memset((void*)(this->keys + old_cap), 0, sizeof(K) * (this->capacity - old_cap));
            if (this->vals)
                memset((void*)(this->vals + old_cap), 0, sizeof(V) * (this->capacity - old_cap));
        }
        int n = this->top;
        const char* kt = nameof<K>();
        int k_is_str = strcmp(kt, "char") == 0; /* String keys: __adopt below */
        if (k_is_str) {
            void* key_ptr = NULL;
            memcpy(&key_ptr, &key, sizeof(K));
            void* copied = key_ptr != NULL ? (void*)strdup((const char*)key_ptr) : NULL;
            memcpy((void*)(this->keys + n), &copied, sizeof(K));
        } else {
            *(this->keys + n) = key;
            __adopt(*(this->keys + n));
        }
        *(this->vals + n) = move val;
        __adopt(*(this->vals + n));
        this->count++;
        this->top++;

        /* idx is -1 (empty) or -2 (tombstone).  `used` counts live+tomb:
         * reclaiming a tomb does not change used; claiming empty does. */
        this->table[slot] = n;
        if (idx == -1) this->used++;
        return 1;
    }

    /* Insert or update `key` -> `val`.  Returns 1 if a new key was inserted,
     * 0 if an existing key's value was overwritten.  On overwrite the old
     * value is destroyed (by-value dtor or owned pointer delete). */
    int Set(K key __attribute__((owned_if(0))), V val __attribute__((owned_if(1)))) {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        this->ensure_table();

        int slot = this->find_slot(key);
        int idx  = this->table[slot];
        if (idx >= 0) {                 /* existing key: overwrite value */
            /* Map<owned K*, V>: keys match by identity, so `key` is the very
               object the map already owns: nothing to release. */
            if (__owns(0)) move key;
            /* m.Set(k, m.Get(k)): the value already in the slot.  Destroying
               it first would store a dangling pointer back (an owning map
               then deletes it twice). */
            if (is_pointer<V>() && memcmp((void*)(this->vals + idx), (void*)&val, sizeof(V)) == 0) {
                if (__owns(1)) move val;
                return 0;
            }
            this->destroy_val_at(idx);
            *(this->vals + idx) = move val;
            __adopt(*(this->vals + idx));
            return 0;
        }
        return this->insert_new_at(slot, key, move val);
    }

    /* Insert only if `key` is absent.  Returns true if inserted, false if the
     * key was already present (existing value left unchanged).
     * Single probe (was Contains + Set = two). */
    bool TryAdd(K key __attribute__((owned_if(0))), V val __attribute__((owned_if(1)))) {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        this->ensure_table();
        int slot = this->find_slot(key);
        if (this->table[slot] >= 0) {
            /* Not inserted: the map still took `key` and `val`.  An owned key
               is the very object the map already holds (identity); an owned
               value is released, unless it is the one already stored. */
            if (__owns(0)) move key;
            if (__owns(1)) {
                if (memcmp((void*)(this->vals + this->table[slot]), (void*)&val, sizeof(V)) != 0)
                    delete val;
                else
                    move val;
            }
            return false;
        }
        this->insert_new_at(slot, key, move val);
        return true;
    }

    /* Remove `key`.  Returns 1 if removed, 0 if not present.  Destroys the
     * removed key and value (by-value / .ownsKeys/.ownsValues). */
    int Remove(K key) {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        if (this->table_cap == 0) return 0;
        int slot = this->find_slot(key);
        int idx  = this->table[slot];
        if (idx < 0) return 0;

        this->destroy_key_at(idx);
        this->destroy_val_at(idx);

        /* Leave a hole: later entries keep their places, so iteration stays
         * in insertion order (bugs/045).  Trailing holes are trimmed now;
         * the rest go at the next compact(). */
        memset((void*)(this->keys + idx), 0, sizeof(K));
        memset((void*)(this->vals + idx), 0, sizeof(V));
        *(this->dead + idx) = 1;
        this->holes++;
        this->count--;
        while (this->top > 0 && *(this->dead + (this->top - 1))) {
            *(this->dead + (this->top - 1)) = 0;
            this->top--;
            this->holes--;
        }

        this->table[slot] = -2;   /* tombstone (used already counted this slot) */
        return 1;
    }

    /* Drop all entries, destroying keys/values first. */
    void Clear() {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        for (int i = 0; i < this->top; i++) {
            if (*(this->dead + i)) { *(this->dead + i) = 0; continue; }
            this->destroy_key_at(i);
            this->destroy_val_at(i);
        }
        this->count = 0;
        this->top   = 0;
        this->holes = 0;
        this->used  = 0;
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;
    }

    /* ───────────────────── Accessors (extended) ───────────────────── */
    /* Value for `key`, inserting `fallback` when absent.  Single probe on
     * both hit and miss paths (was find_index + Set = two on miss). */
    V GetOrAdd(K key __attribute__((owned_if(0))), V fallback __attribute__((owned_if(1))))
        __mirc_attribute__((da_ignore)) {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        this->ensure_table();
        int slot = this->find_slot(key);
        int idx = this->table[slot];
        if (idx >= 0) {
            /* `fallback` isn't needed: an owning map releases it (as TryAdd) */
            if (__owns(0)) move key;
            if (__owns(1)) {
                if (memcmp((void*)(this->vals + idx), (void*)&fallback, sizeof(V)) != 0)
                    delete fallback;
                else
                    move fallback;
            }
            return __share(*(this->vals + (idx)));
        }
        this->insert_new_at(slot, key, move fallback);
        return __share(*(this->vals + (this->top - 1)));
    }
    /* True if any value equals `val`.  String values compare by content (MAP_EQ),
     * matching key equality and C# Dictionary.ContainsValue for strings. */
    bool ContainsValue(V val) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        for (int i = 0; i < this->count; i++)
            if (MAP_EQ(*(this->vals + (i)), val)) return true;
        return false;
    }
    int AddOrUpdate(K key __attribute__((owned_if(0))), V val __attribute__((owned_if(1))),
                    V(*updater)(V)) __mirc_attribute__((da_ignore)) {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        int idx = this->find_index(key);
        if (idx >= 0) {
            /* idx is a raw entry index (holes included), so read it
             * directly; __share deep-copies a move-only V. */
            V cur = __share(*(this->vals + (idx)));
            V updated = updater(cur);
            if (__owns(0)) move key;
            if (__owns(1)) {          /* `val` isn't needed unless the updater returned it */
                if (memcmp((void*)(this->vals + idx), (void*)&val, sizeof(V)) != 0
                    && memcmp((void*)&updated, (void*)&val, sizeof(V)) != 0) delete val;
                else move val;
            }
            /* An updater that changes the value in place returns the same
               pointer: destroying it first would store a dangling pointer. */
            if (is_pointer<V>()
                && memcmp((void*)(this->vals + idx), (void*)&updated, sizeof(V)) == 0) {
                if (__owns(1)) move updated;
                return 0;
            }
            this->destroy_val_at(idx);
            *(this->vals + (idx)) = move updated;
            __adopt(*(this->vals + (idx)));
            return 0;
        }
        this->Set(move key, move val);
        return 1;
    }

    /* ───────────────────── Bulk / functional ───────────────────── */

    /* Owning maps move entries from a source with the same runtime ownership,
     * leaving it empty.  Borrowed pointers and mismatched ownership are refused
     * instead of creating two owners. */
    int _merge_moves(Map<K, V>* other, int *move_keys, int *move_vals) {
        *move_keys = is_pointer<K>() && (__owns(0) || this->_owns_keys);
        *move_vals = is_pointer<V>() && (__owns(1) || this->_owns_vals);
        if (!*move_keys && !*move_vals) return 0;
        if ((void*)other == (void*)this)
            throw new InvalidOperationException("an owning Map can't be merged with itself");
        int source_keys = is_pointer<K>() && other->_owns_keys;
        int source_vals = is_pointer<V>() && other->_owns_vals;
        if (other->Count() > 0 && (source_keys != *move_keys || source_vals != *move_vals))
            throw new InvalidOperationException(
                "an owning Map can't take borrowed or differently-owned entries from another Map");
        return 1;
    }
    void _merge_moved(Map<K, V>* other, int move_keys, int move_vals) {
        for (int i = 0; i < other->top; i++) {
            if (*(other->dead + i)) { *(other->dead + i) = 0; continue; }
            if (!move_keys) other->destroy_key_at(i);
            if (!move_vals) other->destroy_val_at(i);
            memset((void*)(other->keys + i), 0, sizeof(K));
            memset((void*)(other->vals + i), 0, sizeof(V));
            *(other->dead + i) = 0;
        }
        other->count = 0;
        other->top = 0;
        other->holes = 0;
        other->used = 0;
        for (int i = 0; i < other->table_cap; i++) other->table[i] = -1;
    }

    /* Copy all entries of `other` into this map (overwriting on key clash).
     * Returns this for chaining.  NULL `other` is a no-op. */
    Map<K, V>* Merge(Map<K, V>* other) {
        if ((is_pointer<K>() && !__owns(0) && this->_owns_keys == 2)
            || (is_pointer<V>() && !__owns(1) && this->_owns_vals == 2)) this->_view_write();
        if (!other) return this;
        int move_keys, move_vals;
        int xfer = this->_merge_moves(other, &move_keys, &move_vals);
        for (int i = 0; i < other->Count(); i++)
            this->Set(other->KeyAt(i), other->ValAt(i));
        if (xfer) this->_merge_moved(other, move_keys, move_vals);
        return this;
    }

    /* Shallow copy into a by-value map. Does not copy ownsKeys/ownsValues. */
    Map<K, V> Copy() const {
        if (this->holes) this->compact();
        auto r = Map<K, V>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++)
            r.Set(*(this->keys + (i)), *(this->vals + (i)));
        return move r;
    }

    /* ── Higher-order: Where / Any / All ─── */
    Map<K, V> Where(int(*pred)(K, V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto r = Map<K, V>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++)
            if (pred(*(this->keys + (i)), *(this->vals + (i))))
                r.Set(*(this->keys + (i)), *(this->vals + (i)));
        return move r;
    }
    Map<K, V> WhereKeys(int(*pred)(K)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto r = Map<K, V>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++)
            if (pred(*(this->keys + (i))))
                r.Set(*(this->keys + (i)), *(this->vals + (i)));
        return move r;
    }
    Map<K, V> WhereValues(int(*pred)(V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto r = Map<K, V>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++)
            if (pred(*(this->vals + (i))))
                r.Set(*(this->keys + (i)), *(this->vals + (i)));
        return move r;
    }
    int Any(int(*pred)(K, V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        for (int i = 0; i < this->count; i++)
            if (pred(*(this->keys + (i)), *(this->vals + (i)))) return 1;
        return 0;
    }
    int All(int(*pred)(K, V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        for (int i = 0; i < this->count; i++)
            if (!pred(*(this->keys + (i)), *(this->vals + (i)))) return 0;
        return 1;
    }
    Map<K, W> SelectValues<W>(W(*fn)(K, V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto r = Map<K, W>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++)
            r.Set(*(this->keys + (i)), fn(*(this->keys + (i)), *(this->vals + (i))));
        return move r;
    }
    Map<G, V> SelectKeys<G>(G(*fn)(K, V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto r = Map<G, V>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++)
            r.Set(fn(*(this->keys + (i)), *(this->vals + (i))), *(this->vals + (i)));
        return move r;
    }
    /* Group values by keySelector(k,v).  Returns Map<G, List<V>> by value —
     * nested List shells live in the map dense buffer (Phase B).  Get/ValAt
     * deep-Copy a bucket; mutate in place via GetMut/ValMut.
     * One probe per element (was Contains + Set + GetMut = three). */
    Map<G, List<V>> GroupBy<G>(G(*keySelector)(K, V)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto result = Map<G, List<V>>();
        for (int i = 0; i < this->count; i++) {
            G gk = keySelector(*(this->keys + (i)), *(this->vals + (i)));
            result.ensure_table();
            int slot = result.find_slot(gk);
            int didx = result.table[slot];
            if (didx < 0) {
                auto empty = List<V>();
                result.insert_new_at(slot, gk, move empty);
                didx = result.top - 1;
            }
            result.ValMut(didx)->Add(*(this->vals + (i)));
        }
        return move result;
    }

    /* Call action(key, value) for each entry, in insertion order. */
    void ForEach(void(*action)(K, V)) const {
        if (this->holes) this->compact();
        for (int i = 0; i < this->count; i++)
            action(*(this->keys + (i)), *(this->vals + (i)));
    }

    /* ───────────────────── Conversions ───────────────────── */

    /* Collect keys/values into by-value Lists (RAII). */
    List<K> Keys() const {
        if (this->holes) this->compact();
        auto r = List<K>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++) r.Add(*(this->keys + (i)));
        return move r;
    }

    List<V> Values() const {
        if (this->holes) this->compact();
        auto r = List<V>(this->count > 0 ? this->count : 4);
        for (int i = 0; i < this->count; i++) r.Add(*(this->vals + (i)));
        return move r;
    }

    /* Serialize to a JSON object `dict`.  Keys are read as String (intended for
     * Map<String, V>); the value is dispatched automagically over V at compile
     * time via nameof<V>(): int/long/short -> number, double/float -> number,
     * String -> string, dict -> passthrough, anything else -> null.  Each value
     * is read through a typed pointer (`*(int*)&v`, `*(double*)&v`, ...) so the
     * generic body type-checks for every V and only the matched branch runs.
     *
     *   dict cfg = settings->ToDict();   // {"limit":10,"name":"prod"}
     */
    dict ToDict() const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        dict obj = dict_create_object();
        const char* kt = nameof<K>();
        int k_is_str = (strcmp(kt, "String") == 0 || strcmp(kt, "char") == 0);
        int k_is_int = (strcmp(kt, "int") == 0 || strcmp(kt, "short") == 0
                       || strcmp(kt, "long") == 0 || strcmp(kt, "unsigned") == 0
                       || strcmp(kt, "bool") == 0);
        if (!k_is_str && !k_is_int) return obj;
        const char* vt = nameof<V>();
        for (int i = 0; i < this->count; i++) {
            V* p = (this->vals + (i));
            dict dv;
            if (strcmp(vt, "String") == 0 || strcmp(vt, "char") == 0)
                dv = dict_create_string(*(char**)p);
            else if (strcmp(vt, "double") == 0)
                dv = dict_create_number(*(double*)p);
            else if (strcmp(vt, "float") == 0)
                dv = dict_create_number((double)*(float*)p);
            else if (strcmp(vt, "long") == 0)
                dv = dict_create_int64(*(long*)p);
            else if (strcmp(vt, "short") == 0)
                dv = dict_create_int64((long)*(short*)p);
            else if (strcmp(vt, "int") == 0 || strcmp(vt, "unsigned") == 0
                     || strcmp(vt, "bool") == 0)
                dv = dict_create_int64((long)*(int*)p);
            else if (strcmp(vt, "dict") == 0)
                dv = *(dict*)p;
            else
                dv = dict_create_null();
            const char* kstr;
            char keybuf[64];
            if (k_is_str) {
                kstr = *(char**)(this->keys + (i));
            } else {
                long kv = 0;
                if (strcmp(kt, "long") == 0) kv = *(long*)(this->keys + (i));
                else if (strcmp(kt, "short") == 0) kv = (long)*(short*)(this->keys + (i));
                else kv = (long)*(int*)(this->keys + (i));
                snprintf(keybuf, sizeof(keybuf), "%ld", kv);
                kstr = keybuf;
            }
            dict_object_set(obj, (char*)kstr, dv);
        }
        return obj;
    }

    /* Serialize to a JSON object String (e.g. {"a":1,"b":2}).  Builds a
     * transient dict via ToDict(), serializes it, then frees it.  Intended for
     * Map<String, scalar V>; for Map<String, dict> serialize ToDict() yourself
     * (ToJson() would free the referenced value dicts). */
    String ToJson() const {
        dict obj = this->ToDict();
        String j = obj.Json();
        dict_destroy(obj);
        return j;
    }

    /* C# / f-string friendly alias.  Must sit after ToJson() so the body can
     * call it (method order matters in ClassyC generics). */
    String ToString() const { return this->ToJson(); }

};

/* List.GroupBy as a free generic function (method form via UFCS).
 * Returns Map<G, List<T>> by value (nested List shells, not List*).
 *   auto g = nums.GroupBy(parity);
 *   auto g = GroupBy(&nums, keyFn);
 *   auto g = ListGroupBy(&nums, keyFn);
 * Buckets: Get/ValAt → deep Copy(); mutate with GetMut/ValMut.
 * One probe per element (was Contains + Set + GetMut = three).
 */
Map<G, List<T>> GroupBy<T, G>(List<T>* self, G(*keySelector)(T))
    __mirc_attribute__((da_ignore)) {
    auto result = Map<G, List<T>>();
    if (self) {
        for (int i = 0; i < self->Count(); i++) {
            T item = self->Get(i);
            G gk = keySelector(item);
            result.ensure_table();
            int slot = result.find_slot(gk);
            int didx = result.table[slot];
            if (didx < 0) {
                auto empty = List<T>();
                result.insert_new_at(slot, gk, move empty);
                didx = result.top - 1;
            }
            result.ValMut(didx)->Add(item);
        }
    }
    return move result;
}

/* Compat alias of GroupBy (pre-UFCS name).  Duplicates the body: a monomorph
 * of one free generic cannot call another free generic's specialization
 * (unresolved reference in __genfn_ListGroupBy_* — val-032). */
Map<G, List<T>> ListGroupBy<T, G>(List<T>* self, G(*keySelector)(T))
    __mirc_attribute__((da_ignore)) {
    auto result = Map<G, List<T>>();
    if (self) {
        for (int i = 0; i < self->Count(); i++) {
            T item = self->Get(i);
            G gk = keySelector(item);
            result.ensure_table();
            int slot = result.find_slot(gk);
            int didx = result.table[slot];
            if (didx < 0) {
                auto empty = List<T>();
                result.insert_new_at(slot, gk, move empty);
                didx = result.top - 1;
            }
            result.ValMut(didx)->Add(item);
        }
    }
    return move result;
}

#endif /* CLASSYC_MAP_H */
