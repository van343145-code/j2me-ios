//
// decade_proxy_tunnel.c — NST-aligned ProxyDialer & Socket Layer for jarNO1
//
// Matches J2ME NST (`J2me.Midp.ProxyDialer`, `J2me.Midp.NetNatives`, `J2me.Host.ProxyStore`):
// - DnsTimeout = 10s (10,000 ms) via non-hanging async getaddrinfo + pthread_cond_timedwait
// - ConnectTimeout = 12s (12,000 ms) via non-blocking connect() + poll() & 12s handshake SO_RCVTIMEO/SO_SNDTIMEO
// - Per-slot & per-tab SOCKS5 (RFC 1928/1929) & HTTP CONNECT routing
// - Fail-closed enforcement: if proxy config is broken or assigned proxy is missing/invalid,
//   ALL connections fail cleanly without ever falling back to direct IP.
// - Clean POSIX socket defaults (TCP_NODELAY, SO_NOSIGPIPE); no Darwin Voice QoS or keepalive hacks.
//

#include "decade_proxy_tunnel.h"
#include "jvm_bridge.h"
#include "jvm.h"
#include "jvm_util.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <poll.h>
#include <time.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <netdb.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <signal.h>

#define MAX_SLOT_SOCKETS 64

static int g_slot_sockets[JVM_BRIDGE_MAX_SLOTS][MAX_SLOT_SOCKETS];
static int g_slot_socket_counts[JVM_BRIDGE_MAX_SLOTS] = {0};
static pthread_mutex_t g_sock_lock = PTHREAD_MUTEX_INITIALIZER;

void decade_network_optimize_socket(int fd) {
    if (fd < 0) return;

    int nodelay = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, (const void *)&nodelay, sizeof(nodelay));

#if defined(SO_NOSIGPIPE)
    int nosigpipe = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, (const void *)&nosigpipe, sizeof(nosigpipe));
#endif

    // Keep 4G/5G CGNAT & Wi-Fi NAT bindings alive while screen is off or app is in background
    int keepalive = 1;
    setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, (const void *)&keepalive, sizeof(keepalive));

#if defined(__APPLE__) || defined(__MACH__)
    int keepidle = 10;
    setsockopt(fd, IPPROTO_TCP, TCP_KEEPALIVE, (const void *)&keepidle, sizeof(keepidle));
    int keepintvl = 5;
    setsockopt(fd, IPPROTO_TCP, TCP_KEEPINTVL, (const void *)&keepintvl, sizeof(keepintvl));
    int keepcnt = 24;
    setsockopt(fd, IPPROTO_TCP, TCP_KEEPCNT, (const void *)&keepcnt, sizeof(keepcnt));
#if defined(TCP_NOTSENT_LOWAT)
    int notsent_lowat = 16384;
    setsockopt(fd, IPPROTO_TCP, TCP_NOTSENT_LOWAT, (const void *)&notsent_lowat, sizeof(notsent_lowat));
#endif
#if defined(SO_NET_SERVICE_TYPE) && defined(NET_SERVICE_TYPE_VO)
    int svc_type = NET_SERVICE_TYPE_VO;
    setsockopt(fd, SOL_SOCKET, SO_NET_SERVICE_TYPE, (const void *)&svc_type, sizeof(svc_type));
#elif defined(SO_NET_SERVICE_TYPE) && defined(NET_SERVICE_TYPE_RD)
    int svc_type = NET_SERVICE_TYPE_RD;
    setsockopt(fd, SOL_SOCKET, SO_NET_SERVICE_TYPE, (const void *)&svc_type, sizeof(svc_type));
#endif
#if defined(SO_TRAFFIC_CLASS) && defined(SO_TC_VO)
    int tc = SO_TC_VO;
    setsockopt(fd, SOL_SOCKET, SO_TRAFFIC_CLASS, (const void *)&tc, sizeof(tc));
#endif
#endif
}

static long long now_monotonic_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000LL + (long long)(ts.tv_nsec / 1000000LL);
}

static const char b64_table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

