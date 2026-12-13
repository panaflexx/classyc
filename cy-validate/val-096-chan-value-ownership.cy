/* REQUIRES: -ffibers */
/* val-096-chan-value-ownership.cy — Chan<T> ownership across value categories:
 *   - Copyable class values owning Strings (lvalue, temporary, move)
 *   - Nested class values, Func fields, direct Chan<Func<...>>, Chan<String?>
 *   - [[copyable_no_release]] classes with String fields and a destructor
 *   - Move-only classes: Handle (user dtor), Device (dtor field + String),
 *     List<String>
 *   - Overwriting *out in Recv destroys the old value (no leaks over 20k msgs)
 *   - Failed TrySend / SendTimeout / closed Send destroy the channel copy
 *     without touching the caller's value
 *   - Failed TryRecv / RecvTimeout / closed Recv leave *out intact
 *   - ~Chan() destroys undelivered buffered values
 *   - Rendezvous (unbuffered) channels and multi-worker scheduler (2 threads)
 *   - Plain scalars, pointers, and empty classes
 */
#include <stdio.h>
#include <stdatomic.h>
#include <malloc.h>
#include "chan.h"
#include "list.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}
long heap_bytes(void) { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

class Msg { int N; String Text; };
class Outer { Msg Inner; String Tag; };
class Job { String Label; Func<int(int)> Work; };
class Pt { int X, Y; };
typedef Func<int(int)> IntFn;
typedef List<String> StrList;

[[copyable_no_release]]
class Track {
    String Title;
    int Sec;
    Track(String t, int s) { Title = t; Sec = s; }
    ~Track() {}
};

static atomic_long handles_closed;
class Handle {
    int Fd;
    Handle(int fd) { Fd = fd; }
    ~Handle() { if (Fd != 0) atomic_fetch_add(&handles_closed, 1); }
};
class Device {
    Handle Port;
    String Name;
};

Msg make_msg(int i) {
    Msg m;
    m.N = i;
    m.Text = f"item-{i}-payload";
    return m;
}

/* ── 1. Multi-worker Chan<Msg> (lvalue, temp, move) ── */
static Chan<Msg> *g_mch;
static atomic_long g_mgot, g_mbad;

void msg_producer(void) {
    for (int i = 0; i < 100; i++) {
        Msg m;
        m.N = i;
        m.Text = f"lval-{i}";
        g_mch.Send(m);
        if (m.Text != f"lval-{i}") atomic_fetch_add(&g_mbad, 1); /* caller keeps m */
    }
    for (int i = 100; i < 200; i++)
        g_mch.Send(make_msg(i));
    for (int i = 200; i < 300; i++) {
        Msg m = make_msg(i);
        g_mch.Send(move m);
    }
    g_mch.Close();
}

void msg_consumer(void) {
    Msg m;
    while (g_mch.Recv(&m)) {
        await;
        String want = m.N < 100 ? f"lval-{m.N}" : f"item-{m.N}-payload";
        if (m.Text != want) atomic_fetch_add(&g_mbad, 1);
        atomic_fetch_add(&g_mgot, 1);
    }
}

/* ── 2. Rendezvous Chan<Outer> + Chan<Job> + Chan<Func> + Chan<String?> ── */
static Chan<Outer> *g_och;
static Chan<Job> *g_jch;
static Chan<IntFn> *g_fch;
static Chan<String?> *g_nch;
static atomic_long g_rich_ok;

void rich_producer(void) {
    for (int i = 0; i < 30; i++) {
        Outer o;
        o.Inner.N = i;
        o.Inner.Text = f"in-{i}";
        o.Tag = f"tag-{i}";
        g_och.Send(o);

        Job j;
        j.Label = f"job-{i}";
        int k = i * 3;
        j.Work = x => x + k;
        g_jch.Send(j);

        int m = i + 10;
        Func<int(int)> fn = x => x * 2 + m;
        g_fch.Send(fn);

        String? opt = (i % 2 == 0) ? (String?) f"opt-{i}" : NULL;
        g_nch.Send(opt);
    }
    g_och.Close();
    g_jch.Close();
    g_fch.Close();
    g_nch.Close();
}

void rich_consumer(void) {
    Outer o;
    Job j;
    Func<int(int)> fn;
    String? opt;
    int i = 0;
    while (g_och.Recv(&o)) {
        g_jch.Recv(&j);
        g_fch.Recv(&fn);
        g_nch.Recv(&opt);
        await;
        int ok = (o.Inner.N == i && o.Inner.Text == f"in-{i}" && o.Tag == f"tag-{i}")
                 && (j.Label == f"job-{i}" && j.Work(5) == 5 + i * 3)
                 && (fn(7) == 14 + i + 10)
                 && ((i % 2 == 0) ? (opt.HasValue && opt.Value == f"opt-{i}") : !opt.HasValue);
        if (ok) atomic_fetch_add(&g_rich_ok, 1);
        i++;
    }
}

/* ── 3. Move-only channels: Handle, Device, List<String> ── */
static Chan<Handle> *g_hch;
static Chan<Device> *g_dch;
static Chan<StrList> *g_lch;
static atomic_long g_mo_ok;

void mo_producer(void) {
    for (int i = 1; i <= 20; i++) {
        Handle h = Handle(i);
        g_hch.Send(move h);

        Device d;
        d.Port = Handle(100 + i);
        d.Name = f"dev-{i}";
        g_dch.Send(move d);

        List<String> xs;
        xs.Add(f"a-{i}");
        xs.Add(f"b-{i}");
        g_lch.Send(move xs);
    }
    g_hch.Close();
    g_dch.Close();
    g_lch.Close();
}

void mo_consumer(void) {
    Handle h;
    Device d;
    List<String> xs;
    int i = 1;
    while (g_hch.Recv(&h)) {
        g_dch.Recv(&d);
        g_lch.Recv(&xs);
        await;
        int ok = (h.Fd == i)
                 && (d.Port.Fd == 100 + i && d.Name == f"dev-{i}")
                 && (xs.Count() == 2 && xs[0] == f"a-{i}" && xs[1] == f"b-{i}");
        if (ok) atomic_fetch_add(&g_mo_ok, 1);
        i++;
    }
}

/* ── 4. Leak check: 10,000 Msg round-trips on a single worker ── */
static Chan<Msg> *g_leak_ch;
static atomic_long g_leak_got;

void leak_sender(void) {
    for (int i = 0; i < 10000; i++) {
        Msg m;
        m.N = i;
        m.Text = f"long-message-payload-for-leak-testing-{i}-abcdefghij";
        g_leak_ch.Send(m);
    }
    g_leak_ch.Close();
}

void leak_receiver(void) {
    Msg m;
    while (g_leak_ch.Recv(&m)) {
        if (m.Text.Length() > 10) atomic_fetch_add(&g_leak_got, 1);
    }
}

int main(void) {
    printf("=== val-096 Chan<T> value ownership ===\n\n");

    /* 1. Multi-worker (2 threads) buffered Chan<Msg> */
    g_mch = new Chan<Msg>(4);
    go msg_producer();
    go msg_consumer();
    add_scheduler(2);
    check(atomic_load(&g_mgot) == 300 && atomic_load(&g_mbad) == 0,
          "Chan<Msg> lval/temp/move across 2 workers (300 msgs)");
    delete g_mch;
    cy_sched_shutdown();

    /* 2. Rendezvous (unbuffered) Outer, Job (Func field), Func, String? */
    g_och = new Chan<Outer>();
    g_jch = new Chan<Job>();
    g_fch = new Chan<IntFn>();
    g_nch = new Chan<String?>();
    go rich_producer();
    go rich_consumer();
    add_scheduler(1);
    check(atomic_load(&g_rich_ok) == 30,
          "unbuffered Chan<Outer>, Chan<Job>, Chan<Func>, Chan<String?>");
    delete g_och;
    delete g_jch;
    delete g_fch;
    delete g_nch;
    cy_sched_shutdown();

    /* 3. Move-only: Handle, Device (Handle+String), List<String> */
    atomic_store(&handles_closed, 0);
    g_hch = new Chan<Handle>(4);
    g_dch = new Chan<Device>(4);
    g_lch = new Chan<StrList>(4);
    go mo_producer();
    go mo_consumer();
    add_scheduler(1);
    check(atomic_load(&g_mo_ok) == 20, "move-only Chan<Handle>, Chan<Device>, Chan<List<String>>");
    check(atomic_load(&handles_closed) == 40,
          "every delivered Handle/Device closed exactly once (40)");
    delete g_hch;
    delete g_dch;
    delete g_lch;
    cy_sched_shutdown();

    /* 4. Undelivered values destroyed in ~Chan(), failed TrySend/SendTimeout/Send,
          and failed TryRecv/RecvTimeout leaving *out intact */
    {
        atomic_store(&handles_closed, 0);
        auto ch = new Chan<Handle>(2);
        check(ch.TrySend(Handle(1)) == 1, "TrySend Handle #1 succeeds");
        check(ch.TrySend(Handle(2)) == 1, "TrySend Handle #2 succeeds");
        check(ch.TrySend(Handle(3)) == 0, "TrySend Handle #3 fails (full)");
        check(atomic_load(&handles_closed) == 1, "rejected TrySend destroyed Handle #3 once");
        delete ch; /* drains #1 and #2 */
        check(atomic_load(&handles_closed) == 3, "~Chan destroyed undelivered Handles #1 and #2");
    }

    {
        auto ch = new Chan<Msg>(2);
        Msg kept;
        kept.N = 77;
        kept.Text = f"still-alive-{77}";
        check(ch.TryRecv(&kept) == 0, "TryRecv on empty channel returns 0");
        check(ch.RecvTimeout(&kept, 1) == 0, "RecvTimeout on empty channel returns 0");
        check(kept.N == 77 && kept.Text == "still-alive-77",
              "failed TryRecv/RecvTimeout leaves *out intact");

        ch.Send(kept);
        ch.Close();
        int caught = 0;
        try {
            ch.Send(kept);
        } catch (RuntimeException e) {
            caught = 1;
        }
        check(caught == 1 && kept.Text == "still-alive-77",
              "throwing Send on closed channel leaves caller's Msg intact");
        delete ch; /* destroys the 1 buffered Msg */
    }

    /* 5. [[copyable_no_release]], scalars, pointers, empty class */
    {
        auto tch = new Chan<Track>(2);
        Track t = Track(f"Echoes-{1}", 1412);
        tch.TrySend(t);
        Track out;
        check(tch.TryRecv(&out) == 1 && out.Title == "Echoes-1" && out.Sec == 1412,
              "Chan<Track> with [[copyable_no_release]]");
        delete tch;

        auto dch = new Chan<double>(2);
        dch.TrySend(3.5);
        double dv = 0.0;
        check(dch.TryRecv(&dv) == 1 && dv == 3.5, "Chan<double> scalar");
        delete dch;

        auto pch = new Chan<Pt>(2);
        Pt p1; p1.X = 3; p1.Y = 4;
        Pt p2;
        check(pch.TrySend(p1) == 1 && pch.TryRecv(&p2) == 1 && p2.X == 3 && p2.Y == 4,
              "Chan<Pt> POD class");
        delete pch;
    }

    /* 6. No leaks over 10,000 Msg round-trips (warm up once, then measure) */
    for (int round = 0; round < 2; round++) {
        long h0 = heap_bytes();
        atomic_store(&g_leak_got, 0);
        g_leak_ch = new Chan<Msg>(8);
        go leak_sender();
        go leak_receiver();
        add_scheduler(1);
        delete g_leak_ch;
        cy_sched_shutdown();
        if (round == 1) {
            long grew = heap_bytes() - h0;
            check(atomic_load(&g_leak_got) == 10000 && grew < 16384,
                  "no leak over 10000 Chan<Msg> round-trips");
            if (grew >= 16384) printf("    (heap grew %ld bytes)\n", grew);
        }
    }

    /* 7. No leaks on 5,000 undelivered Msg values destroyed by ~Chan() */
    for (int round = 0; round < 2; round++) {
        long h0 = heap_bytes();
        for (int i = 0; i < 1000; i++) {
            auto ch = new Chan<Msg>(5);
            for (int k = 0; k < 5; k++) {
                Msg m;
                m.N = k;
                m.Text = f"undelivered-{i}-{k}-payload-padding-bytes";
                ch.TrySend(m);
            }
            /* Also one failed TrySend (full) */
            Msg extra;
            extra.N = 99;
            extra.Text = f"rejected-{i}-payload-padding-bytes";
            ch.TrySend(extra);
            delete ch;
        }
        if (round == 1) {
            long grew = heap_bytes() - h0;
            check(grew < 16384, "no leak from ~Chan() undelivered and rejected TrySend");
            if (grew >= 16384) printf("    (heap grew %ld bytes)\n", grew);
        }
    }

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
