/* REQUIRES: -l sqlite3 */
/* val-100-sqlite.cy — modern SQLite OOP surface + footgun regression tests.
 *
 * Covers: OpenOrThrow, String/bool/long long/dict-list binds, strict varargs
 * validation, parameterized QueryBuilder (SQL injection, builder reuse,
 * Skip without Take, Count), single-step QueryOne, statement/connection
 * lifetime safety, non-throwing Transaction cleanup, BLOBs, EntityOps.
 */
#include <stdio.h>
#include <string.h>
#include "sqlite.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class User {
    int Id;
    String Name;
    int Age;
    bool Active;
    double Score;
    String Nick;

    User() {}
    void bindRow(dict r) {
        Id     = (int)r["Id"];
        Name   = r["Name"];
        Age    = (int)r["Age"];
        Active = (int)r["Active"] != 0;
        Score  = (double)r["Score"];
        Nick   = r["Nick"];
    }
    String tableName() { return "Users"; }
    String insertColumns() { return "Name,Age,Active,Score,Nick"; }
    void bindInsertValues(Statement* st) {
        st.Bind(1, Name); st.Bind(2, Age); st.Bind(3, Active); st.Bind(4, Score); st.Bind(5, Nick);
    }
    void bindUpdateValues(Statement* st) { bindInsertValues(st); }
    int getId() { return Id; }
};

void test_open_and_close() {
    int threw = 0;
    try {
        owned auto bad = Sqlite.OpenOrThrow("/no_such_dir_classyc_12345/test.db");
    } catch (SqliteError e) {
        threw = e.Code != 0 && !e.Message.Empty() && e.ToString().Contains("SqliteError(");
    }
    check(threw, "OpenOrThrow throws SqliteError with Code and message");

    owned auto db = Sqlite.Open(":memory:");
    check(db != null && db.IsOpen, "Open returns an open connection");
    db.Close();
    db.Close();   // idempotent
    check(!db.IsOpen, "Close is idempotent and clears IsOpen");
    threw = 0;
    try { db.Execute("SELECT 1"); } catch (SqliteError e) { threw = 1; }
    check(threw, "Execute on a closed connection throws instead of crashing");
}

void test_crud_and_binds() {
    owned auto db = Sqlite.OpenOrThrow(":memory:");
    String ddl = "CREATE TABLE Users (Id INTEGER PRIMARY KEY, Name TEXT, Age INT, "
                 "Active INT, Score REAL, Nick TEXT)";
    db.Execute(ddl);

    String sql = "INSERT INTO Users (Name, Age, Active, Score, Nick) VALUES (?,?,?,?,?)";
    long long big = 5000000000LL;
    db.Execute("CREATE TABLE Nums (V INT)");
    db.Execute("INSERT INTO Nums VALUES (?)", "l", (long)big);
    check((long)db.QueryOne("SELECT V FROM Nums")["V"] == big, "varargs 'l' binds 64-bit integer");

    String ada = "Ada";
    String no_nick = null;   // !HasValue -> SQL NULL
    db.Execute(sql, "sibdn", ada, 36, true, 99.5, no_nick);
    db.Execute(sql, "sibds", "Alan", 41, false, 88.25, "alan");

    auto args = List<dict>();
    args.Add(dict_create_string("O'Reilly"));
    args.Add(dict_create_int64(29));
    args.Add(dict_create_bool(1));
    args.Add(dict_create_number(75.0));
    args.Add(dict_create_null());
    db.Execute(sql, args);

    owned auto rows = db.Query("SELECT * FROM Users ORDER BY Id");
    check(rows.Count() == 3, "Execute with varargs and List<dict> inserts 3 rows");
    check(rows.Get(0).Nick.Type() == DICT_NULL, "null String binds SQL NULL");
    check((int)rows.Get(0).Active == 1 && (double)rows.Get(0).Score == 99.5, "bool/double round-trip");
    check((long long)db.LastInsertRowId() == 3, "LastInsertRowId returns long long");

    dict one = db.QueryOne("SELECT Name FROM Users WHERE Age > ?", "i", 30);
    check(one.Type() == DICT_OBJECT && strcmp((char*)one.Name, "Ada") == 0, "QueryOne with bound parameter");

    int bad_fmt = 0;
    try { db.Execute("INSERT INTO Users (Name) VALUES (?)", "x", 1); } catch (SqliteError e) { bad_fmt = 1; }
    try { db.Execute("INSERT INTO Users (Name, Age) VALUES (?, ?)", "s", "x"); } catch (SqliteError e) { bad_fmt += 10; }
    try { db.Execute("INSERT INTO Users (Name) VALUES (?)", "ss", "x", "y"); } catch (SqliteError e) { bad_fmt += 100; }
    try { db.Execute("INSERT INTO Users (Name) VALUES (?)", args); } catch (SqliteError e) { bad_fmt += 1000; }
    check(bad_fmt == 1111, "varargs/list count mismatch and unknown format chars throw");

    owned Statement* st = db.Prepare("INSERT INTO Users (Name, Age, Active, Score, Nick) VALUES (?,?,?,?,?)");
    check(st.ParameterCount() == 5, "Statement.ParameterCount");
    String grace = "Grace";
    String null_s = null;
    check(st.Bind(1, "literal") == SQLITE_OK && st.Bind(1, grace) == SQLITE_OK,
          "Bind(int, String) and Bind(int, literal) without cast");
    check(db.QueryOne("SELECT ? AS V", "s", "lit")["V"].Type() == DICT_STRING, "varargs 's' binds literal");
    st.Bind(2, 85);
    st.Bind(3, false);
    st.Bind(4, 12.5);
    st.Bind(5, null_s);
    check(st.Execute() == 1, "Statement typed binds + Execute");

    owned Statement* bs = db.Prepare("CREATE TABLE Blobs (Data BLOB)");
    bs.Execute();
    bs.Close();
    check(!bs.IsOpen, "Statement.Close clears IsOpen");
    owned Statement* bi = db.Prepare("INSERT INTO Blobs VALUES (?)");
    const char* payload = "a\0b";
    bi.BindBlob(1, payload, 3);
    bi.Execute();
    bi.Close();
    owned Statement* bq = db.Prepare("SELECT Data FROM Blobs");
    check(bq.Step() == SQLITE_ROW, "Step returns SQLITE_ROW");
    int blen = 0;
    const unsigned char* bp = (const unsigned char*)bq.ColumnBlob(0, &blen);
    check(blen == 3 && bp[0] == 'a' && bp[1] == 0 && bp[2] == 'b', "BindBlob + ColumnBlob preserve embedded NULs");
    bq.Close();
}