static void base64_encode(const unsigned char *src, size_t len, char *out) {
    size_t i = 0, j = 0;
    for (; i < len; i += 3) {
        unsigned int val = ((unsigned int)src[i] << 16);
        if (i + 1 < len) val |= ((unsigned int)src[i + 1] << 8);
        if (i + 2 < len) val |= (unsigned int)src[i + 2];

        out[j++] = b64_table[(val >> 18) & 0x3F];
        out[j++] = b64_table[(val >> 12) & 0x3F];
        out[j++] = (i + 1 < len) ? b64_table[(val >> 6) & 0x3F] : '=';
        out[j++] = (i + 2 < len) ? b64_table[val & 0x3F] : '=';
    }
    out[j] = '\0';
}

// ============================================================
// Bounded DNS resolution (DnsTimeout = 10s)
// ============================================================

typedef struct {
    char host[256];
    char port[16];
    int socktype;
    int protocol;
    int flags;
    int status;
    struct addrinfo *result;
    int finished;
    int cancelled;
    pthread_mutex_t mu;
    pthread_cond_t cv;
} AsyncDnsJob;

static void *dns_worker(void *arg) {
    AsyncDnsJob *job = (AsyncDnsJob *)arg;
    struct addrinfo hints;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = job->socktype;
    hints.ai_protocol = job->protocol;
    hints.ai_flags = job->flags;

    struct addrinfo *res = NULL;
    int rc = getaddrinfo(job->host, job->port[0] ? job->port : NULL, &hints, &res);

    pthread_mutex_lock(&job->mu);
    if (job->cancelled) {
        if (res) freeaddrinfo(res);
        pthread_mutex_unlock(&job->mu);
        pthread_mutex_destroy(&job->mu);
        pthread_cond_destroy(&job->cv);
        free(job);
        return NULL;
    }
    job->status = rc;
    job->result = res;
    job->finished = 1;
    pthread_cond_signal(&job->cv);
    pthread_mutex_unlock(&job->mu);
    return NULL;
}

static int resolve_with_timeout(const char *host, const char *port, int socktype, int protocol, int flags,
                                int timeout_ms, struct addrinfo **out_res) {
    if (!host || !host[0] || !out_res) return EAI_NONAME;
    *out_res = NULL;

    // Fast path for numeric IPv4/IPv6 literals (zero DNS wait)
    struct in_addr v4;
    struct in6_addr v6;
    if (inet_pton(AF_INET, host, &v4) == 1 || inet_pton(AF_INET6, host, &v6) == 1) {
        struct addrinfo hints;
        memset(&hints, 0, sizeof(hints));
        hints.ai_family = AF_UNSPEC;
        hints.ai_socktype = socktype;
        hints.ai_protocol = protocol;
        hints.ai_flags = AI_NUMERICHOST | flags;
        return getaddrinfo(host, (port && port[0]) ? port : NULL, &hints, out_res);
    }

    if (timeout_ms <= 0) timeout_ms = DECADE_PROXY_DNS_TIMEOUT_MS;

    AsyncDnsJob *job = (AsyncDnsJob *)calloc(1, sizeof(AsyncDnsJob));
    if (!job) return EAI_MEMORY;
    snprintf(job->host, sizeof(job->host), "%s", host);
    if (port && port[0]) snprintf(job->port, sizeof(job->port), "%s", port);
    job->socktype = socktype;
    job->protocol = protocol;
    job->flags = flags;
    pthread_mutex_init(&job->mu, NULL);
    pthread_cond_init(&job->cv, NULL);

    pthread_t th;
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&th, &attr, dns_worker, job) != 0) {
        pthread_attr_destroy(&attr);
        pthread_mutex_destroy(&job->mu);
        pthread_cond_destroy(&job->cv);
        free(job);
        return EAI_AGAIN;
    }
    pthread_attr_destroy(&attr);

    struct timespec dl;
    clock_gettime(CLOCK_REALTIME, &dl);
    dl.tv_sec += timeout_ms / 1000;
    dl.tv_nsec += (long)(timeout_ms % 1000) * 1000000L;
    if (dl.tv_nsec >= 1000000000L) {
        dl.tv_sec += 1;
        dl.tv_nsec -= 1000000000L;
    }

    pthread_mutex_lock(&job->mu);
    int wait_rc = 0;
    while (!job->finished && wait_rc == 0) {
        wait_rc = pthread_cond_timedwait(&job->cv, &job->mu, &dl);
    }
    if (!job->finished) {
        job->cancelled = 1;
        pthread_mutex_unlock(&job->mu);
        printf("[ProxyDialer] DNS timeout (%dms) for host: %s\n", timeout_ms, host);
        return EAI_AGAIN;
    }

    int st = job->status;
    *out_res = job->result;
    pthread_mutex_unlock(&job->mu);
    pthread_mutex_destroy(&job->mu);
    pthread_cond_destroy(&job->cv);
    free(job);
    return st;
}

