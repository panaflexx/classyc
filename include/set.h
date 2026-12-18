/* set.h — Generic high-performance hash set for ClassyC
 *
 * Production-ready Set<T> with open-addressing + triangular probing,
 * power-of-two sizing, load factor <= 0.7, tombstone deletion, and a
 * dense live-element backing array for O(1) indexed access and cheap
 * iteration compatible with `for (auto x in set)`.
 *
 * Performance (average, good distribution):
 *   Add / Remove / Contains : O(1)
 *   Iteration (Count/Get)   : O(1) per element
 *
 * Hashing & equality strategy:
 *   String values are hashed and compared by content (keyed SipHash / strcmp), the
 *   same text rule as the language `==`.  Every other type is hashed and
 *   compared by its raw value bytes.  These helpers cannot call `==`: they
 *   share one void * signature for every specialization.  `_Generic` picks
 *   the pair, so the single call site type-checks for every T (int, double,
 *   pointers, String, small PODs, ...).
 *
 * Usage:
 *   #include "set.h"
 *   Set<int>* s = new Set<int>{1, 2, 3};
 *   s->Add(42);
 *   if (s->Contains(42)) ...
 *   for (auto v in s) printf("%d\n", v);
 *   defer delete s;
 *
 * Memory: Caller owns via `defer delete`. Union/Intersect/Difference/Filter
 * return new heap sets the caller must free.
 *
 * Thread safety: None.
 */

#ifndef CLASSYC_SET_H
#define CLASSYC_SET_H

#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "cy_hash.h"   /* keyed SipHash: per-table random key */

/* ───────────────────────────── Hash helpers ───────────────────────────── */


/* The two hash/equality helpers in each pair share one signature so that
 * `_Generic(key, String: strkey, default: bytes)(&key, ...)` type-checks no
 * matter which concrete type `key` ends up being after specialization. */

static inline uint64_t set_hash_bytes(const cy_hash_key* hk, const void* keyp, size_t n) {
    return cy_hash_bytes(hk, keyp, n);
}

static inline uint64_t set_hash_strkey(const cy_hash_key* hk, const void* keyp, size_t n) {
    (void)n;
    const char* s = *(const char* const*)keyp;   /* keyp points at a String */
    return cy_hash_str(hk, s);
}

static inline int set_eq_bytes(const void* a, const void* b, size_t n) {
    return memcmp(a, b, n) == 0;
}

static inline int set_eq_strkey(const void* a, const void* b, size_t n) {
    (void)n;
    const char* x = *(const char* const*)a;
    const char* y = *(const char* const*)b;
    if (x == y)               return 1;
    if (x == NULL || y == NULL) return 0;
    return strcmp(x, y) == 0;
}

/* Content-aware hash / equality for a key of any specialization type. */
#define SET_HASH(hk, k) (_Generic((k), String: set_hash_strkey, default: set_hash_bytes)((hk), &(k), sizeof(k)))
#define SET_EQ(a, b)  (_Generic((a), String: set_eq_strkey,   default: set_eq_bytes)(&(a), &(b), sizeof(a)))

/* ───────────────────────────── Set<T> ───────────────────────────── */

class Set<T> {
    /* Dense array of elements in insertion order (for O(1) Get + for-in).
     * Remove leaves a hole, as in Map (see map.h): elements occupy
     * [0, top), `holes` of them dead (dead[i]); `count` is the live count;
     * compact() runs before positional access and when the array fills. */
    T*   dense;
    int  count;
    int  capacity;
    int  top;
    int  holes;
    unsigned char* dead;

    /* Hash table: stores indices into dense[], or -1 (empty) / -2 (tombstone) */
    int* table;
    cy_hash_key _hkey;  /* this table's random SipHash key (cy_hash.h) */
    int  table_cap;   /* always a power of two */
    int  used;        /* live + tombstones */
    int  _owns_ptrs;  /* delete pointer elements on dtor: 1 = .Owns(), 2 = Set<owned T*> */

    /* ───────────────────── Internal helpers ───────────────────── */