void test_query_builder() {
    owned auto db = Sqlite.OpenOrThrow(":memory:");
    db.Execute("CREATE TABLE Users (Id INTEGER PRIMARY KEY, Name TEXT, Age INT, Active INT, Score REAL, Nick TEXT)");
    owned auto seed = db.Prepare("INSERT INTO Users (Name, Age, Active, Score, Nick) VALUES (?,?,?,?,?)");
    const char* names[] = { "O'Reilly", "Ada", "Alan", "Grace" };
    int ages[] = { 29, 36, 41, 85 };
    for (int i = 0; i < 4; i++) {
        seed.Bind(1, names[i]); seed.Bind(2, ages[i]); seed.Bind(3, i % 2 == 0);
        seed.Bind(4, ages[i] * 1.5); seed.BindNull(5);
        seed.Execute();
        seed.Reset();
    }
    seed.Close();

    owned auto oreilly = QueryBuilder<User>(db, "Users").Where("Name", "=", "O'Reilly").ToList();
    check(oreilly.Count() == 1 && strcmp(oreilly.Get(0).Name, "O'Reilly") == 0,
          "QueryBuilder binds apostrophes safely (O'Reilly)");

    check(!QueryBuilder<User>(db, "Users").Where("Name", "=", "' OR 1=1 --").Any(),
          "QueryBuilder neutralizes SQL injection strings");
    check(QueryBuilder<User>(db, "Users").Where("Age", ">=", 36).Count() == 3,
          "QueryBuilder typed Where (int) + Count");
    check(QueryBuilder<User>(db, "Users").Where("Active", "=", true).LongCount() == 2,
          "QueryBuilder typed Where (bool) + LongCount");
    check(QueryBuilder<User>(db, "Users").Where("Score", "<", 50.0).Count() == 1,
          "QueryBuilder typed Where (double)");

    int bad_ident = 0;
    try { QueryBuilder<User>(db, "Users; DROP TABLE Users").ToList(); } catch (SqliteError e) { bad_ident++; }
    try { QueryBuilder<User>(db, "Users").Where("Age", "; DROP TABLE Users", 1).ToList(); } catch (SqliteError e) { bad_ident++; }
    try { QueryBuilder<User>(db, "Users").OrderBy("Name;").ToList(); } catch (SqliteError e) { bad_ident++; }
    check(bad_ident == 3, "QueryBuilder rejects unsafe identifiers/operators");

    owned auto qb = QueryBuilder<User>.From(db, "Users");
    qb.Where("Age", ">", 20);
    owned auto first = qb.OrderByDesc("Age").FirstOrDefault();
    check(first != null && first.Age == 85, "FirstOrDefault with OrderByDesc");
    owned auto all = qb.OrderBy("Age").ToList();
    check(all.Count() == 4, "FirstOrDefault does not stick LIMIT 1 on a reused builder");
    owned auto sqb = QueryBuilder<User>.From(db, "Users");
    sqb.Where("Age", ">", 20).OrderBy("Age").Skip(1);
    check(sqb.BuildSelectSql().Contains("LIMIT -1 OFFSET 1"), "Skip without Take builds LIMIT -1 OFFSET");
    owned auto skipped = sqb.ToList();
    check(skipped.Count() == 3 && skipped.Get(0).Age == 36, "Skip without Take returns correct page");
}

