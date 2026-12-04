#ifndef JVM_BRIDGE_H
#define JVM_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

#define JVM_BRIDGE_MAX_SLOTS 100

/// 3D supersampling scale factor (shared by M3G and MascotCapsule).
/// Set by jvm_bridge_init, read by j2me_m3g_jni.c and MC3D via system property.
extern int g_render_3d_scale;

// ============================================================
// Multi-slot JVM lifecycle
// ============================================================

/// Initialize a slot from 0 through JVM_BRIDGE_MAX_SLOTS - 1.
int jvm_bridge_init_slot(int slot, const char *res_root, const char *save_root, const char *midlet_jar,
                         int screen_width, int screen_height, int render_3d_scale,
                         int fps_limit);

/// Run a MIDlet in a specific slot session via MIDletRunner.
int jvm_bridge_run_midlet_slot(int slot, const char *midlet_jar_path);

/// Free a stopped slot. If it is still initializing or running, request stop first.
void jvm_bridge_destroy_slot(int slot);

/// Destroy all active slot sessions.
void jvm_bridge_destroy_all(void);

// ============================================================
// Slot focus & identification
// ============================================================

/// Set the currently focused slot (which receives input and renders to main screen).
void jvm_bridge_set_focused_slot(int slot);

/// Get the currently focused slot index.
int jvm_bridge_get_focused_slot(void);

/// Determine which slot index owns the given MiniJVM pointer.
int jvm_bridge_get_jvm_slot(void *jvm_ptr);
int jvm_bridge_find_jvm_slot(void *jvm_ptr);
int jvm_bridge_get_active_slot_count(void);
int jvm_bridge_is_jvm_visible(void *jvm_ptr);
void jvm_bridge_adjust_native_heap(int slot, void *expected_jvm, long long delta);

// ============================================================
// Slot control & status
// ============================================================

/// Request graceful MIDlet stop for a slot.
void jvm_bridge_request_stop_slot(int slot);

/// Request graceful MIDlet stop for all slots.
void jvm_bridge_request_stop_all(void);

/// Check if stop has been requested for a slot.
int jvm_bridge_is_slot_stop_requested(int slot);

/// Check if a slot is currently active and running.
int jvm_bridge_is_slot_running(int slot);

// ============================================================
// Per-slot & Per-tab proxy configuration (NST ProxyStore fail-closed)
// ============================================================

/// Global fail-closed flag when proxy_config.json is corrupted/unreadable.
void jvm_bridge_set_proxy_config_broken(int broken, const char *reason);
int jvm_bridge_is_proxy_config_broken(char *out_reason, int out_len);

/// Configure screen default proxy for a slot.
/// @param type -2 = BLOCKED (fail-closed), -1 = DIRECT (no proxy), 0 = SOCKS5, 1 = HTTP CONNECT
void jvm_bridge_set_slot_proxy(int slot, int type, const char *host, int port, const char *user, const char *pass);

/// Get configured screen default proxy for a slot. Returns 1 if proxy is active, 0 if direct, -2 if blocked.
int jvm_bridge_get_slot_proxy(int slot, int *out_type, char *out_host, int host_len, int *out_port, char *out_user, int user_len, char *out_pass, int pass_len);

/// Configure tab-specific proxy for an internal game tab (prefix e.g. "a", "b", "1").
/// @param type -2 = BLOCKED (fail-closed), -1 = DIRECT, 0 = SOCKS5, 1 = HTTP CONNECT
void jvm_bridge_set_tab_proxy(int slot, const char *tab_prefix, int type, const char *host, int port, const char *user, const char *pass);

/// Get tab-specific proxy. Returns 1 if found, 0 if not configured, -2 if blocked.
int jvm_bridge_get_tab_proxy(int slot, const char *tab_prefix, int *out_type, char *out_host, int host_len, int *out_port, char *out_user, int user_len, char *out_pass, int pass_len);

/// Clear all tab-specific proxies for a slot.
void jvm_bridge_clear_tab_proxies(int slot);

/// Resolve effective route for (slot, tab_prefix) following fail-closed semantics.
/// Returns 1 if proxy active, 0 if direct allowed, -2 if blocked (out_err populated).
int jvm_bridge_resolve_proxy_route(int slot, const char *tab_prefix,
                                   int *out_type, char *out_host, int host_len, int *out_port,
                                   char *out_user, int user_len, char *out_pass, int pass_len,
                                   char *out_err, int err_len);

/// Forcibly disconnect active network sockets for a slot (to reconnect over new proxy).
void jvm_bridge_disconnect_slot_sockets(int slot);

/// Test a proxy with NST ProxyDialer timeouts (10s DNS, 12s Connect) and protocol handshake.
/// Returns 0 on success (with latency_ms populated), negative on failure (with out_err populated).
int jvm_bridge_test_proxy(int type, const char *host, int port, const char *user, const char *pass,
                          int *out_latency_ms, char *out_err, int err_len);

// ============================================================
// Server Destination Override ("Thay IP Phiên Bản")
// ============================================================

/// Set global server destination override (changes game server target IP & Port).
void jvm_bridge_set_server_override(int enabled, const char *host, int port);

/// Add a specific server redirection rule (e.g. old_ip: "27.0.14.73" -> new_ip: "103.179.188.45", port: 14444).
void jvm_bridge_add_server_redirect_rule(const char *old_ip, const char *new_ip, int port);

/// Clear all specific server redirection rules.
void jvm_bridge_clear_server_redirect_rules(void);

/// Resolve effective destination host & port after applying Server Destination Override.
int jvm_bridge_resolve_server_destination(const char *in_host, const char *in_port, char *out_host, int out_host_len, char *out_port, int out_port_len);

// ============================================================
// Backward compatibility & RAM/Stats
// ============================================================

int jvm_bridge_init(const char *res_root, const char *save_root, const char *midlet_jar,
                    int screen_width, int screen_height, int render_3d_scale,
                    int fps_limit);
int jvm_bridge_run_midlet(const char *midlet_jar_path);
void jvm_bridge_destroy(void);
void jvm_bridge_set_save_root(const char *save_root);
void jvm_bridge_request_stop(void);
int jvm_bridge_is_stop_requested(void);
void jvm_bridge_clean_ram(void);
long long jvm_bridge_get_used_ram_kb(void);
double jvm_bridge_get_cpu_usage_percent(void);
long long jvm_bridge_get_slot_ram_kb(int slot);
double jvm_bridge_get_slot_cpu_usage_percent(int slot);
void jvm_bridge_record_wait_diag(const char *caller_cls, const char *caller_method, long long waitms, int wret, int save_count, int reason_code);
void jvm_bridge_copy_wait_diag(char *out_buf, int out_len);

#ifdef __cplusplus
}
#endif

#endif /* JVM_BRIDGE_H */
