/* =========================================================================
   include/sqlite.h — a modern, RAII SQLite binding for ClassyC

   Header-only.  Open a database, run statements (one-shot or prepared),
   iterate result rows as dicts, bind-cast rows to typed classes, build
   parameterized LINQ-style queries, and use transactions as scoped RAII
   objects.

   ── Quick start ──────────────────────────────────────────────────────────

       #include "sqlite.h"

       owned auto db = Sqlite.OpenOrThrow(":memory:");   // throws SqliteError
       db.Execute("CREATE TABLE customers (id INTEGER PRIMARY KEY, "
                  "  firstName TEXT, lastName TEXT, email TEXT)");

       db.Execute("INSERT INTO customers VALUES (?, ?, ?, ?)",
                  "isss", 1, "Ada", "Lovelace", "ada@analytical.engine");

       owned auto rows = db.Query(
           "SELECT * FROM customers WHERE id >= ? ORDER BY id", "i", 1);
       for (auto r in rows) {
           Customer c = (Customer) r;        // bind row -> typed class
           printf("#%d %s %s\n", c.id, c.firstName, c.lastName);
       }

       // Transactions roll back automatically unless Commit() runs.
       owned auto tx = db.Begin();
       db.Execute("INSERT INTO customers VALUES (?, ?, ?, ?)",
                  "isss", 2, "Alan", "Turing", "alan@bletchley.uk");
       tx.Commit();

   ── Build / run ──────────────────────────────────────────────────────────

       classyc -I include -l sqlite3 your-app.cy -eg

   ── API surface ──────────────────────────────────────────────────────────

       Sqlite.Open(path)                    -> Sqlite*   // NULL on failure
       Sqlite.OpenOrThrow(path)             -> Sqlite*   // throws SqliteError
       db.IsOpen / db.LastError             -> bool / int
       db.Close()                           // idempotent; ~Sqlite() calls it
       db.Execute(sql)                      -> int       // rows affected (multi-stmt OK)
       db.Execute(sql, fmt, ...)            -> int       // bound, throws on error
       db.Execute(sql, List<dict> args)     -> int       // bound from list
       db.Query(sql[, fmt, ... | args])     -> List<dict>*  (caller deletes / `owned`)
       db.QueryOne(sql[, fmt, ... | args])  -> dict      // first row or 0 (steps once)
       db.Prepare(sql)                      -> Statement*
       db.Begin()                           -> Transaction*
       db.LastInsertRowId()                 -> long long
       db.Changes()                         -> int
       db.ErrMsg()                          -> const char*

       Statement                            (`owned auto stmt = db.Prepare(...)`)
           ->Bind(idx, int|long|long long|bool|double|const char*|String|dict)
           ->BindNull(idx) / ->BindBlob(idx, data, len)
           ->ColumnBlob(col0, &len)         -> const void*  (0-based, after Step)
           ->Step()                         -> int  // SQLITE_ROW / SQLITE_DONE / err
           ->Execute()                      -> int  // throws on error
           ->Query()                        -> List<dict>*
           ->QueryOne()                     -> dict
           ->Reset() / ->ClearBindings() / ->Close()
           ->IsOpen / ->LastError

       Transaction                          (`owned auto tx = db.Begin()`)
           ->Commit()                       // throws on error; never double-throws
           ->Rollback()                     // safe after commit (no-op)
           ->Active                         -> bool
           ~Transaction()                    // non-throwing ROLLBACK if still active

       QueryBuilder<T>   parameterized LINQ-style fluent SELECT -> typed entities
           QueryBuilder<T>(db, table).Where(...)...       // single-expression chain
           QueryBuilder<T>.From(db, table)                // heap builder for `owned auto`
           .Where(col, op, value)   // op: = != <> < <= > >= LIKE "NOT LIKE"; value bound as `?`
           .OrderBy(col).OrderByDesc(col).Take(n).Skip(n).Select(cols)
           .BuildSelectSql()   -> String
           .ToList()           -> List<owned T*>*   // owning; caller deletes
           .FirstOrDefault()   -> T*          // heap entity or NULL (does not mutate builder)
           .Count() / .LongCount() / .Any()
       // T must provide: T() and void bindRow(dict). See EntityOps<T>.

   ── Format string for Execute / Query / QueryOne(sql, fmt, ...) ──────────

       i   int      -> sqlite3_bind_int
       l   long     -> sqlite3_bind_int64
       d   double   -> sqlite3_bind_double      (alias: 'f')
       f   double   -> sqlite3_bind_double
       b   bool     -> sqlite3_bind_int (0 / 1)
       s   char*    -> sqlite3_bind_text (SQLITE_TRANSIENT; NULL binds SQL NULL)
       n   (none)   -> sqlite3_bind_null         (no vararg consumed)

   The format length MUST match the number of `?` parameters; unknown format
   characters, missing/extra parameters, and bind failures throw SqliteError.
   Indices in Statement.Bind() / SQL `?` are 1-based, matching the C API.

   ── Errors / exceptions ─────────────────────────────────────────────────

       Convenience paths throw SqliteError with `Code` (SQLite primary result
       code) and `Message` (owned, thread-safe text).  `Statement::Bind` /
       `Step` / `Reset` return the SQLite rc so callers can handle errors
       directly.  `~Transaction()` never throws.

   ── Notes ────────────────────────────────────────────────────────────────

   * SQL NULL on read becomes JSON null in the dict (`dict_create_null`), so
     `"col" in row` and `(T) row` bind-cast behave correctly.  BLOB columns
     read as JSON null in `dict` rows; use `Step()` + `ColumnBlob()` for BLOBs.
   * `Sqlite.Close()` uses `sqlite3_close_v2`: outstanding statements finish
     safely and the C handle is freed once the last statement is finalized.
   * `String` parameters accept both `String` and `char *` without casts.  A
     null `String` (`!HasValue`) passed to `Bind` binds SQL NULL.
   ========================================================================= */