void test_lifetimes_and_transactions() {
    /* Statement outliving its Sqlite wrapper: sqlite3_close_v2 keeps the C
       handle alive until the statement is finalized (no SQLITE_BUSY leak). */
    Sqlite* raw = Sqlite.Open(":memory:");
    raw.Execute("CREATE TABLE T (X INT)");
    raw.Execute("INSERT INTO T VALUES (7)");
    Statement* orphan = raw.Prepare("SELECT X FROM T");
    delete raw;
    check(orphan.Step() == SQLITE_ROW, "statement survives connection close");
    delete orphan;

    owned auto db = Sqlite.OpenOrThrow(":memory:");
    db.Execute("CREATE TABLE T (X INT)");

    {   // rollback on scope exit without Commit
        owned auto tx = db.Begin();
        check(tx.Active, "Begin opens an active transaction");
        db.Execute("INSERT INTO T VALUES (1)");
    }
    check((int)db.QueryOne("SELECT COUNT(*) AS C FROM T").C == 0,
          "uncommitted transaction rolls back on scope exit");

    try {   // rollback on throw
        owned auto tx = db.Begin();
        db.Execute("INSERT INTO T VALUES (2)");
        throw new RuntimeException("boom");
    } catch (RuntimeException e) { }
    check((int)db.QueryOne("SELECT COUNT(*) AS C FROM T").C == 0, "uncommitted transaction rolls back on throw");

    {   // commit persists
        owned auto tx = db.Begin();
        db.Execute("INSERT INTO T VALUES (3)");
        tx.Commit();
        check(!tx.Active, "Commit clears Active");
        tx.Rollback();   // no-op after commit
    }
    check((int)db.QueryOne("SELECT COUNT(*) AS C FROM T").C == 1, "committed transaction persists");

    int nested = 0;
    try {
        owned auto tx = db.Begin();
        owned auto tx2 = db.Begin();
    } catch (SqliteError e) { nested = 1; }
    check(nested == 1, "nested Begin on the same connection throws");

    /* Forced COMMIT failure: end the SQLite transaction behind tx's back so
       Commit() throws; ~Transaction() must NOT throw a second time. */
    int commit_threw = 0;
    try {
        owned auto tx = db.Begin();
        db.Execute("COMMIT");
        tx.Commit();
    } catch (SqliteError e) { commit_threw = 1; }
    check(commit_threw == 1, "failed Commit throws once without destructor re-throw");

    /* Deleting db before tx detaches tx (safe no-op on later delete). */
    Sqlite* raw_db = Sqlite.Open(":memory:");
    raw_db.Execute("CREATE TABLE T (X INT)");
    Transaction* orphan_tx = raw_db.Begin();
    raw_db.Execute("INSERT INTO T VALUES (1)");
    delete raw_db;
    delete orphan_tx;
    check(1, "deleting db before an active transaction is safe");
}

void test_entity_ops() {
    owned auto db = Sqlite.OpenOrThrow(":memory:");
    db.Execute("CREATE TABLE Users (Id INTEGER PRIMARY KEY, Name TEXT, Age INT, Active INT, Score REAL, Nick TEXT)");
    owned auto u = new User();
    u.Name = "Ada"; u.Age = 36; u.Active = true; u.Score = 99.5; u.Nick = "countess";
    EntityOps<User>.Save(u, db);
    u.Id = (int)db.LastInsertRowId();
    check(u.Id == 1, "EntityOps.Save inserts");
    u.Age = 37;
    EntityOps<User>.Update(u, db);
    dict row = db.QueryOne("SELECT * FROM Users WHERE Id = ?", "i", u.Id);
    owned auto loaded = EntityOps<User>.FromRow(row);
    check(loaded.Age == 37 && strcmp(loaded.Nick, "countess") == 0, "EntityOps.Update + FromRow");
    EntityOps<User>.Delete(u, db);
    check(db.QueryOne("SELECT * FROM Users WHERE Id = ?", "i", u.Id) == 0, "EntityOps.Delete");
}

int main() {
    test_open_and_close();
    test_crud_and_binds();
    test_query_builder();
    test_lifetimes_and_transactions();
    test_entity_ops();
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