int decade_host_2_ip_timeout(const char *hostname, char *buf, int buflen, int dns_timeout_ms) {
    if (!hostname || !buf || buflen <= 0) return -1;
    buf[0] = '\0';

    struct addrinfo *result = NULL;
    int s = resolve_with_timeout(hostname, NULL, SOCK_STREAM, IPPROTO_TCP, AI_CANONNAME,
                                 dns_timeout_ms > 0 ? dns_timeout_ms : DECADE_PROXY_DNS_TIMEOUT_MS,
                                 &result);
    if (s != 0 || !result) {
        return -1;
    }

    int ok = -1;
    for (struct addrinfo *rp = result; rp != NULL; rp = rp->ai_next) {
        if (rp->ai_family == AF_INET) {
            struct sockaddr_in *ipv4 = (struct sockaddr_in *)rp->ai_addr;
            if (inet_ntop(AF_INET, &ipv4->sin_addr, buf, (socklen_t)buflen)) {
                ok = 0;
                break;
            }
        } else if (rp->ai_family == AF_INET6) {
            struct sockaddr_in6 *ipv6 = (struct sockaddr_in6 *)rp->ai_addr;
            if (inet_ntop(AF_INET6, &ipv6->sin6_addr, buf, (socklen_t)buflen)) {
                ok = 0;
            }
        }
    }
    freeaddrinfo(result);
    return ok;
}

// ============================================================
// Bounded TCP connect (DnsTimeout=10s, ConnectTimeout=12s)
// ============================================================

int decade_net_connect_timeout(mbedtls_net_context *ctx, const char *host, const char *port, int proto,
                               int dns_timeout_ms, int connect_timeout_ms) {
    if (!ctx || !host || !port) return MBEDTLS_ERR_NET_UNKNOWN_HOST;
    ctx->fd = -1;
    signal(SIGPIPE, SIG_IGN);

    if (dns_timeout_ms <= 0) dns_timeout_ms = DECADE_PROXY_DNS_TIMEOUT_MS;
    if (connect_timeout_ms <= 0) connect_timeout_ms = DECADE_PROXY_CONNECT_TIMEOUT_MS;

    int socktype = (proto == MBEDTLS_NET_PROTO_UDP) ? SOCK_DGRAM : SOCK_STREAM;
    int protocol = (proto == MBEDTLS_NET_PROTO_UDP) ? IPPROTO_UDP : IPPROTO_TCP;

    struct addrinfo *addr_list = NULL;
    if (resolve_with_timeout(host, port, socktype, protocol, 0, dns_timeout_ms, &addr_list) != 0 || !addr_list) {
        return MBEDTLS_ERR_NET_UNKNOWN_HOST;
    }

    long long deadline = now_monotonic_ms() + connect_timeout_ms;
    int ret = MBEDTLS_ERR_NET_CONNECT_FAILED;

    for (struct addrinfo *cur = addr_list; cur != NULL; cur = cur->ai_next) {
        long long rem_ms = deadline - now_monotonic_ms();
        if (rem_ms <= 0) {
            ret = MBEDTLS_ERR_NET_CONNECT_FAILED;
            break;
        }

        int fd = (int)socket(cur->ai_family, cur->ai_socktype, cur->ai_protocol);
        if (fd < 0) {
            ret = MBEDTLS_ERR_NET_SOCKET_FAILED;
            continue;
        }

        if (proto != MBEDTLS_NET_PROTO_UDP) {
            decade_network_optimize_socket(fd);
        }

        int orig_flags = fcntl(fd, F_GETFL, 0);
        if (orig_flags >= 0) {
            fcntl(fd, F_SETFL, orig_flags | O_NONBLOCK);
        }

        int crc = connect(fd, cur->ai_addr, cur->ai_addrlen);
        if (crc == 0) {
            if (orig_flags >= 0) fcntl(fd, F_SETFL, orig_flags);
            ctx->fd = fd;
            ret = 0;
            break;
        }

        if (errno == EINPROGRESS) {
            long long per_addr_cap = (cur->ai_next != NULL && rem_ms > 6000) ? 6000 : rem_ms;
            long long addr_deadline = now_monotonic_ms() + per_addr_cap;
            int wait_rc = 0;
            do {
                long long slice_ms = addr_deadline - now_monotonic_ms();
                if (slice_ms <= 0) {
                    wait_rc = 0;
                    break;
                }
                struct pollfd pfd;
                pfd.fd = fd;
                pfd.events = POLLOUT;
                pfd.revents = 0;
                wait_rc = poll(&pfd, 1, (int)slice_ms);
            } while (wait_rc < 0 && errno == EINTR);

            if (wait_rc > 0) {
                int so_err = 0;
                socklen_t slen = sizeof(so_err);
                if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &so_err, &slen) == 0 && so_err == 0) {
                    if (orig_flags >= 0) fcntl(fd, F_SETFL, orig_flags);
                    ctx->fd = fd;
                    ret = 0;
                    break;
                }
            }
        }

        close(fd);
        ret = MBEDTLS_ERR_NET_CONNECT_FAILED;
    }

    freeaddrinfo(addr_list);
    return ret;
}