#ifndef SQLITE_CLASSYC_H
#define SQLITE_CLASSYC_H

#include <sqlite3.h>
#include <stdarg.h>
#include <stdio.h>
#include "list.h"       /* List<T> + dict_* runtime helpers */
#include "dict_types.h" /* DictType tag (DICT_INT64 …) for Bind(int, dict) */

/* ---- user-defined exception class for SQLite errors ---- */
class SqliteError : Exception {
    int Code;   /* SQLite primary result code (SQLITE_ERROR, SQLITE_CONSTRAINT, …), 0 if none */
    SqliteError(String m) : base(m) { Code = 0; }
    SqliteError(String m, int code) : base(m) { Code = code; }
    override String ToString() {
        if (Code != 0) return f"SqliteError({Code}): {Message}";
        return "SqliteError: " + Message;
    }
};

/* -------------------------------------------------------------------------
   Sqlite – connection wrapper
   ------------------------------------------------------------------------- */
class Sqlite {
    sqlite3* db;
    int      last_err;
    Transaction* pending_tx;   /* borrowed: the currently open transaction, if any */

    Sqlite(sqlite3* h) {
        db = h;
        last_err = 0;
        pending_tx = null;
    }

    /* Returns a heap Sqlite on success, or NULL on failure.  Pair with
       `owned auto db = ...` or `defer delete db;`. */
    static Sqlite* Open(String path) {
        sqlite3* h = null;
        int rc = sqlite3_open(path, &h);
        if (rc != SQLITE_OK) {
            if (h) sqlite3_close(h);
            return null;
        }
        return new Sqlite(h);
    }

    /* Like Open, but throws SqliteError carrying the underlying open error. */
    static Sqlite* OpenOrThrow(String path) {
        sqlite3* h = null;
        int rc = sqlite3_open(path, &h);
        if (rc != SQLITE_OK) {
            String msg = h ? f"open: {sqlite3_errmsg(h)}" : f"open: cannot open '{path}'";
            if (h) sqlite3_close(h);
            throw new SqliteError(msg, rc);
        }
        return new Sqlite(h);
    }

    ~Sqlite() { Close(); }

    bool IsOpen => db != null;
    int LastError => last_err;

    /* Idempotent.  Detaches any open Transaction and closes via
       sqlite3_close_v2, so already-prepared Statements finish safely and the
       C handle is released once the last statement is finalized. */
    void Close() {
        if (pending_tx != null) {
            pending_tx.Detach();
            pending_tx = null;
        }
        if (db != null) {
            sqlite3_close_v2(db);
            db = null;
        }
    }

    void _require_open(String tag) {
        if (db == null) throw new SqliteError(f"{tag}: database is closed", SQLITE_MISUSE);
    }

    /* Record rc and throw SqliteError with a copied (thread-safe) message. */
    void _fail(int rc, String tag) {
        last_err = rc;
        const char* m = db != null ? sqlite3_errmsg(db) : "database is closed";
        throw new SqliteError(f"{tag}: {m}", rc);
    }

    void _clear_tx(Transaction* t) {
        if (pending_tx == t) pending_tx = null;
    }

    /* Materialize the current SQLITE_ROW of STMT into a dict. */
    static dict _read_row(sqlite3_stmt* stmt, int ncols) {
        dict row = dict_create_object();
        for (int i = 0; i < ncols; i++) {
            const char* name = sqlite3_column_name(stmt, i);
            int t = sqlite3_column_type(stmt, i);
            dict v;
            if (t == SQLITE_INTEGER) {
                v = dict_create_int64((long)sqlite3_column_int64(stmt, i));
            } else if (t == SQLITE_FLOAT) {
                v = dict_create_number(sqlite3_column_double(stmt, i));
            } else if (t == SQLITE_TEXT) {
                v = dict_create_string((char*)sqlite3_column_text(stmt, i));
            } else {
                /* SQLITE_NULL or SQLITE_BLOB -> JSON null (use Step + ColumnBlob for BLOBs) */
                v = dict_create_null();
            }
            dict_object_set(row, (char*)name, v);
        }
        return row;
    }

