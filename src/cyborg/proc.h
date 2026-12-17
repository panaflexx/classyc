/* proc.h — running tools for cyborg: argv lists, exit status, captured
   output, and a small parallel job pool. */

#ifndef CYBORG_PROC_H
#define CYBORG_PROC_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <signal.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <fcntl.h>
#include "list.h"

class Proc {
    static bool Verbose = false;

    /* ARG quoted for a shell, only when it needs it. */
    static String Quote(String arg) {
        const char *s = arg;
        if (s && *s && strpbrk(s, " \t\n\"'\\$`*?[]{}()<>|&;#~!") == null) return arg;
        String out = "'";
        for (const char *p = s ? s : ""; *p; p++) {
            if (*p == '\'') out += "'\\''";
            else out += String.Copy(p, 1);
        }
        return out + "'";
    }

    /* ARGV as one printable command line. */
    static String Show(List<String> *argv) {
        auto q = List<String>();
        for (String a in argv) q.Add(Quote(a));
        return q.Join(" ");
    }

    /* The exit status from a waitpid STATUS: the exit code, or 128 + the
       signal number. */
    static int StatusCode(int status) {
        if (WIFEXITED(status)) return WEXITSTATUS(status);
        if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
        return 1;
    }

    /* A NULL-terminated char * array over ARGV (the Strings stay owned by
       ARGV, so the array is only good while ARGV is). */
    static char **ArgvArray(List<String> *argv) {
        char **a = (char **) calloc((size_t) argv.Count() + 1, sizeof(char *));
        for (int i = 0; i < argv.Count(); i++) a[i] = (char *) (const char *) argv.Get(i);
        return a;
    }

    /* Start ARGV in DIR (null: the current directory).  The child's pid, or
       -1 when fork fails.  When exec fails the child prints why and exits
       127. */
    static int Spawn(List<String> *argv, String dir) { return SpawnQ(argv, dir, false); }

    /* Spawn, with standard output sent to /dev/null when QUIET. */
    static int SpawnQ(List<String> *argv, String dir, bool quiet) {
        if (Verbose) {
            fprintf(stderr, "+ %s\n", Show(argv));
            fflush(stderr);
        }
        fflush(stdout);
        fflush(stderr);
        char **a = ArgvArray(argv);
        int pid = fork();
        if (pid == 0) {
            if (quiet) {
                FILE *nul = fopen("/dev/null", "w");
                if (nul) dup2(fileno(nul), 1);
            }
            if (dir != null && !dir.Empty() && chdir(dir) != 0) {
                fprintf(stderr, "cyborg: cd %s: %s\n", (const char *) dir, strerror(errno));
                _exit(127);
            }
            execvp(a[0], a);
            fprintf(stderr, "cyborg: can't run %s: %s\n", a[0], strerror(errno));
            _exit(127);
        }
        free(a);
        return pid;
    }

    /* Run ARGV and wait: its exit status (see StatusCode). */
    static int Run(List<String> *argv) { return RunQ(argv, false); }

    /* Run, discarding standard output when QUIET (and not Verbose). */
    static int RunQ(List<String> *argv, bool quiet) {
        int pid = SpawnQ(argv, null, quiet && !Verbose);
        if (pid < 0) return 127;
        int status = 0;
        while (waitpid(pid, &status, 0) < 0)
            if (errno != EINTR) return 127;
        return StatusCode(status);
    }

    /* Replace this process with ARGV (for `cyborg run`, so signals and the
       exit status pass straight through).  Returns only when exec fails. */
    static int Exec(List<String> *argv) {
        if (Verbose) {
            fprintf(stderr, "+ %s\n", Show(argv));
            fflush(stderr);
        }
        fflush(stdout);
        char **a = ArgvArray(argv);
        execvp(a[0], a);
        fprintf(stderr, "cyborg: can't run %s: %s\n", a[0], strerror(errno));
        free(a);
        return 127;
    }

    /* Run ARGV and return its standard output (stderr passes through);
       *STATUS gets its exit status. */
    static String Capture(List<String> *argv, int *status_out) { return CaptureQ(argv, status_out, false); }

