/* classy-oop-ledger.cy — a bank ledger with its own exception hierarchy.
 *
 *   class E : Exception      user exceptions are ordinary classes
 *   catch (Base e)           a handler catches the class and its subclasses
 *   override ToString ()     each error describes itself
 *   Inner                    wrap a low-level error in a domain error
 *   finally / throw;         cleanup that always runs; rethrow the current error
 *   runtime guards           a division by zero or a bad index is an object too
 *                            (ArithmeticException, OutOfBoundsException, ...)
 *
 * A batch of transfer commands is parsed and applied.  Each failure is caught
 * at the right level: bad input is reported and skipped, a declined transfer
 * is rolled back, and an audit failure aborts the whole batch.
 *
 * Build & run (JIT):  classyc -I include examples/classy-oop-ledger.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"

/* ---- the error hierarchy -------------------------------------------- */
class LedgerError : Exception {
    LedgerError(String m) : base(m) { }
    LedgerError(String m, Exception *inner) : base(m, inner) { }
    virtual int ExitCode() { return 1; }
};

class ParseError : LedgerError {
    int LineNo;
    ParseError(int line, String m, Exception *inner) : base(m, inner) { LineNo = line; }
    override String ToString() { return f"line {LineNo}: {Message}"; }
};

class Declined : LedgerError {
    String Account;
    long Shortfall;
    Declined(String acct, long shortfall) : base("insufficient funds") {
        Account = acct;
        Shortfall = shortfall;
    }
    override String ToString() { return Account + " is short by " + Shortfall + " cents"; }
    override int ExitCode() { return 2; }
};

class AuditFailure : LedgerError {
    AuditFailure(String m) : base(m) { }
    override int ExitCode() { return 3; }
};

/* ---- accounts ------------------------------------------------------- */
class Account {
    String Id;
    long Cents;
    long Limit;            /* overdraft allowed, in cents */
    Account(String id, long cents, long limit) { Id = id; Cents = cents; Limit = limit; }
    void Withdraw(long c) {
        if (Cents - c < -Limit) throw new Declined(Id, c - Cents - Limit);
        Cents -= c;
    }
    void Deposit(long c) { Cents += c; }
};

typedef Account *AccountP;

class Bank {
    List<AccountP> *Accounts;
    int Applied, Skipped, RolledBack;
    Bank() { Accounts = new List<AccountP>(); Accounts.Owns(); }
    Account *Find(String id) {
        for (AccountP a in Accounts) if (strcmp(a.Id, id) == 0) return a;
        throw new KeyException("no account '" + id + "'");
    }
    long Total() { long t = 0; for (AccountP a in Accounts) t += a.Cents; return t; }

    /* move money; if the deposit side fails, put the withdrawal back */
    void Transfer(String from, String to, long cents) {
        Account *src = Find(from);
        src.Withdraw(cents);
        try {
            Find(to).Deposit(cents);
        } catch (Exception e) {
            src.Deposit(cents);            /* roll back, then let it propagate */
            RolledBack++;
            throw;
        }
    }
    ~Bank() { delete Accounts; }
};

/* ---- parsing: "from to amount", amounts like 12.50 ------------------ */
long parse_cents(String s) {
    char *end = 0;
    double v = strtod((char *) s, &end);
    if (end == (char *) s || *end != 0) throw new ValueException("not a number: '" + s + "'");
    if (v <= 0) throw new ValueException("amount must be positive");
    return (long) (v * 100 + 0.5);
}

void apply_line(Bank *bank, int lineno, String line) {
    List<String> *parts = line.Split(" ");
    defer delete parts;
    if (parts.Count() != 3) throw new ParseError(lineno, "expected 'from to amount'", 0);
    long cents = 0;
    try {
        cents = parse_cents(parts[2]);
    } catch (ValueException e) {
        throw new ParseError(lineno, "bad amount", e);   /* keep the cause as Inner */
    }
    bank.Transfer(parts[0], parts[1], cents);
}

/* the auditor divides the books into shares; a bad share count is a runtime error */
long audit(Bank *bank, int shares) {
    try {
        return bank.Total() / shares;
    } catch (ArithmeticException e) {
        throw new AuditFailure("audit: " + e.Message);
    }
}

int run_batch(Bank *bank, String *lines, int n, int shares) {
    int depth = 0;
    try {
        depth++;
        for (int i = 0; i < n; i++) {
            try {
                apply_line(bank, i + 1, lines[i]);
                bank.Applied++;
                printf("    ok       %s\n", (char *) lines[i]);
            } catch (ParseError e) {
                bank.Skipped++;
                printf("    skipped  %s\n", (char *) e.ToString());
                if (e.Inner != 0) printf("             cause: %s\n", (char *) e.Inner.ToString());
            } catch (Declined e) {
                bank.Skipped++;
                printf("    declined %s\n", (char *) e.ToString());
            } catch (KeyException e) {
                bank.Skipped++;
                printf("    unknown  %s\n", (char *) e.Message);
            }
        }
        printf("    audit: %ld cents per share\n", audit(bank, shares));
        return 0;
    } catch (LedgerError e) {              /* anything else from our hierarchy */
        printf("    batch aborted (%s): %s\n", e.GetType().Name, (char *) e.Message);
        return e.ExitCode();
    } finally {
        printf("    -- batch closed: %d applied, %d skipped, %d rolled back, total %ld\n",
               bank.Applied, bank.Skipped, bank.RolledBack, bank.Total());
    }
}

int main() {
    Bank *bank = new Bank();
    bank.Accounts.Add(new Account("alice", 10000, 0));
    bank.Accounts.Add(new Account("bob", 2500, 5000));
    bank.Accounts.Add(new Account("carol", 0, 0));

    String batch1[7] = {
        "alice bob 25.00",
        "bob carol 60",          /* bob may overdraw to -50.00 */
        "carol alice 100",       /* declined: carol has 60.00 */
        "alice dave 5",          /* no such account: rolled back */
        "alice bob",             /* parse error */
        "alice bob 1.2.3",       /* parse error with a cause */
        "carol bob 10"
    };
    printf("== batch 1 ==\n");
    int rc1 = run_batch(bank, batch1, 7, 4);

    String batch2[1] = { "bob alice 1" };
    printf("\n== batch 2 (the auditor has no shares) ==\n");
    int rc2 = run_batch(bank, batch2, 1, 0);

    printf("\n== balances ==\n");
    for (AccountP a in bank.Accounts) printf("    %-6s %8.2f\n", (char *) a.Id, a.Cents / 100.0);
    printf("    exit codes: batch 1 -> %d, batch 2 -> %d\n", rc1, rc2);

    delete bank;
    return 0;
}