    /* ---- DDL / INSERT / UPDATE / DELETE (multi-statement SQL allowed) ---- */
    int Execute(String sql) {
        _require_open("execute");
        char* errmsg = null;
        int rc = sqlite3_exec(db, sql, 0, 0, &errmsg);
        if (rc != SQLITE_OK) {
            last_err = rc;
            String msg = errmsg ? f"execute: {errmsg}" : f"execute: {sqlite3_errmsg(db)}";
            if (errmsg) sqlite3_free(errmsg);
            throw new SqliteError(msg, rc);
        }
        return sqlite3_changes(db);
    }

    /* ---- Raw query -> List<dict>* owned by the caller ---- */
    List<dict>* Query(String sql) {
        owned Statement* stmt = Prepare(sql);
        return stmt.Query();
    }

    /* First row (steps once), or 0 when there are no rows. */
    dict QueryOne(String sql) {
        owned Statement* stmt = Prepare(sql);
        return stmt.QueryOne();
    }

    /* Prepared statement for hot paths.  Throws SqliteError on malformed SQL. */
    Statement* Prepare(String sql) {
        _require_open("prepare");
        sqlite3_stmt* s = null;
        int rc = sqlite3_prepare_v2(db, sql, -1, &s, 0);
        if (rc != SQLITE_OK) {
            if (s) sqlite3_finalize(s);
            _fail(rc, "prepare");
        }
        return new Statement(s);
    }

    long long LastInsertRowId() {
        _require_open("last_insert_rowid");
        return (long long)sqlite3_last_insert_rowid(db);
    }

    int Changes() {
        _require_open("changes");
        return sqlite3_changes(db);
    }

    int _finish_execute(sqlite3_stmt* stmt) {
        int rc = sqlite3_step(stmt);
        int n = sqlite3_changes(db);
        sqlite3_finalize(stmt);
        if (rc != SQLITE_DONE && rc != SQLITE_ROW) _fail(rc, "execute/step");
        return n;
    }

    List<dict>* _finish_query(sqlite3_stmt* stmt) {
        owned auto rows = new List<dict>();
        int ncols = sqlite3_column_count(stmt);
        int rc;
        while ((rc = sqlite3_step(stmt)) == SQLITE_ROW)
            rows.Add(_read_row(stmt, ncols));
        if (rc != SQLITE_DONE) {
            sqlite3_finalize(stmt);
            _fail(rc, "query/step");
        }
        sqlite3_finalize(stmt);
        return move rows;
    }

    dict _finish_query_one(sqlite3_stmt* stmt) {
        int ncols = sqlite3_column_count(stmt);
        dict result = 0;
        int rc = sqlite3_step(stmt);
        if (rc == SQLITE_ROW) {
            result = _read_row(stmt, ncols);
        } else if (rc != SQLITE_DONE) {
            sqlite3_finalize(stmt);
            _fail(rc, "query_one/step");
        }
        sqlite3_finalize(stmt);
        return result;
    }

    sqlite3_stmt* _prepare_raw(String sql, String tag) {
        _require_open(tag);
        sqlite3_stmt* stmt = null;
        int rc = sqlite3_prepare_v2(db, sql, -1, &stmt, 0);
        if (rc != SQLITE_OK) {
            if (stmt) sqlite3_finalize(stmt);
            _fail(rc, f"{tag}/prepare");
        }
        return stmt;
    }

    /* Checked printf-style binder: every sqlite3_bind_* rc is checked,
       unknown format letters throw (instead of silently shifting later
       varargs), and fmt length must match the statement's `?` count.
       Consumes and va_end()s AP. */
    void _bind_va(sqlite3_stmt* stmt, const char* fmt, va_list ap) {
        int np = sqlite3_bind_parameter_count(stmt);
        int nf = 0;
        for (int k = 0; fmt != null && fmt[k] != 0; k++) nf++;
        if (nf != np) {
            va_end(ap);
            sqlite3_finalize(stmt);
            throw new SqliteError(f"bind: SQL has {np} ? parameters but format has {nf}", SQLITE_RANGE);
        }
        for (int i = 0; i < nf; i++) {
            int idx = i + 1;
            char c = fmt[i];
            int rc = SQLITE_OK;
            if (c == 'i') {
                rc = sqlite3_bind_int(stmt, idx, va_arg(ap, int));
            } else if (c == 'l') {
                rc = sqlite3_bind_int64(stmt, idx, (sqlite3_int64)va_arg(ap, long));
            } else if (c == 'd' || c == 'f') {
                rc = sqlite3_bind_double(stmt, idx, va_arg(ap, double));
            } else if (c == 'b') {
                rc = sqlite3_bind_int(stmt, idx, va_arg(ap, int) != 0 ? 1 : 0);
            } else if (c == 's') {
                const char* s = va_arg(ap, const char*);
                rc = s == null ? sqlite3_bind_null(stmt, idx)
                               : sqlite3_bind_text(stmt, idx, s, -1, (void(*)(void*))-1);
            } else if (c == 'n') {
                rc = sqlite3_bind_null(stmt, idx);
            } else {
                va_end(ap);
                sqlite3_finalize(stmt);
                throw new SqliteError(f"bind: unknown format character '{c}' at position {idx}", SQLITE_MISUSE);
            }
            if (rc != SQLITE_OK) {
                va_end(ap);
                sqlite3_finalize(stmt);
                _fail(rc, "bind");
            }
        }
        va_end(ap);
    }

