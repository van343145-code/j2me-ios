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

// Bitmask flags for nso_core_sync_auto_selected:
// 0: attack, 1: pot, 2: goback, 3: loot, 4: sell, 5: party,
// 6: buff, 7: elite, 8: cave, 9: pk, 10: clone, 11: upgrade, 12: reconnect
uint32_t nso_core_sync_auto_selected(
    bool turn_on,
    uint8_t hp_min,
    uint8_t mp_min,
    uint16_t map_id,
    uint8_t zone_id,
    uint32_t flags
);

// Pass 0 to close game window (0 FPS headless); >0 to attach UI window
void nso_core_set_viewed(uint32_t account_id);
void nso_core_control_viewed(const char *action, int32_t arg);
uint32_t nso_core_bulk_import(const char *lines);
char *nso_core_exec_cmd(const char *cmd);
void nso_core_free_str(char *ptr);

#ifdef __cplusplus
}
#endif

#endif // NSO_CORE_H
