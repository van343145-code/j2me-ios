#ifndef DECADE_PROXY_TUNNEL_H
#define DECADE_PROXY_TUNNEL_H

#include "../minijvm/utils/https/mbedtls/include/mbedtls/net_sockets.h"

#ifdef __cplusplus
extern "C" {
#endif

#define DECADE_PROXY_TYPE_BLOCKED -2
#define DECADE_PROXY_TYPE_DIRECT  -1
#define DECADE_PROXY_TYPE_SOCKS5   0
#define DECADE_PROXY_TYPE_HTTP     1

// NST ProxyDialer timeout constants
#define DECADE_PROXY_DNS_TIMEOUT_MS     10000
#define DECADE_PROXY_CONNECT_TIMEOUT_MS 12000

/// Connect a socket context with NST ProxyDialer (10s DNS timeout, 12s Connect timeout)
/// and fail-closed ProxyStore routing (per-tab & per-slot SOCKS5 / HTTP CONNECT).
/// Returns 0 on success, negative error code on failure.
int decade_proxy_connect(void *runtime_or_jvm, mbedtls_net_context *ctx, const char *target_host, const char *target_port, int proto);

/// Direct TCP/UDP connect bounded by explicit DNS timeout (ms) and Connect timeout (ms).
int decade_net_connect_timeout(mbedtls_net_context *ctx, const char *host, const char *port, int proto,
                               int dns_timeout_ms, int connect_timeout_ms);

/// DNS hostname lookup bounded by explicit timeout (ms).
int decade_host_2_ip_timeout(const char *hostname, char *buf, int buflen, int dns_timeout_ms);

/// Apply standard POSIX socket defaults (TCP_NODELAY, SO_NOSIGPIPE) without Darwin Voice QoS hacks.
void decade_network_optimize_socket(int fd);

/// Track / untrack / disconnect active sockets per slot.
void decade_proxy_track_socket(int slot, int fd);
void decade_proxy_untrack_socket(int slot, int fd);
void decade_proxy_disconnect_slot_sockets(int slot);

/// Test a proxy endpoint using ProxyDialer timeouts and greeting/CONNECT verification.
int decade_proxy_test(int ptype, const char *phost, int pport, const char *puser, const char *ppass,
                      int *out_latency_ms, char *out_err, int err_len);

#ifdef __cplusplus
}
#endif

#endif /* DECADE_PROXY_TUNNEL_H */