    sqlite3_stmt* _prepare_list(String sql, List<dict> args, String tag) {
        sqlite3_stmt* stmt = _prepare_raw(sql, tag);
        int np = sqlite3_bind_parameter_count(stmt);
        if (args.Count() != np) {
            sqlite3_finalize(stmt);
            _fail(SQLITE_RANGE, f"{tag}/bind: SQL has {np} ? parameters but list has {args.Count()}");
        }
        for (int i = 0; i < np; i++) {
            dict v = args.Get(i);
            int rc;
            switch (v.Type()) {
            case DICT_INT64:  rc = sqlite3_bind_int64(stmt, i + 1, (sqlite3_int64)(long)v); break;
            case DICT_NUMBER: rc = sqlite3_bind_double(stmt, i + 1, (double)v); break;
            case DICT_BOOL:   rc = sqlite3_bind_int(stmt, i + 1, (int)(long)v); break;
            case DICT_STRING: rc = sqlite3_bind_text(stmt, i + 1, (char*)v, -1, (void(*)(void*))-1); break;
            default:          rc = sqlite3_bind_null(stmt, i + 1); break;
            }
            if (rc != SQLITE_OK) {
                sqlite3_finalize(stmt);
                _fail(rc, f"{tag}/bind");
            }
        }
        return stmt;
    }

    int Execute(String sql, const char* fmt, ...) {
        sqlite3_stmt* stmt = _prepare_raw(sql, "execute");
        va_list ap;
        va_start(ap, fmt);
        _bind_va(stmt, fmt, ap);
        return _finish_execute(stmt);
    }

    List<dict>* Query(String sql, const char* fmt, ...) {
        sqlite3_stmt* stmt = _prepare_raw(sql, "query");
        va_list ap;
        va_start(ap, fmt);
        _bind_va(stmt, fmt, ap);
        return _finish_query(stmt);
    }

    dict QueryOne(String sql, const char* fmt, ...) {
        sqlite3_stmt* stmt = _prepare_raw(sql, "query_one");
        va_list ap;
        va_start(ap, fmt);
        _bind_va(stmt, fmt, ap);
        return _finish_query_one(stmt);
    }

    int Execute(String sql, List<dict> args) {
        return _finish_execute(_prepare_list(sql, args, "execute"));
    }

    List<dict>* Query(String sql, List<dict> args) {
        return _finish_query(_prepare_list(sql, args, "query"));
    }

    dict QueryOne(String sql, List<dict> args) {
        return _finish_query_one(_prepare_list(sql, args, "query_one"));
    }

    /* Begin a transaction (`owned auto tx = db.Begin();`).  ~Transaction
       rolls back automatically unless Commit() runs. */
    Transaction* Begin() {
        _require_open("begin");
        if (pending_tx != null && pending_tx.Active)
            throw new SqliteError("begin: a transaction is already active on this connection", SQLITE_BUSY);
        Execute("BEGIN");
        Transaction* t = new Transaction(this, db);
        pending_tx = t;
        return t;
    }

    const char* ErrMsg() {
        return db != null ? sqlite3_errmsg(db) : "database is closed";
    }
};

/* -------------------------------------------------------------------------
   Statement – prepared-statement wrapper (`owned auto stmt = db.Prepare(...)`).

   Holds only the sqlite3_stmt*: error text comes from sqlite3_db_handle(stmt),
   so a Statement never dereferences a deleted Sqlite wrapper.  Indices are
   1-based, matching the underlying SQLite C API.
   ------------------------------------------------------------------------- */
class Statement {
    sqlite3_stmt* stmt;
    int           last_err;

    Statement(sqlite3_stmt* s) {
        stmt = s;
        last_err = 0;
    }

    ~Statement() { Close(); }

    bool IsOpen => stmt != null;
    int LastError => last_err;

    /* Idempotent finalize. */
    void Close() {
        if (stmt != null) {
            sqlite3_finalize(stmt);
            stmt = null;
        }
    }