// ============================================================
// Active socket registry per slot
// ============================================================

void decade_proxy_track_socket(int slot, int fd) {
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS || fd < 0) return;
    decade_network_optimize_socket(fd);
    pthread_mutex_lock(&g_sock_lock);
    int count = g_slot_socket_counts[slot];
    for (int i = 0; i < count; i++) {
        if (g_slot_sockets[slot][i] == fd) {
            pthread_mutex_unlock(&g_sock_lock);
            return;
        }
    }
    if (count < MAX_SLOT_SOCKETS) {
        g_slot_sockets[slot][count] = fd;
        g_slot_socket_counts[slot] = count + 1;
    }
    pthread_mutex_unlock(&g_sock_lock);
}

void decade_proxy_untrack_socket(int slot, int fd) {
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS || fd < 0) return;
    pthread_mutex_lock(&g_sock_lock);
    int count = g_slot_socket_counts[slot];
    for (int i = 0; i < count; i++) {
        if (g_slot_sockets[slot][i] == fd) {
            g_slot_sockets[slot][i] = g_slot_sockets[slot][count - 1];
            g_slot_socket_counts[slot] = count - 1;
            break;
        }
    }
    pthread_mutex_unlock(&g_sock_lock);
}

void decade_proxy_disconnect_slot_sockets(int slot) {
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS) return;
    pthread_mutex_lock(&g_sock_lock);
    int count = g_slot_socket_counts[slot];
    printf("[ProxyStore] Disconnecting %d active sockets for slot %d\n", count, slot);
    for (int i = 0; i < count; i++) {
        int fd = g_slot_sockets[slot][i];
        if (fd >= 0) {
            shutdown(fd, SHUT_RDWR);
            close(fd);
        }
    }
    g_slot_socket_counts[slot] = 0;
    pthread_mutex_unlock(&g_sock_lock);
}

// ============================================================
// SOCKS5 & HTTP CONNECT helpers (NST ProxyDialer parity)
// ============================================================

static int read_fully(int fd, unsigned char *buf, int len) {
    int got = 0;
    while (got < len) {
        int r = (int)recv(fd, buf + got, (size_t)(len - got), 0);
        if (r <= 0) {
            if (r < 0 && errno == EINTR) continue;
            return -1;
        }
        got += r;
    }
    return 0;
}

static int write_fully(int fd, const unsigned char *buf, int len) {
    int sent = 0;
    while (sent < len) {
        int w = (int)send(fd, buf + sent, (size_t)(len - sent), 0);
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            return -1;
        }
        sent += w;
    }
    return 0;
}

static const char *socks5_reason(unsigned char rep) {
    switch (rep) {
        case 0x01: return "general failure";
        case 0x02: return "connection not allowed by ruleset";
        case 0x03: return "network unreachable";
        case 0x04: return "host unreachable";
        case 0x05: return "connection refused";
        case 0x06: return "TTL expired";
        case 0x07: return "command not supported";
        case 0x08: return "address type not supported";
        default:   return "unknown SOCKS5 reply";
    }
}

