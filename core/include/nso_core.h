#ifndef NSO_CORE_H
#define NSO_CORE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void nso_host_init(const char *assets_dir, const char *data_dir);
char *nso_host_state_json(void);
char *nso_viewer_scene_json(void);

uint32_t nso_account_add(
    const char *user,
    const char *pass,
    const char *char_name,
    uint32_t server_id,
    uint8_t version_idx,
    uint32_t proxy_id,
    const char *group_name,
    bool start_now
);

void nso_account_update(
    uint32_t id,
    const char *user,
    const char *pass,
    const char *char_name,
    uint32_t server_id,
    uint8_t version_idx,
    uint32_t proxy_id,
    const char *group_name
);

void nso_account_delete(uint32_t id);
uint32_t nso_account_bulk_import(const char *raw_lines, uint32_t default_server_id, uint8_t default_version_idx);
void nso_account_start(uint32_t id);
void nso_account_stop(uint32_t id);
void nso_account_relogin(uint32_t id);
uint32_t nso_accounts_relogin_selected(void);
char *nso_cmd_exec(const char *cmd_line);
void nso_account_toggle_auto(uint32_t id);
void nso_account_set_select(uint32_t id, bool selected);
void nso_accounts_select_all(bool selected);
uint32_t nso_accounts_start_selected(void);
uint32_t nso_accounts_stop_selected(void);
uint32_t nso_accounts_auto_selected(bool turn_on);
uint32_t nso_accounts_group_selected(const char *group_name);
uint32_t nso_accounts_delete_selected(void);

uint32_t nso_config_save_global(
    uint8_t hp_min,
    uint8_t mp_min,
    uint16_t map_id,
    uint8_t zone_id,
    uint16_t attack_range,
    uint8_t skill_slot,
    uint32_t flags,
    bool apply_to_selected
);

void nso_config_save_account(
    uint32_t id,
    uint8_t hp_min,
    uint8_t mp_min,
    uint16_t map_id,
    uint8_t zone_id,
    uint16_t attack_range,
    uint8_t skill_slot,
    uint32_t flags
);

uint32_t nso_server_add(const char *name, const char *host_str, uint16_t port, uint8_t server_type);
void nso_server_delete(uint32_t id);

uint32_t nso_proxy_add(
    const char *name,
    uint8_t kind,
    const char *host_str,
    uint16_t port,
    const char *user,
    const char *pass
);
void nso_proxy_delete(uint32_t id);
char *nso_proxy_test(uint32_t id);

void nso_viewer_bind(uint32_t account_id);
void nso_viewer_tap_world(int32_t wx, int32_t wy);
void nso_viewer_set_input(int8_t dir, bool jump, bool down);
void nso_viewer_preview_map(uint16_t map_id, uint8_t tile_id, uint8_t bg_id);
void nso_viewer_preview_tick(void);
void nso_viewer_control(const char *action, int32_t arg);
void nso_viewer_select_char(const char *char_name);
void nso_viewer_send_chat(const char *text);
void nso_core_free_str(char *ptr);
uint8_t *nso_ios_render_frame(uint16_t w, uint16_t h, uint32_t *out_len);
void nso_ios_free_buf(uint8_t *ptr, uint32_t len);
void nso_ios_touch(uint8_t event_kind, int16_t lx, int16_t ly);

#ifdef __cplusplus
}
#endif

#endif // NSO_CORE_H