    void _require_open() {
        if (stmt == null) throw new SqliteError("statement is closed", SQLITE_MISUSE);
    }

    int _rc(int rc) {
        if (rc != SQLITE_OK) last_err = rc;
        return rc;
    }

    void _fail(int rc, String tag) {
        last_err = rc;
        sqlite3* h = stmt != null ? sqlite3_db_handle(stmt) : null;
        const char* m = h != null ? sqlite3_errmsg(h) : "statement is closed";
        throw new SqliteError(f"{tag}: {m}", rc);
    }

    /* ---- Bind overloads (1-indexed) ----
       A null `const char*` / null `String` (`!HasValue`) binds SQL NULL. */
    int Bind(int idx, int val) {
        _require_open();
        return _rc(sqlite3_bind_int(stmt, idx, val));
    }

    int Bind(int idx, long val) {
        _require_open();
        return _rc(sqlite3_bind_int64(stmt, idx, (sqlite3_int64)val));
    }

    int Bind(int idx, long long val) {
        _require_open();
        return _rc(sqlite3_bind_int64(stmt, idx, (sqlite3_int64)val));
    }

    int Bind(int idx, bool val) {
        _require_open();
        return _rc(sqlite3_bind_int(stmt, idx, val ? 1 : 0));
    }

    int Bind(int idx, double val) {
        _require_open();
        return _rc(sqlite3_bind_double(stmt, idx, val));
    }

    int Bind(int idx, const char* val) {
        _require_open();
        if (val == null) return _rc(sqlite3_bind_null(stmt, idx));
        /* SQLITE_TRANSIENT = (sqlite3_destructor_type)-1: sqlite copies. */
        return _rc(sqlite3_bind_text(stmt, idx, val, -1, (void(*)(void*))-1));
    }

    /* Overloaded methods don't implicitly convert String -> const char*,
       so give String its own overload (null String -> SQL NULL). */
    int Bind(int idx, String val) {
        _require_open();
        if (!val.HasValue) return _rc(sqlite3_bind_null(stmt, idx));
        return _rc(sqlite3_bind_text(stmt, idx, val, -1, (void(*)(void*))-1));
    }

    /* Bind a dict value by its runtime tag.  DICT_ARRAY / DICT_OBJECT / NULL
       bind as SQL NULL. */
    int Bind(int idx, dict val) {
        _require_open();
        int rc;
        switch (val.Type()) {
        case DICT_INT64:  rc = sqlite3_bind_int64(stmt, idx, (sqlite3_int64)(long)val); break;
        case DICT_NUMBER: rc = sqlite3_bind_double(stmt, idx, (double)val); break;
        case DICT_BOOL:   rc = sqlite3_bind_int(stmt, idx, (int)(long)val); break;
        case DICT_STRING: rc = sqlite3_bind_text(stmt, idx, (char*)val, -1, (void(*)(void*))-1); break;
        default:          rc = sqlite3_bind_null(stmt, idx); break;
        }
        return _rc(rc);
    }

    int BindNull(int idx) {
        _require_open();
        return _rc(sqlite3_bind_null(stmt, idx));
    }

    /* Bind a BLOB copy (SQLITE_TRANSIENT).  Null data or len <= 0 binds an
       empty/zero-length BLOB; use BindNull for SQL NULL. */
    int BindBlob(int idx, const void* data, int len) {
        _require_open();
        return _rc(sqlite3_bind_blob(stmt, idx, data, len, (void(*)(void*))-1));
    }

    /* After Step() returns SQLITE_ROW: read 0-based BLOB column COL (or any
       TEXT column's bytes).  Sets *len to the byte count.  The pointer is
       valid until the next Step / Reset / finalize. */
    const void* ColumnBlob(int col0, int* len) {
        _require_open();
        const void* p = sqlite3_column_blob(stmt, col0);
        if (len != null) *len = sqlite3_column_bytes(stmt, col0);
        return p;
    }

    /* Reset so the statement can be re-run (keeps bound values). */
    int Reset() {
        _require_open();
        return _rc(sqlite3_reset(stmt));
    }

    int ClearBindings() {
        _require_open();
        return _rc(sqlite3_clear_bindings(stmt));
    }

    int ParameterCount() {
        _require_open();
        return sqlite3_bind_parameter_count(stmt);
    }

    /* Raw step — returns SQLITE_ROW, SQLITE_DONE, or an error rc. */
    int Step() {
        _require_open();
        int rc = sqlite3_step(stmt);
        if (rc != SQLITE_OK && rc != SQLITE_ROW && rc != SQLITE_DONE) last_err = rc;
        return rc;
    }