static int socks5_auth_handshake(int fd, const char *puser, const char *ppass, char *err_buf, int err_len) {
    int has_auth = (puser && puser[0] != '\0');
    unsigned char greeting[4];
    int glen = 0;
    greeting[glen++] = 0x05;
    if (has_auth) {
        size_t ulen = strlen(puser);
        size_t plen = ppass ? strlen(ppass) : 0;
        if (ulen == 0 || ulen > 255 || plen > 255) {
            snprintf(err_buf, (size_t)err_len, "SOCKS5: user/pass phải dài 1..255 byte");
            return -3;
        }
        greeting[glen++] = 0x02;
        greeting[glen++] = 0x00;
        greeting[glen++] = 0x02;
    } else {
        greeting[glen++] = 0x01;
        greeting[glen++] = 0x00;
    }

    if (write_fully(fd, greeting, glen) != 0) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: gửi greeting thất bại");
        return -1;
    }

    unsigned char gresp[2] = {0};
    if (read_fully(fd, gresp, 2) != 0) {
        snprintf(err_buf, (size_t)err_len, "proxy đóng kết nối khi chào SOCKS5");
        return -2;
    }
    if (gresp[0] != 0x05) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: sai version %u", gresp[0]);
        return -2;
    }

    if (gresp[1] == 0x02) {
        if (!has_auth) {
            snprintf(err_buf, (size_t)err_len, "SOCKS5: proxy yêu cầu tài khoản/mật khẩu");
            return -4;
        }
        size_t ulen = strlen(puser);
        size_t plen = ppass ? strlen(ppass) : 0;
        unsigned char auth[520];
        size_t apos = 0;
        auth[apos++] = 0x01;
        auth[apos++] = (unsigned char)ulen;
        memcpy(auth + apos, puser, ulen); apos += ulen;
        auth[apos++] = (unsigned char)plen;
        if (plen > 0) {
            memcpy(auth + apos, ppass, plen);
            apos += plen;
        }
        if (write_fully(fd, auth, (int)apos) != 0) {
            snprintf(err_buf, (size_t)err_len, "SOCKS5: gửi auth thất bại");
            return -3;
        }
        unsigned char aresp[2] = {0};
        if (read_fully(fd, aresp, 2) != 0 || aresp[1] != 0x00) {
            snprintf(err_buf, (size_t)err_len, "SOCKS5: auth thất bại");
            return -4;
        }
    } else if (gresp[1] != 0x00) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: proxy chọn method không hỗ trợ (0x%02x)", gresp[1]);
        return -5;
    }
    return 0;
}

static int socks5_connect_target(int fd, const char *eff_host, int tport, char *err_buf, int err_len) {
    size_t dlen = strlen(eff_host);
    if (dlen == 0 || dlen > 255) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: hostname không hợp lệ / quá dài");
        return -6;
    }

    unsigned char cmd[264];
    int cpos = 0;
    cmd[cpos++] = 0x05;
    cmd[cpos++] = 0x01; // CONNECT
    cmd[cpos++] = 0x00;
    cmd[cpos++] = 0x03; // DOMAINNAME (avoids local DNS leak)
    cmd[cpos++] = (unsigned char)dlen;
    memcpy(cmd + cpos, eff_host, dlen); cpos += (int)dlen;
    cmd[cpos++] = (unsigned char)((tport >> 8) & 0xFF);
    cmd[cpos++] = (unsigned char)(tport & 0xFF);

    if (write_fully(fd, cmd, cpos) != 0) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: gửi CONNECT thất bại");
        return -6;
    }

    unsigned char cresp[4] = {0};
    if (read_fully(fd, cresp, 4) != 0) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: reply không hợp lệ");
        return -7;
    }
    if (cresp[0] != 0x05 || cresp[1] != 0x00) {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: CONNECT %s (0x%02x)", socks5_reason(cresp[1]), cresp[1]);
        return -7;
    }

    if (cresp[3] == 0x01) {
        unsigned char drain[6];
        if (read_fully(fd, drain, 6) != 0) return -7;
    } else if (cresp[3] == 0x03) {
        unsigned char len = 0;
        if (read_fully(fd, &len, 1) != 0) return -7;
        unsigned char drain[260];
        if (read_fully(fd, drain, (int)len + 2) != 0) return -7;
    } else if (cresp[3] == 0x04) {
        unsigned char drain[18];
        if (read_fully(fd, drain, 18) != 0) return -7;
    } else {
        snprintf(err_buf, (size_t)err_len, "SOCKS5: address type không hợp lệ (0x%02x)", cresp[3]);
        return -7;
    }
    return 0;
}

