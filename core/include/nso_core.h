#ifndef NSO_CORE_H
#define NSO_CORE_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void nso_core_init(const char *maps_dir);
char *nso_core_state_json(void);
void nso_core_select_all(bool checked);
void nso_core_select_range(uint32_t from_id, uint32_t to_id);
void nso_core_toggle_select(uint32_t id, bool checked);
void nso_core_toggle_auto_single(uint32_t id);

uint32_t nso_core_sync_auto_selected(
    bool turn_on,
    uint8_t hp_min,
    uint8_t mp_min,
    uint16_t map_id,
    uint8_t zone_id,
    uint32_t flags
);

void nso_core_set_viewed(uint32_t account_id);
void nso_core_control_viewed(const char *action, int32_t arg);

uint32_t nso_core_add_and_connect_tcp(
    const char *user,
    const char *pass,
    const char *char_name,
    const char *server_name,
    const char *host,
    uint16_t port,
    uint8_t server_type,
    uint8_t version_idx,
    bool connect_now
);

void nso_core_connect_existing_tcp(
    uint32_t account_id,
    const char *host,
    uint16_t port,
    uint8_t server_type,
    const char *user,
    const char *pass,
    const char *char_name,
    uint8_t version_idx
);

void nso_core_disconnect(uint32_t account_id);
void nso_core_send_chat(uint32_t account_id, const char *text);
uint32_t nso_core_bulk_import(const char *lines);
char *nso_core_exec_cmd(const char *cmd);
void nso_core_free_str(char *ptr);

#ifdef __cplusplus
}
#endif

#endif // NSO_CORE_H