    /* Run once (INSERT / UPDATE / DELETE / DDL).  Resets on the way out and
       throws SqliteError on failure.  Returns sqlite3_changes(). */
    int Execute() {
        _require_open();
        sqlite3* h = sqlite3_db_handle(stmt);
        int rc = sqlite3_step(stmt);
        sqlite3_reset(stmt);
        if (rc != SQLITE_OK && rc != SQLITE_DONE && rc != SQLITE_ROW) {
            last_err = rc;
            throw new SqliteError(f"stmt/execute: {sqlite3_errmsg(h)}", rc);
        }
        return sqlite3_changes(h);
    }

    /* Run to completion into an owned List<dict>*.  Resets on the way out. */
    List<dict>* Query() {
        _require_open();
        owned auto rows = new List<dict>();
        int ncols = sqlite3_column_count(stmt);
        int rc;
        while ((rc = sqlite3_step(stmt)) == SQLITE_ROW)
            rows.Add(Sqlite._read_row(stmt, ncols));
        sqlite3_reset(stmt);
        if (rc != SQLITE_DONE) _fail(rc, "stmt/query");
        return move rows;
    }

    /* First row only (steps once), or 0 when empty.  Resets on the way out. */
    dict QueryOne() {
        _require_open();
        int ncols = sqlite3_column_count(stmt);
        dict result = 0;
        int rc = sqlite3_step(stmt);
        if (rc == SQLITE_ROW) {
            result = Sqlite._read_row(stmt, ncols);
        } else if (rc != SQLITE_DONE) {
            sqlite3_reset(stmt);
            _fail(rc, "stmt/query_one");
        }
        sqlite3_reset(stmt);
        return result;
    }
};

/* -------------------------------------------------------------------------
   Transaction – scoped RAII transaction (`owned auto tx = db.Begin();`).

   ~Transaction() rolls back if Commit() was not called, and NEVER throws
   (rollback errors during destruction are ignored, never masking an active
   exception).  If the owning Sqlite is closed/deleted first, Detach() makes
   any later Commit/Rollback/destruction a safe no-op.
   ------------------------------------------------------------------------- */
class Transaction {
    Sqlite*  owner;     /* borrowed; cleared by Sqlite.Close() */
    sqlite3* handle;    /* borrowed C handle */
    bool     active;

    Transaction(Sqlite* o, sqlite3* h) {
        owner = o;
        handle = h;
        active = true;
    }

    ~Transaction() {
        if (owner != null) owner._clear_tx(this);
        if (active && handle != null)
            sqlite3_exec(handle, "ROLLBACK", null, null, null);
        active = false;
        owner = null;
        handle = null;
    }

    bool Active => active;

    /* Called by Sqlite.Close() before the C handle is closed. */
    void Detach() {
        owner = null;
        handle = null;
        active = false;
    }

    void Commit() {
        if (!active) return;
        sqlite3* h = handle;
        Sqlite* o = owner;
        /* Mark inactive before COMMIT so a throw never triggers a second
           rollback attempt (or a throwing destructor) during unwind. */
        active = false;
        handle = null;
        owner = null;
        if (o != null) o._clear_tx(this);
        int rc = sqlite3_exec(h, "COMMIT", null, null, null);
        if (rc != SQLITE_OK)
            throw new SqliteError(f"commit: {sqlite3_errmsg(h)}", rc);
    }

    void Rollback() {
        if (!active) return;
        sqlite3* h = handle;
        Sqlite* o = owner;
        active = false;
        handle = null;
        owner = null;
        if (o != null) o._clear_tx(this);
        int rc = sqlite3_exec(h, "ROLLBACK", null, null, null);
        if (rc != SQLITE_OK)
            throw new SqliteError(f"rollback: {sqlite3_errmsg(h)}", rc);
    }
};

/* -------------------------------------------------------------------------
   EntityOps<T> – schema-driven active-record helper.

   Entity contract (camelCase method names, kept for compatibility):
     Read side (FromRow and QueryBuilder<T>):
         T()
         void bindRow(dict r)
     Write side (Save / Update / Delete):
         String tableName()
         String insertColumns()             // "A,B,C" — single source of truth
         void   bindInsertValues(Statement* stmt)
         void   bindUpdateValues(Statement* stmt)
         int    getId()                     // primary key for UPDATE/DELETE ("Id")

   Placeholders ("?,?,?"), UPDATE assignments ("A=?,B=?,C=?"), and column
   count are derived from insertColumns().
   ------------------------------------------------------------------------- */
class EntityOps<T> {
    static String PlaceholdersFor(String columns) {
        owned auto cols = columns.Split(",");
        String out = "";
        for (int i = 0; i < cols.Count(); i++)
            out = i == 0 ? (String)"?" : out + ",?";
        return out;
    }

    static String UpdateSetFor(String columns) {
        owned auto cols = columns.Split(",");
        String out = "";
        for (int i = 0; i < cols.Count(); i++)
            out = i == 0 ? cols.Get(i) + "=?" : out + "," + cols.Get(i) + "=?";
        return out;
    }