    /* Find the table slot for `key`: either the slot already holding an equal
     * element, or the first empty slot at which it would be inserted. The table
     * never reaches 100% occupancy, so an empty (-1) slot always exists and the
     * probe loop terminates. */
    int find_slot(T key) const {
        uint64_t h = SET_HASH(&this->_hkey, key);
        int mask = this->table_cap - 1;
        int i = (int)(h & (uint64_t)mask);
        int step = 1;
        for (;;) {
            int idx = this->table[i];
            if (idx == -1) return i;                          /* empty */
            if (idx >= 0 && SET_EQ(this->dense[idx], key)) return i; /* found */
            i = (i + step) & mask;                            /* triangular probe */
            step++;
        }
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
                int slot = this->find_slot(this->dense[idx]);
                this->table[slot] = idx;
                this->used++;
            }
        }
        if (old) free((void*)old);
    }

    /* Squeeze out removed elements, keeping order, and rebuild the table. */
    void compact() {
        if (this->holes == 0) return;
        int j = 0;
        for (int i = 0; i < this->top; i++) {
            if (*(this->dead + i)) { *(this->dead + i) = 0; continue; }
            if (i != j) memcpy((void*)(this->dense + j), (void*)(this->dense + i), sizeof(T));
            j++;
        }
        if (this->top > j) memset((void*)(this->dense + j), 0, sizeof(T) * (this->top - j));
        this->top = j;
        this->holes = 0;
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;
        this->used = 0;
        for (int i = 0; i < j; i++) {
            int slot = this->find_slot(*(this->dense + i));
            this->table[slot] = i;
            this->used++;
        }
    }

    /* Keep the table below a 0.7 load factor (integer math: used+1 >= cap*0.7).
     * A full array with holes is compacted rather than grown. */
    void ensure_table() {
        /* A Map / Set class field is zero-initialized, not constructed:
           set it up on first insert (hash key, storage, owned flags). */
        if (this->capacity == 0) this->init_storage(4);
        if (this->holes > 0 && this->top == this->capacity) this->compact();
        if (this->table_cap == 0 || (this->used + 1) * 10 >= this->table_cap * 7)
            this->grow_table();
    }

    void init_storage(int cap) {
        this->_hkey    = cy_hash_new_key();
        this->count    = 0;
        this->capacity = cap > 4 ? cap : 4;
        this->dense    = (T*)malloc(sizeof(T) * this->capacity);
        this->_owns_ptrs = __owns(0) ? 2 : 0;   /* Set<owned T*> */
        this->top   = 0;
        this->holes = 0;
        this->dead  = (unsigned char*)calloc((size_t)this->capacity, 1);

        this->table_cap = 16;
        while (this->table_cap < this->capacity * 2) this->table_cap *= 2;
        this->table = (int*)malloc(sizeof(int) * this->table_cap);
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;
        this->used = 0;
    }

    /* ───────────────────── Constructors ───────────────────── */

    Set() {
        this->init_storage(4);
    }

    Set(int initialCapacity) {
        this->init_storage(initialCapacity);
    }

    /* Destroy each live element, then release the backing buffers.
     *
     * __destroy(x) is a compiler intrinsic: for a by-value class element type
     * with a destructor it runs that destructor on x; for scalars, String, and
     * pointer element types it expands to nothing.  This is what makes
     * `delete set` (or a Set on a `defer delete`) reclaim its by-value class
     * elements — owned storage dies with the owner.
     *
     * is_pointer<T>() is a compiler intrinsic that returns 1 if T is a pointer
     * type. Combined with the _owns_ptrs flag (set via owns()), this deletes
     * owned pointer elements automatically. */
    /* Destroy element i: delete an owned pointer, else free what a by-value
     * element owns. */
    void destroy_at(int i) {
        if ((this->_owns_ptrs || __owns(0)) && is_pointer<T>()) delete *(this->dense + i);
        else __destroy(*(this->dense + i));
    }

    ~Set() {
        for (int i = 0; i < this->top; i++)
            if (!*(this->dead + i)) this->destroy_at(i);
        if (this->dense) free((void*)this->dense);
        if (this->table) free((void*)this->table);
        if (this->dead)  free((void*)this->dead);
    }

    /* ───────────────────── Core API ───────────────────── */

    int  Count()    const { return this->count; }
    int  Capacity() const { return this->capacity; }
    int  IsEmpty()  const { return this->count == 0; }

    /* Owns(): mark this set as the owner of its pointer elements.
     * Usage: Set<Track*>* s = new Set<Track*>().Owns();
     * When the set is deleted, it also deletes each T* element. Returns this. */
    Set<T>* Owns() {
        this->_owns_ptrs = 1;
        return this;
    }

    /* Set<owned T*> converts to Set<T*>* for code that only reads it;
     * adding or removing through that view would mix borrowed and owned
     * pointers (see List._view_write). */
    void _view_write() {
        throw new InvalidOperationException(
            "an owning Set<owned T*> can't be changed through a Set<T*>* view");
    }

    int Contains(T item) const {
        if (this->table_cap == 0) return 0;
        int slot = this->find_slot(item);
        return this->table[slot] >= 0 ? 1 : 0;
    }

    /* Returns 1 if newly inserted, 0 if already present. */
    int Add(T item __attribute__((owned_if(0)))) {
        if (is_pointer<T>() && !__owns(0) && this->_owns_ptrs == 2) this->_view_write();
        this->ensure_table();

        int slot = this->find_slot(item);
        if (this->table[slot] >= 0) {           /* duplicate */
            /* Set<owned T*>: pointers match by identity, so this is the very
               object the set already owns: nothing to release. */
            if (__owns(0)) move item;
            return 0;
        }

        if (this->top == this->capacity) {
            int old_cap = this->capacity;
            this->capacity = this->capacity > 0 ? this->capacity * 2 : 4;
            this->dense = (T*)realloc((void*)this->dense, sizeof(T) * this->capacity);
            this->dead = (unsigned char*)realloc((void*)this->dead, (size_t)this->capacity);
            if (this->dead) memset((void*)(this->dead + old_cap), 0, (size_t)(this->capacity - old_cap));
        }
        int idx = this->top;
        *(this->dense + idx) = move item;
        __adopt(*(this->dense + idx));
        this->count++;
        this->top++;

        this->table[slot] = idx;
        this->used++;
        return 1;
    }

    /* Array-view constructor (also used by `new Set<T>(arr)` and `arr.ToSet()`):
     * `items` is a bare T* whose element count is recovered via items.count().
     * Defined here, after Add(), because a method may only call methods that
     * are declared earlier in the class body. */
    Set(T* items) {
        int n = items.count();
        this->init_storage(n > 0 ? n : 4);
        for (int i = 0; i < n; i++) this->Add(items[i]);
    }

    /* Returns 1 if removed, 0 if not found. */
    int Remove(T item) {
        if (is_pointer<T>() && !__owns(0) && this->_owns_ptrs == 2) this->_view_write();
        if (this->table_cap == 0) return 0;
        int slot = this->find_slot(item);
        int idx = this->table[slot];
        if (idx < 0) return 0;

        this->destroy_at(idx);

        /* Leave a hole so the survivors keep insertion order (bugs/045);
         * trailing holes are trimmed now, the rest at the next compact(). */
        memset((void*)(this->dense + idx), 0, sizeof(T));
        *(this->dead + idx) = 1;
        this->holes++;
        this->count--;
        while (this->top > 0 && *(this->dead + (this->top - 1))) {
            *(this->dead + (this->top - 1)) = 0;
            this->top--;
            this->holes--;
        }

        this->table[slot] = -2;   /* tombstone */
        return 1;
    }

    T Get(int index) const {
        if (this->holes) this->compact();
        return __share(this->dense[index]);
    }
    T First() const {
        if (this->holes) this->compact();
        return __share(this->dense[0]);
    }
    T Last() const {
        if (this->holes) this->compact();
        return __share(this->dense[this->count - 1]);
    }

    void Clear() {
        if (is_pointer<T>() && !__owns(0) && this->_owns_ptrs == 2) this->_view_write();
        for (int i = 0; i < this->top; i++)
            if (!*(this->dead + i)) this->destroy_at(i);
        if (this->dense && this->top > 0) memset((void*)this->dense, 0, sizeof(T) * this->top);
        if (this->dead && this->top > 0) memset((void*)this->dead, 0, (size_t)this->top);
        this->count = 0;
        this->top   = 0;
        this->holes = 0;
        this->used  = 0;
        for (int i = 0; i < this->table_cap; i++) this->table[i] = -1;
    }

    /* ───────────────────── Set operations ───────────────────── */

    Set<T> Union(Set<T>* other) const {
        if (this->holes) this->compact();
        auto r = Set<T>(this->count + other->Count());
        for (int i = 0; i < this->count; i++)        r.Add(this->dense[i]);
        for (int i = 0; i < other->Count(); i++)     r.Add(other->Get(i));
        return move r;
    }

    Set<T> Intersect(Set<T>* other) const {
        if (this->holes) this->compact();
        auto r = Set<T>(this->count);
        for (int i = 0; i < this->count; i++) {
            T v = this->dense[i];
            if (other->Contains(v)) r.Add(v);
        }
        return move r;
    }

    Set<T> Difference(Set<T>* other) const {
        if (this->holes) this->compact();
        auto r = Set<T>(this->count);
        for (int i = 0; i < this->count; i++) {
            T v = this->dense[i];
            if (!other->Contains(v)) r.Add(v);
        }
        return move r;
    }

    int IsSubsetOf(Set<T>* other) const {
        if (this->holes) this->compact();
        if (this->count > other->Count()) return 0;
        for (int i = 0; i < this->count; i++)
            if (!other->Contains(this->dense[i])) return 0;
        return 1;
    }

    int Equals(Set<T>* other) const {
        if (this->holes) this->compact();
        if (this->count != other->Count()) return 0;
        for (int i = 0; i < this->count; i++)
            if (!other->Contains(this->dense[i])) return 0;
        return 1;
    }

    /* ───────────────────── Higher-order ───────────────────── */

    void ForEach(void(*action)(T)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        for (int i = 0; i < this->count; i++) action(this->dense[i]);
    }

    Set<T> Filter(int(*pred)(T)) const __mirc_attribute__((da_ignore)) {
        if (this->holes) this->compact();
        auto r = Set<T>(this->count);
        for (int i = 0; i < this->count; i++)
            if (pred(this->dense[i])) r.Add(this->dense[i]);
        return move r;
    }

};

#endif /* CLASSYC_SET_H */