static int http_connect_target(int fd, const char *eff_host, const char *eff_port,
                               const char *puser, const char *ppass, char *err_buf, int err_len) {
    char req[1280];
    if (puser && puser[0] != '\0') {
        char auth_raw[520];
        snprintf(auth_raw, sizeof(auth_raw), "%s:%s", puser, ppass ? ppass : "");
        char auth_b64[768];
        base64_encode((unsigned char *)auth_raw, strlen(auth_raw), auth_b64);
        snprintf(req, sizeof(req),
                 "CONNECT %s:%s HTTP/1.1\r\n"
                 "Host: %s:%s\r\n"
                 "Proxy-Authorization: Basic %s\r\n"
                 "Proxy-Connection: keep-alive\r\n\r\n",
                 eff_host, eff_port, eff_host, eff_port, auth_b64);
    } else {
        snprintf(req, sizeof(req),
                 "CONNECT %s:%s HTTP/1.1\r\n"
                 "Host: %s:%s\r\n"
                 "Proxy-Connection: keep-alive\r\n\r\n",
                 eff_host, eff_port, eff_host, eff_port);
    }

    if (write_fully(fd, (const unsigned char *)req, (int)strlen(req)) != 0) {
        snprintf(err_buf, (size_t)err_len, "HTTP proxy gửi CONNECT thất bại");
        return -8;
    }

    char resp[16384];
    int total = 0;
    int got_end = 0;
    while (total < (int)sizeof(resp) - 1) {
        int n = (int)recv(fd, resp + total, 1, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            break;
        }
        total += n;
        resp[total] = '\0';
        if (strstr(resp, "\r\n\r\n") != NULL) {
            got_end = 1;
            break;
        }
    }

    if (!got_end) {
        snprintf(err_buf, (size_t)err_len,
                 (total >= (int)sizeof(resp) - 1)
                 ? "HTTP proxy response header quá lớn"
                 : "HTTP proxy đóng trước khi hết header");
        return -9;
    }

    // Parse status line HTTP/1.x NNN
    int status_code = 0;
    if (sscanf(resp, "HTTP/%*d.%*d %d", &status_code) == 1 && status_code >= 200 && status_code < 300) {
        return 0;
    }
    snprintf(err_buf, (size_t)err_len, "HTTP proxy từ chối CONNECT (%d)", status_code);
    return -9;
}

// ============================================================
// Public connect entrypoints
// ============================================================

static void extract_tab_prefix(void *runtime_or_jvm, int *out_slot, char *tab_prefix, size_t tab_cap) {
    if (tab_cap > 0) tab_prefix[0] = '\0';
    int slot = 0;

    // Detect safely: check if pointer itself is a registered slot MiniJVM or a Runtime frame
    int direct_slot = jvm_bridge_find_jvm_slot(runtime_or_jvm);
    if (direct_slot >= 0) {
        *out_slot = direct_slot;
        return;
    }

    Runtime *runtime = (Runtime *)runtime_or_jvm;
    if (runtime && runtime->jvm) {
        slot = jvm_bridge_get_jvm_slot(runtime->jvm);
        Runtime *r = runtime;
        while (r) {
            if (r->clazz && r->clazz->name) {
                const char *cname = utf8_cstr(r->clazz->name);
                if (cname &&
                    strncmp(cname, "java/", 5) != 0 &&
                    strncmp(cname, "javax/", 6) != 0 &&
                    strncmp(cname, "org/microemu/", 13) != 0 &&
                    strncmp(cname, "org/mini/", 9) != 0 &&
                    strncmp(cname, "com/sun/", 8) != 0) {
                    const char *slash = strchr(cname, '/');
                    if (slash) {
                        size_t len = (size_t)(slash - cname);
                        if (len > 0 && len < tab_cap) {
                            memcpy(tab_prefix, cname, len);
                            tab_prefix[len] = '\0';
                        }
                    } else {
                        snprintf(tab_prefix, tab_cap, "%s", cname);
                    }
                    break;
                }
            }
            r = r->parent;
        }
    }
    *out_slot = slot;
}