    static int ColumnCountFor(String columns) {
        owned auto cols = columns.Split(",");
        return cols.Count();
    }

    static void Save(T* e, Sqlite* db) {
        String cols = e->insertColumns();
        String sql = f"INSERT INTO {e->tableName()} ({cols}) VALUES ({PlaceholdersFor(cols)})";
        owned Statement* stmt = db.Prepare(sql);
        e->bindInsertValues(stmt);
        stmt.Execute();
    }

    static void Update(T* e, Sqlite* db) {
        String cols = e->insertColumns();
        String sql = f"UPDATE {e->tableName()} SET {UpdateSetFor(cols)} WHERE Id=?";
        owned Statement* stmt = db.Prepare(sql);
        e->bindUpdateValues(stmt);
        stmt.Bind(ColumnCountFor(cols) + 1, e->getId());
        stmt.Execute();
    }

    static void Delete(T* e, Sqlite* db) {
        String sql = f"DELETE FROM {e->tableName()} WHERE Id=?";
        owned Statement* stmt = db.Prepare(sql);
        stmt.Bind(1, e->getId());
        stmt.Execute();
    }

    /* Materialise a fresh heap T from a SELECT-row dict (caller owns it). */
    static T* FromRow(dict r) {
        T* e = new T();
        e->bindRow(r);
        return e;
    }
};

/* -------------------------------------------------------------------------
   QueryBuilder<T> – parameterized LINQ-style fluent SELECT builder.

       owned auto adults = QueryBuilder<User>(db, "Users")
           .Where("age", ">", 18)
           .Where("name", "LIKE", "A%")
           .OrderBy("name")
           .Take(10)
           .ToList();

       // Multi-statement chains: use From() so the builder lives on the heap.
       owned auto qb = QueryBuilder<User>.From(db, "Users");
       qb.Where("active", "=", true);
       int n = qb.Count();
       owned auto page = qb.OrderBy("name").Skip(20).Take(10).ToList();

   Values passed to Where() are ALWAYS bound as `?` parameters (never
   interpolated into SQL).  Identifiers and operators are validated.
   ------------------------------------------------------------------------- */
class QueryBuilder<T> {
    Sqlite*    db;
    String     tableName;
    String     whereClause;
    String     orderByClause;
    int        limitCount;
    int        offsetCount;
    String     selectCols;
    bool       hasWhere;
    bool       hasOrderBy;
    List<dict> bindValues;

    QueryBuilder(Sqlite* db, String tableName) {
        this.db = db;
        this.tableName = tableName;
        whereClause = "";
        orderByClause = "";
        limitCount = -1;
        offsetCount = 0;
        selectCols = "*";
        hasWhere = false;
        hasOrderBy = false;
        _check_ident(tableName, "table");
    }

    /* Heap-allocated builder for multi-statement fluent chains. */
    static QueryBuilder<T>* From(Sqlite* db, String tableName) {
        return new QueryBuilder<T>(db, tableName);
    }

    static bool _safe_fragment(String s, bool allow_expr) {
        if (s == null || s.Empty()) return false;
        if (s.Contains("'") || s.Contains(";") || s.Contains("--")
            || s.Contains("/*") || s.Contains("*/") || s.Contains("\""))
            return false;
        if (!allow_expr && (s.Contains("(") || s.Contains(")")))
            return false;
        return true;
    }

    static void _check_ident(String s, String what) {
        if (!_safe_fragment(s, false))
            throw new SqliteError(f"query_builder: unsafe {what} '{s}'", SQLITE_MISUSE);
    }

    static void _check_op(String op) {
        String u = op == null ? "" : op.Upper();
        if (u != "=" && u != "==" && u != "!=" && u != "<>" && u != "<"
            && u != "<=" && u != ">" && u != ">=" && u != "LIKE" && u != "NOT LIKE")
            throw new SqliteError(f"query_builder: unsupported operator '{op}'", SQLITE_MISUSE);
    }

    void _condition(String column, String op) {
        _check_ident(column, "column");
        _check_op(op);
        String cond = f"{column} {op.Upper()} ?";
        whereClause = hasWhere ? f"{whereClause} AND {cond}" : cond;
        hasWhere = true;
    }

    QueryBuilder<T>* Where(String column, String op, String value) {
        _condition(column, op);
        if (value.HasValue) bindValues.Add(dict_create_string(value));
        else                bindValues.Add(dict_create_null());
        return this;
    }

    QueryBuilder<T>* Where(String column, String op, int value) {
        _condition(column, op);
        bindValues.Add(dict_create_int64((long)value));
        return this;
    }

    QueryBuilder<T>* Where(String column, String op, long value) {
        _condition(column, op);
        bindValues.Add(dict_create_int64(value));
        return this;
    }