    /* Capture, with the child's stderr thrown away when QUIET. */
    static String CaptureQ(List<String> *argv, int *status_out, bool quiet) {
        *status_out = 127;
        if (Verbose) fprintf(stderr, "+ %s\n", Show(argv));
        int fds[2];
        if (pipe(fds) != 0) return "";
        fflush(stdout);
        char **a = ArgvArray(argv);
        int pid = fork();
        if (pid == 0) {
            dup2(fds[1], 1);
            close(fds[0]);
            close(fds[1]);
            if (quiet) {
                int nul = open("/dev/null", O_WRONLY);
                if (nul >= 0) { dup2(nul, 2); close(nul); }
            }
            execvp(a[0], a);
            if (!quiet) fprintf(stderr, "cyborg: can't run %s: %s\n", a[0], strerror(errno));
            _exit(127);
        }
        free(a);
        close(fds[1]);
        String text = "";
        char buf[4096];
        long n;
        while ((n = read(fds[0], buf, sizeof buf)) != 0) {
            if (n < 0) {
                if (errno == EINTR) continue;
                break;
            }
            text += String.Copy(buf, (int) n);
        }
        close(fds[0]);
        int status = 0;
        if (pid < 0) return text;
        while (waitpid(pid, &status, 0) < 0)
            if (errno != EINTR) return text;
        *status_out = StatusCode(status);
        return text;
    }

    /* Run a shell command line (for [steps]).  Its exit status. */
    static int Shell(String cmd, String dir) {
        auto argv = List<String>();
        argv.Add("/bin/sh");
        argv.Add("-c");
        argv.Add(cmd);
        if (Verbose) fprintf(stderr, "+ %s\n", (const char *) cmd);
        bool was = Verbose;
        Verbose = false;
        int pid = Spawn(&argv, dir);
        Verbose = was;
        if (pid < 0) return 127;
        int status = 0;
        while (waitpid(pid, &status, 0) < 0)
            if (errno != EINTR) return 127;
        return StatusCode(status);
    }

    /* Number of online CPUs (at least 1). */
    static int Cpus() {
        long n = sysconf(_SC_NPROCESSORS_ONLN);
        return n > 0 ? (int) n : 1;
    }
};

/* One unit of parallel work: commands run in order, stopping at the
   first failure. */
class Job {
    String Label;                     /* what to print when it starts */
    List<List<String>*> *Steps;       /* argv lists, owned */
    List<bool> Quiet;                 /* per step: discard its stdout */
    int Status;

    Job(String label) {
        Label = label;
        Steps = new List<List<String>*>();
        Status = 0;
    }
    ~Job() {
        for (int i = 0; i < Steps.Count(); i++) delete Steps.Get(i);
        delete Steps;
    }
    /* Append a step (the job takes ARGV). */
    void Add(owned List<String> *argv) { Steps.Add(move argv); Quiet.Add(false); }
    /* Append a step whose standard output is noise. */
    void AddQuiet(owned List<String> *argv) { Steps.Add(move argv); Quiet.Add(true); }
};

class JobPool {
    /* Run JOBS with at most WIDTH at a time; each job runs in a forked
       child that runs its steps in order.  Stops starting new jobs after a
       failure and waits for the running ones.  0 when every job
       succeeded, else the first failing status. */
    static int RunAll(List<owned Job*> *jobs, int width) {
        if (width < 1) width = 1;
        int n = jobs.Count();
        int *pids = (int *) calloc((size_t) (n > 0 ? n : 1), sizeof(int));
        int next = 0, running = 0, failed = 0;
        while (next < n || running > 0) {
            while (!failed && next < n && running < width) {
                Job *j = jobs.Get(next);
                if (!j.Label.Empty()) fprintf(stderr, "%s\n", (const char *) j.Label);
                fflush(stdout);
                fflush(stderr);
                int pid = fork();
                if (pid == 0) {
                    for (int s = 0; s < j.Steps.Count(); s++) {
                        int rc = Proc.RunQ(j.Steps.Get(s), j.Quiet.Get(s));
                        if (rc != 0) _exit(rc > 255 ? 255 : rc);
                    }
                    _exit(0);
                }
                if (pid < 0) { failed = 127; break; }
                pids[next] = pid;
                next++;
                running++;
            }
            if (running == 0) break;
            int status = 0;
            int done = waitpid(-1, &status, 0);
            if (done < 0) {
                if (errno == EINTR) continue;
                break;
            }
            for (int i = 0; i < next; i++) {
                if (pids[i] != done) continue;
                pids[i] = 0;
                running--;
                Job *j = jobs.Get(i);
                j.Status = Proc.StatusCode(status);
                if (j.Status != 0 && !failed) failed = j.Status;
                break;
            }
        }
        free(pids);
        return failed;
    }
};

#endif