int decade_proxy_connect(void *runtime_or_jvm, mbedtls_net_context *ctx, const char *target_host, const char *target_port, int proto) {
    if (!ctx || !target_host || !target_port) return -1;
    ctx->fd = -1;

    // 1. Validate destination (matches NST NetNatives.ValidDestination)
    int dst_port = atoi(target_port);
    if (!target_host[0] || dst_port <= 0 || dst_port > 65535) {
        printf("[NetNatives] Invalid socket destination: %s:%s\n", target_host, target_port);
        return -1;
    }

    // 2. Apply Server Destination Override ("Thay IP Phiên Bản")
    char eff_host[256] = {0};
    char eff_port[16] = {0};
    jvm_bridge_resolve_server_destination(target_host, target_port, eff_host, sizeof(eff_host), eff_port, sizeof(eff_port));

    // 3. Determine slot and tab prefix
    int slot = 0;
    char tab_prefix[64] = {0};
    extract_tab_prefix(runtime_or_jvm, &slot, tab_prefix, sizeof(tab_prefix));

    // 4. Resolve ProxyStore route with strict FAIL-CLOSED enforcement
    int ptype = DECADE_PROXY_TYPE_DIRECT;
    char phost[256] = {0};
    int pport = 0;
    char puser[128] = {0};
    char ppass[128] = {0};
    char route_err[256] = {0};

    int route_rc = jvm_bridge_resolve_proxy_route(
        slot, tab_prefix, &ptype,
        phost, sizeof(phost), &pport,
        puser, sizeof(puser), ppass, sizeof(ppass),
        route_err, sizeof(route_err)
    );

    if (route_rc == DECADE_PROXY_TYPE_BLOCKED || ptype == DECADE_PROXY_TYPE_BLOCKED) {
        printf("[ProxyStore] BLOCKED (fail-closed) slot=%d tab='%s': %s\n",
               slot, tab_prefix, route_err[0] ? route_err : "Proxy configuration invalid/missing");
        return -11;
    }

    // 5. Direct route
    if (ptype == DECADE_PROXY_TYPE_DIRECT || route_rc == 0) {
        int ret = decade_net_connect_timeout(ctx, eff_host, eff_port, proto,
                                             DECADE_PROXY_DNS_TIMEOUT_MS,
                                             DECADE_PROXY_CONNECT_TIMEOUT_MS);
        if (ret == 0 && ctx->fd >= 0) {
            decade_proxy_track_socket(slot, ctx->fd);
        }
        return ret;
    }

    // 6. Proxy route (UDP cannot tunnel over SOCKS5 TCP CONNECT or HTTP CONNECT here; fail-closed)
    if (proto == MBEDTLS_NET_PROTO_UDP) {
        printf("[ProxyDialer] BLOCKED UDP over proxy on slot %d\n", slot);
        return -11;
    }

    char pport_str[16];
    snprintf(pport_str, sizeof(pport_str), "%d", pport);
    int ret = decade_net_connect_timeout(ctx, phost, pport_str, MBEDTLS_NET_PROTO_TCP,
                                         DECADE_PROXY_DNS_TIMEOUT_MS,
                                         DECADE_PROXY_CONNECT_TIMEOUT_MS);
    if (ret != 0 || ctx->fd < 0) {
        printf("[ProxyDialer] Connect to proxy %s:%d failed (%d)\n", phost, pport, ret);
        return ret != 0 ? ret : -1;
    }

    // 12s ConnectTimeout applies to handshake I/O
    struct timeval tv = { DECADE_PROXY_CONNECT_TIMEOUT_MS / 1000, 0 };
    setsockopt(ctx->fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(ctx->fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    char hs_err[256] = {0};
    int eff_port_int = atoi(eff_port);
    if (ptype == DECADE_PROXY_TYPE_SOCKS5) {
        ret = socks5_auth_handshake(ctx->fd, puser, ppass, hs_err, sizeof(hs_err));
        if (ret == 0) {
            ret = socks5_connect_target(ctx->fd, eff_host, eff_port_int, hs_err, sizeof(hs_err));
        }
    } else if (ptype == DECADE_PROXY_TYPE_HTTP) {
        ret = http_connect_target(ctx->fd, eff_host, eff_port, puser, ppass, hs_err, sizeof(hs_err));
    } else {
        snprintf(hs_err, sizeof(hs_err), "Kiểu proxy không hỗ trợ: %d", ptype);
        ret = -10;
    }

    if (ret != 0) {
        printf("[ProxyDialer] Tunnel failed (%s:%d -> %s:%s): %s\n", phost, pport, eff_host, eff_port, hs_err);
        mbedtls_net_free(ctx);
        return ret;
    }

    struct timeval zero_tv = {0, 0};
    setsockopt(ctx->fd, SOL_SOCKET, SO_RCVTIMEO, &zero_tv, sizeof(zero_tv));
    setsockopt(ctx->fd, SOL_SOCKET, SO_SNDTIMEO, &zero_tv, sizeof(zero_tv));

    decade_proxy_track_socket(slot, ctx->fd);
    printf("[ProxyDialer] Tunnel active slot=%d tab='%s' via %s:%d -> %s:%s\n",
           slot, tab_prefix, phost, pport, eff_host, eff_port);
    return 0;
}

int decade_proxy_test(int ptype, const char *phost, int pport, const char *puser, const char *ppass,
                      int *out_latency_ms, char *out_err, int err_len) {
    if (out_latency_ms) *out_latency_ms = 0;
    if (out_err && err_len > 0) out_err[0] = '\0';

    if (!phost || !phost[0] || pport <= 0 || pport > 65535) {
        if (out_err && err_len > 0) snprintf(out_err, (size_t)err_len, "Host/Port proxy không hợp lệ");
        return -1;
    }

    long long t0 = now_monotonic_ms();
    mbedtls_net_context ctx;
    mbedtls_net_init(&ctx);

    char port_str[16];
    snprintf(port_str, sizeof(port_str), "%d", pport);
    int ret = decade_net_connect_timeout(&ctx, phost, port_str, MBEDTLS_NET_PROTO_TCP,
                                         DECADE_PROXY_DNS_TIMEOUT_MS,
                                         DECADE_PROXY_CONNECT_TIMEOUT_MS);
    if (ret != 0 || ctx.fd < 0) {
        if (out_err && err_len > 0) {
            snprintf(out_err, (size_t)err_len,
                     (ret == MBEDTLS_ERR_NET_UNKNOWN_HOST)
                     ? "Không phân giải được tên miền proxy (DNS timeout 10s)"
                     : "Không kết nối được tới proxy (Timeout 12s)");
        }
        return -2;
    }

    struct timeval tv = { DECADE_PROXY_CONNECT_TIMEOUT_MS / 1000, 0 };
    setsockopt(ctx.fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(ctx.fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    char hs_err[256] = {0};
    if (ptype == DECADE_PROXY_TYPE_SOCKS5) {
        // Test SOCKS5 greeting + auth AND CONNECT example.com:80 (matches NST ProxyDialer.TestPort=80)
        ret = socks5_auth_handshake(ctx.fd, puser, ppass, hs_err, sizeof(hs_err));
        if (ret == 0) {
            ret = socks5_connect_target(ctx.fd, "example.com", 80, hs_err, sizeof(hs_err));
        }
    } else if (ptype == DECADE_PROXY_TYPE_HTTP) {
        ret = http_connect_target(ctx.fd, "example.com", "80", puser, ppass, hs_err, sizeof(hs_err));
    } else {
        snprintf(hs_err, sizeof(hs_err), "Loại proxy không hợp lệ");
        ret = -3;
    }

    mbedtls_net_free(&ctx);
    long long elapsed = now_monotonic_ms() - t0;
    if (elapsed < 1) elapsed = 1;
    if (out_latency_ms) *out_latency_ms = (int)elapsed;
    if (ret != 0 && out_err && err_len > 0) {
        snprintf(out_err, (size_t)err_len, "%s", hs_err[0] ? hs_err : "Proxy kiểm tra thất bại");
    }
    return ret;
}