    QueryBuilder<T>* Where(String column, String op, long long value) {
        _condition(column, op);
        bindValues.Add(dict_create_int64((long)value));
        return this;
    }

    QueryBuilder<T>* Where(String column, String op, double value) {
        _condition(column, op);
        bindValues.Add(dict_create_number(value));
        return this;
    }

    QueryBuilder<T>* Where(String column, String op, bool value) {
        _condition(column, op);
        bindValues.Add(dict_create_bool(value ? 1 : 0));
        return this;
    }

    /* Overload resolution doesn't implicitly convert char* literals <-> String,
       so forward const char* column/op (the common literal case) explicitly. */
    QueryBuilder<T>* Where(const char* column, const char* op, const char* value) {
        return Where((String)column, (String)op, (String)value);
    }
    QueryBuilder<T>* Where(const char* column, const char* op, int value) {
        return Where((String)column, (String)op, value);
    }
    QueryBuilder<T>* Where(const char* column, const char* op, long value) {
        return Where((String)column, (String)op, value);
    }
    QueryBuilder<T>* Where(const char* column, const char* op, long long value) {
        return Where((String)column, (String)op, value);
    }
    QueryBuilder<T>* Where(const char* column, const char* op, double value) {
        return Where((String)column, (String)op, value);
    }
    QueryBuilder<T>* Where(const char* column, const char* op, bool value) {
        return Where((String)column, (String)op, value);
    }

    QueryBuilder<T>* OrderBy(String column) {
        _check_ident(column, "order column");
        orderByClause = hasOrderBy ? f"{orderByClause}, {column} ASC" : f"{column} ASC";
        hasOrderBy = true;
        return this;
    }

    QueryBuilder<T>* OrderByDesc(String column) {
        _check_ident(column, "order column");
        orderByClause = hasOrderBy ? f"{orderByClause}, {column} DESC" : f"{column} DESC";
        hasOrderBy = true;
        return this;
    }

    QueryBuilder<T>* Take(int count) {
        limitCount = count;
        return this;
    }

    QueryBuilder<T>* Skip(int count) {
        offsetCount = count > 0 ? count : 0;
        return this;
    }

    QueryBuilder<T>* Select(String columns) {
        if (!_safe_fragment(columns, true))
            throw new SqliteError(f"query_builder: unsafe projection '{columns}'", SQLITE_MISUSE);
        selectCols = columns;
        return this;
    }

    String _build(int limit_override) {
        String sql = f"SELECT {selectCols} FROM {tableName}";
        if (hasWhere) sql = f"{sql} WHERE {whereClause}";
        if (hasOrderBy) sql = f"{sql} ORDER BY {orderByClause}";
        int lim = limit_override >= 0 ? limit_override : limitCount;
        if (lim >= 0) sql = f"{sql} LIMIT {lim}";
        else if (offsetCount > 0) sql = f"{sql} LIMIT -1";
        if (offsetCount > 0) sql = f"{sql} OFFSET {offsetCount}";
        return sql;
    }

    String BuildSelectSql() { return _build(-1); }

    Statement* _prepare(String sql) {
        if (db == null) throw new SqliteError("query_builder: null database", SQLITE_MISUSE);
        Statement* stmt = db.Prepare(sql);
        for (int i = 0; i < bindValues.Count(); i++) {
            int rc = stmt.Bind(i + 1, bindValues.Get(i));
            if (rc != SQLITE_OK) {
                String msg = f"query_builder/bind: {stmt.LastError}";
                delete stmt;
                throw new SqliteError(msg, rc);
            }
        }
        return stmt;
    }

    /* Execute and materialise an owning List<owned T*>* (caller deletes). */
    List<owned T*>* ToList() {
        owned Statement* stmt = _prepare(_build(-1));
        owned List<dict>* rows = stmt.Query();
        owned auto result = new List<owned T*>();
        for (int i = 0; i < rows.Count(); i++) {
            T* e = new T();
            e->bindRow(rows.Get(i));
            result.Add(move e);
        }
        return move result;
    }

    /* First entity (heap T*, caller deletes) or NULL.  Does NOT mutate the
       builder's Take() limit, so the builder can be reused afterwards. */
    T* FirstOrDefault() {
        owned Statement* stmt = _prepare(_build(1));
        dict row = stmt.QueryOne();
        if (row == 0) return null;
        T* e = new T();
        e->bindRow(row);
        return e;
    }

    long LongCount() {
        String sql = f"SELECT COUNT(*) AS __cy_count FROM {tableName}";
        if (hasWhere) sql = f"{sql} WHERE {whereClause}";
        owned Statement* stmt = _prepare(sql);
        dict row = stmt.QueryOne();
        if (row == 0) return 0;
        return (long)row["__cy_count"];
    }

    int Count() { return (int)LongCount(); }

    bool Any() { return LongCount() > 0; }
};

#endif /* SQLITE_CLASSYC_H */
