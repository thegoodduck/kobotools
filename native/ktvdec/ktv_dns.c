// Hostname lookup for the static ARM build of ktvdec.
// A statically linked glibc resolves names through NSS modules loaded at run time from the system it
// runs on (a different glibc on the Kobo), which may fail or crash. This file replaces getaddrinfo /
// freeaddrinfo (the linker then doesn't pull glibc's) with a small IPv4 resolver:
//   numeric address -> /etc/hosts -> DNS over UDP to the nameservers of /etc/resolv.conf.
// Only built into the Kobo binary (build-arm.sh); the PC build uses the system's resolver.
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define MAXA 8

static int add(struct in_addr *out, int n, struct in_addr a) {
    for (int i = 0; i < n; i++) if (out[i].s_addr == a.s_addr) return n;
    if (n < MAXA) out[n++] = a;
    return n;
}

static int from_hosts(const char *name, struct in_addr *out) {
    FILE *f = fopen("/etc/hosts", "r");
    if (!f) return 0;
    char line[512];
    int n = 0;
    while (fgets(line, sizeof line, f)) {
        char *h = strchr(line, '#');
        if (h) *h = 0;
        char *save, *ip = strtok_r(line, " \t\r\n", &save), *tok;
        struct in_addr a;
        if (!ip || inet_pton(AF_INET, ip, &a) != 1) continue;
        while ((tok = strtok_r(NULL, " \t\r\n", &save)))
            if (!strcasecmp(tok, name)) n = add(out, n, a);
    }
    fclose(f);
    return n;
}

// one A query to one server; returns the number of addresses found (0 = none / failed)
static int query(struct in_addr server, const char *name, struct in_addr *out) {
    uint8_t q[512], r[1500];
    uint16_t id = (uint16_t)(time(NULL) ^ getpid() ^ (uintptr_t)name);
    int len = 12;
    memset(q, 0, 12);
    q[0] = id >> 8; q[1] = id & 0xff;
    q[2] = 0x01;            // recursion desired
    q[5] = 1;               // one question
    for (const char *p = name; *p;) {
        const char *dot = strchr(p, '.');
        int l = dot ? (int)(dot - p) : (int)strlen(p);
        if (l < 1 || l > 63 || len + l + 6 > (int)sizeof q) return 0;
        q[len++] = (uint8_t)l;
        memcpy(q + len, p, l); len += l;
        p += l; if (*p == '.') p++;
    }
    q[len++] = 0;
    q[len++] = 0; q[len++] = 1; // A
    q[len++] = 0; q[len++] = 1; // IN
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) return 0;
    struct sockaddr_in sa = { .sin_family = AF_INET, .sin_port = htons(53), .sin_addr = server };
    int n = 0;
    for (int attempt = 0; attempt < 2 && n == 0; attempt++) {
        if (sendto(s, q, len, 0, (struct sockaddr *)&sa, sizeof sa) != len) break;
        struct pollfd pf = { .fd = s, .events = POLLIN };
        if (poll(&pf, 1, 2500) <= 0) continue;
        int rl = recv(s, r, sizeof r, 0);
        if (rl < 12 || r[0] != q[0] || r[1] != q[1] || (r[3] & 0x0f) != 0) continue;
        int qd = (r[4] << 8) | r[5], an = (r[6] << 8) | r[7], o = 12;
        for (int i = 0; i < qd && o < rl; i++) { // skip the question(s)
            while (o < rl && r[o] && (r[o] & 0xc0) != 0xc0) o += r[o] + 1;
            o += (o < rl && (r[o] & 0xc0) == 0xc0) ? 2 : 1;
            o += 4;
        }
        for (int i = 0; i < an && o + 10 <= rl; i++) {
            while (o < rl && r[o] && (r[o] & 0xc0) != 0xc0) o += r[o] + 1; // name
            o += (o < rl && (r[o] & 0xc0) == 0xc0) ? 2 : 1;
            if (o + 10 > rl) break;
            int type = (r[o] << 8) | r[o + 1], rdl = (r[o + 8] << 8) | r[o + 9];
            o += 10;
            if (o + rdl > rl) break;
            if (type == 1 && rdl == 4) { struct in_addr a; memcpy(&a, r + o, 4); n = add(out, n, a); } // CNAMEs: skipped, their A records follow
            o += rdl;
        }
    }
    close(s);
    return n;
}

static int from_dns(const char *name, struct in_addr *out) {
    FILE *f = fopen("/etc/resolv.conf", "r");
    struct in_addr servers[4];
    int ns = 0;
    if (f) {
        char line[256], ip[64];
        while (ns < 4 && fgets(line, sizeof line, f))
            if (sscanf(line, " nameserver %63s", ip) == 1 && inet_pton(AF_INET, ip, &servers[ns]) == 1) ns++;
        fclose(f);
    }
    if (!ns) inet_pton(AF_INET, "127.0.0.1", &servers[ns++]);
    for (int i = 0; i < ns; i++) {
        int n = query(servers[i], name, out);
        if (n) return n;
    }
    return 0;
}

int getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **res) {
    struct in_addr addrs[MAXA];
    int n = 0;
    int port = service ? atoi(service) : 0;
    if (service && !port && strcmp(service, "0")) {
        if (!strcmp(service, "https")) port = 443;
        else if (!strcmp(service, "http")) port = 80;
        else return EAI_SERVICE;
    }
    if (hints && hints->ai_family != AF_UNSPEC && hints->ai_family != AF_INET) return EAI_FAMILY;
    if (!node) { addrs[0].s_addr = htonl((hints && (hints->ai_flags & AI_PASSIVE)) ? INADDR_ANY : INADDR_LOOPBACK); n = 1; }
    else if (inet_pton(AF_INET, node, &addrs[0]) == 1) n = 1;
    else if (hints && (hints->ai_flags & AI_NUMERICHOST)) return EAI_NONAME;
    else if (!strcasecmp(node, "localhost")) { addrs[0].s_addr = htonl(INADDR_LOOPBACK); n = 1; }
    else if (!(n = from_hosts(node, addrs))) n = from_dns(node, addrs);
    if (!n) return EAI_NONAME;
    struct addrinfo *head = NULL, **tail = &head;
    for (int i = 0; i < n; i++) {
        struct addrinfo *ai = calloc(1, sizeof *ai + sizeof(struct sockaddr_in));
        if (!ai) break;
        struct sockaddr_in *sa = (struct sockaddr_in *)(ai + 1);
        sa->sin_family = AF_INET;
        sa->sin_port = htons((uint16_t)port);
        sa->sin_addr = addrs[i];
        ai->ai_family = AF_INET;
        ai->ai_socktype = hints && hints->ai_socktype ? hints->ai_socktype : SOCK_STREAM;
        ai->ai_protocol = hints ? hints->ai_protocol : 0;
        ai->ai_addrlen = sizeof *sa;
        ai->ai_addr = (struct sockaddr *)sa;
        *tail = ai;
        tail = &ai->ai_next;
    }
    if (!head) return EAI_MEMORY;
    *res = head;
    return 0;
}

void freeaddrinfo(struct addrinfo *ai) {
    while (ai) { struct addrinfo *next = ai->ai_next; free(ai); ai = next; }
}
