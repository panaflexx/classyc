/* fake-llm.cy — a stand-in for llama-server, for test.sh.

   Serves POST /v1/chat/completions on 127.0.0.1, on a free port it prints
   first.  It answers by rule, so the game's model path can be tested
   without a model:

     a request with a json_schema (reading a line as a command):
         "lever" in the line   → {"verb":"pull","object":"slab","with":""}
                                 (the game should repair this to
                                 "pry slab with bar": the verb from "lever",
                                 the bar from "iron")
         "closer look" ...well → {"verb":"examine","object":"well","with":""}
         "paper"               → {"intent":"insult","verb":"chat",...}
         anything else         → {"verb":"chat","object":"","with":""}
     any other request (banter):
         "FAKE: heard <the surveyor's line>", then "[comeback]" when the
         prompt asks for one (an insult) and "[remembers the slab]" when its
         RECENTLY events include scoring for prying the slab

   Runs until killed.  ./bin/classyc -I include test/fake-llm.cy -eg */

#include <stdio.h>
#include <string.h>
#include "tcp.h"

/* The text after the last MARK in BODY, up to the closing quote of the JSON
   string it sits in. */
static String after_last(String body, const char *mark) {
    const char *b = body;
    const char *p = NULL;
    for (const char *q = strstr(b, mark); q != NULL; q = strstr(q + 1, mark)) p = q;
    if (p == NULL) return "";
    p += strlen(mark);
    int n = 0;
    while (p[n] != 0 && !(p[n] == '"' && (n == 0 || p[n - 1] != '\\'))) n++;
    return String.Copy(p, n);
}

static String jesc(String s) {
    return s.Replace("\\", "\\\\").Replace("\"", "\\\"");
}

static String answer(String body) {
    if (body.Contains("json_schema")) {
        String line = after_last(body, "Player: ");
        if (line.Contains("lever")) return "{\"verb\":\"pull\",\"object\":\"slab\",\"with\":\"\"}";
        if (line.Contains("closer look") && line.Contains("well"))
            return "{\"verb\":\"examine\",\"object\":\"well\",\"with\":\"\"}";
        if (line.Contains("paper")) return "{\"intent\":\"insult\",\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}";
        return "{\"verb\":\"chat\",\"object\":\"\",\"with\":\"\"}";
    }
    String said = after_last(body, "SURVEYOR: ");
    String last = after_last(body, "FACTS: ");   /* this remark's facts, not an example's */
    String out = "FAKE: heard " + said;
    if (last.Contains("comeback")) out += " [comeback]";
    if (last.Contains("RECENTLY") && last.Contains("pry slab") && last.Contains("earned points"))
        out += " [remembers the slab]";
    return out;
}

static void serve(int fd) {
    char buf[65536];
    int got = 0;
    int head_end = -1;
    long length = 0;
    while (got < (int) sizeof buf - 1) {
        int n = tcp_read(fd, buf + got, (int) sizeof buf - 1 - got);
        if (n <= 0) break;
        got += n;
        buf[got] = 0;
        if (head_end < 0) {
            char *e = strstr(buf, "\r\n\r\n");
            if (e == NULL) continue;
            head_end = (int) (e - buf) + 4;
            char *cl = strstr(buf, "Content-Length:");
            if (cl == NULL) cl = strstr(buf, "content-length:");
            if (cl != NULL) length = atol(cl + 15);
        }
        if (head_end >= 0 && got - head_end >= length) break;
    }
    if (head_end < 0) return;
    String body = String.Copy(buf + head_end, got - head_end);
    String content = answer(body);
    String json = "{\"choices\":[{\"index\":0,\"message\":{\"role\":\"assistant\",\"content\":\"" + jesc(content)
                  + "\"}}]}";
    String resp = f"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {json.Length()}\r\nConnection: close\r\n\r\n" + json;
    tcp_write(fd, (char *) resp, (int) resp.Length());
}

int main() {
    int srv = tcp_listen("127.0.0.1", 0, 8);
    if (srv < 0) {
        fprintf(stderr, "fake-llm: can't listen\n");
        return 1;
    }
    printf("%d\n", tcp_bound_port(srv));
    fflush(stdout);
    for (;;) {
        int fd = tcp_accept(srv);
        if (fd < 0) continue;
        serve(fd);
        tcp_close(fd);
    }
    return 0;
}
