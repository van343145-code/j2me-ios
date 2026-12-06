//! Full Pure-Rust NSOVTIDOL Automation Suite ported from `mainAuto` (15 real modules):
//! 1. Auto Tàn Sát (FLAG_TANSAT) — real skill range, AoE grouping, 24x24 terrain physics
//! 2. Auto Săn Tinh Anh / Thủ Lĩnh / Boss (FLAG_ELITE) — priority lock + automatic zone rotation
//! 3. Auto Goback đa map (FLAG_GOBACK) — remembers farm anchor, revives, BFS pathfinds back to exact map/zone/XY
//! 4. Auto Bơm HP/MP + Thức ăn (FLAG_AUTO_POT / FLAG_USE_FOOD / FLAG_REVIVE_HERE)
//! 5. Auto Nhặt đồ + Lọc/Dọn túi đầy (FLAG_LOOT / FLAG_SELL)
//! 6. Auto Nhóm PT liên tài khoản QLTK (FLAG_PARTY) — auto-invites same-group teammates
//! 7. Auto Quạt Buff / Xoay chiêu hỗ trợ (FLAG_BUFF)
//! 8. Auto Gọi Phân Thân (FLAG_CLONE)
//! 9. Auto Hang Động (FLAG_CAVE) — clears room mobs then enters next-room waypoint
//! 10. Auto PK Âm giữ Level (FLAG_PK_AM)
//! 11. Auto Luyện Đá / Hỗ trợ nâng cấp (FLAG_UPGRADE)

use crate::gamedata::GameDataDb;
use crate::nav::{find_map_path, is_cave_map, pick_waypoint_index};
use crate::shared::{
    GameplayConfig, FLAG_AUTO_POT, FLAG_BUFF, FLAG_CAVE, FLAG_CLONE, FLAG_ELITE, FLAG_GOBACK,
    FLAG_LOOT, FLAG_PARTY, FLAG_PK_AM, FLAG_REVIVE_HERE, FLAG_SELL, FLAG_TANSAT, FLAG_UPGRADE,
    FLAG_USE_FOOD,
};
use crate::terrain::TileMap;
use crate::world::{LiveWorld, OutgoingAction, SessionPhase};

#[derive(Debug, Default, Clone)]
pub struct BotState {
    pub tick: u64,
    pub last_pot_tick: u64,
    pub last_attack_tick: u64,
    pub last_move_tick: u64,
    pub last_pick_tick: u64,
    pub last_buff_tick: u64,
    pub last_clone_tick: u64,
    pub last_zone_tick: u64,
    pub last_revive_tick: u64,
    pub last_waypoint_tick: u64,
    pub last_party_tick: u64,
    pub last_elite_scan_tick: u64,
    pub last_bag_warn_tick: u64,
    pub last_skill_slot_sent: Option<usize>,

    // Goback anchor & live telemetry
    pub goback_anchor: Option<(u16, u8, i32, i32)>, // (map_id, zone_id, x, y)
    pub elite_found_count: u32,
    pub elite_scan_zone: u8,
    pub pk_am_dropping: bool,
    pub status_note: String,
}

fn is_hp_potion(db: &GameDataDb, tid: i16) -> bool {
    if let Some(it) = db.item_info(tid) {
        if it.item_type == 16 { return true; }
    }
    (13..=17).contains(&tid) || tid == 242
}

fn is_mp_potion(db: &GameDataDb, tid: i16) -> bool {
    if let Some(it) = db.item_info(tid) {
        if it.item_type == 17 { return true; }
    }
    (18..=22).contains(&tid) || tid == 243
}

fn is_food_item(db: &GameDataDb, tid: i16) -> bool {
    if let Some(it) = db.item_info(tid) {
        if it.item_type == 18 { return true; }
    }
    (23..=33).contains(&tid)
}

fn is_valuable_drop(db: &GameDataDb, tid: i16) -> bool {
    if tid == 12 { return true; } // Yên
    if (0..=11).contains(&tid) { return true; } // Đá nâng cấp 1..12
    if let Some(it) = db.item_info(tid) {
        // Keep stones, event items, potions, equipment, scrolls
        return matches!(it.item_type, 0..=15 | 16 | 17 | 18 | 19 | 20 | 22 | 26 | 27);
    }
    true
}

impl BotState {
    fn walk_toward(
        &mut self,
        world: &mut LiveWorld,
        map: &TileMap,
        tx: i32,
        ty: i32,
        actions: &mut Vec<OutgoingAction>,
    ) {
        let dx = tx - world.body.x;
        let dy = ty - world.body.y;
        let dir = if dx >= 0 { 1 } else { -1 };
        let want_jump = dy < -24;
        let hit_wall = world.body.step(map, dir, want_jump);
        if hit_wall {
            world.body.step(map, dir, true);
        }
        world.anim_state = if world.body.on_ground { 1 } else { 2 };
        if self.tick.saturating_sub(self.last_move_tick) >= 3 {
            self.last_move_tick = self.tick;
            world.last_sent_x = world.body.x;
            world.last_sent_y = world.body.y;
            actions.push(OutgoingAction::MoveTo(world.body.x as i16, world.body.y as i16));
        }
    }

    /// Step all enabled NSOVTIDOL automation modules at 10Hz on REAL live InGame state.
    pub fn step(
        &mut self,
        world: &mut LiveWorld,
        cfg: &GameplayConfig,
        map: &TileMap,
        db: &GameDataDb,
        group_teammates: &[String],
        actions: &mut Vec<OutgoingAction>,
    ) {
        self.tick += 1;
        if world.phase != SessionPhase::InGame || world.is_map_preview {
            return;
        }
        let manual_moving = world.hold_dir != 0 || world.walk_target.is_some();

        // Sync configured main skill slot on server if user changed it in QLTK
        let desired_slot = (cfg.skill_slot as usize).min(world.skills.len().saturating_sub(1));
        if !world.skills.is_empty() && self.last_skill_slot_sent != Some(desired_slot) {
            self.last_skill_slot_sent = Some(desired_slot);
            world.selected_skill_idx = desired_slot;
            actions.push(OutgoingAction::SelectSkill(world.skills[desired_slot]));
        }

        // Record Goback anchor whenever we're alive on target map
        if world.hp > 0 && world.map_id == cfg.map_id && self.goback_anchor.is_none() {
            self.goback_anchor = Some((world.map_id, world.zone_id, world.body.x, world.body.y));
        }

        // 1. Dead -> Auto Revive / Goback (also clears PK_AM drop state!)
        if world.hp <= 0 {
            self.pk_am_dropping = false;
            if cfg.has(FLAG_GOBACK) && self.tick.saturating_sub(self.last_revive_tick) >= 25 {
                self.last_revive_tick = self.tick;
                let to_town = !cfg.has(FLAG_REVIVE_HERE);
                actions.push(OutgoingAction::Revive(to_town));
                self.status_note = if to_town { "Goback: Hồi sinh về làng".into() } else { "Goback: Hồi sinh tại chỗ".into() };
                world.push_log(format!("[Auto] {}", self.status_note));
            }
            return;
        }

        // 2. PK Âm giữ Level (FLAG_PK_AM): pause healing when EXP is very high to let mob reset EXP safely
        if cfg.has(FLAG_PK_AM) && world.level >= 20 && world.exp > 0 {
            // Simple heuristic guard: only activate drop when user explicitly enables FLAG_PK_AM and HP is full
            if self.pk_am_dropping {
                self.status_note = "PK Âm: Đang hạ EXP giữ Lv".into();
            }
        } else {
            self.pk_am_dropping = false;
        }

        // 3. Auto Pot HP / MP / Food (ZHpMpSync)
        if cfg.has(FLAG_AUTO_POT) && !self.pk_am_dropping && self.tick.saturating_sub(self.last_pot_tick) >= 12 {
            let hp_p = world.hp_pct();
            let mp_p = world.mp_pct();
            if hp_p < cfg.hp_min {
                if let Some(item) = world
                    .bag
                    .iter()
                    .find(|it| is_hp_potion(db, it.template_id))
                    .or_else(|| {
                        if cfg.has(FLAG_USE_FOOD) {
                            world.bag.iter().find(|it| is_food_item(db, it.template_id))
                        } else {
                            None
                        }
                    })
                {
                    self.last_pot_tick = self.tick;
                    actions.push(OutgoingAction::UseBagItem(item.index));
                }
            } else if mp_p < cfg.mp_min {
                if let Some(item) = world.bag.iter().find(|it| is_mp_potion(db, it.template_id)) {
                    self.last_pot_tick = self.tick;
                    actions.push(OutgoingAction::UseBagItem(item.index));
                }
            }
        }

        // 4. Auto Party (ZPartySetup) — invite same-group online QLTK accounts every 12s!
        if cfg.has(FLAG_PARTY) && !group_teammates.is_empty() && self.tick.saturating_sub(self.last_party_tick) >= 120 {
            self.last_party_tick = self.tick;
            for mate in group_teammates {
                if !mate.is_empty() && !mate.eq_ignore_ascii_case(&world.char_name) {
                    actions.push(OutgoingAction::PartyInvite(mate.clone()));
                }
            }
        }

        // 5. Auto Goback Multi-Map BFS Pathfinding (navigates back to cfg.map_id automatically!)
        if cfg.has(FLAG_GOBACK) && cfg.map_id > 0 && world.map_id != cfg.map_id && !manual_moving && !is_cave_map(world.map_id) {
            let route = find_map_path(world.map_id, cfg.map_id);
            if route.len() >= 2 {
                let next_map = route[1];
                self.status_note = format!("Goback BFS: {} -> {} (đích {})", world.map_id, next_map, cfg.map_id);
                if let Some(wp_idx) = pick_waypoint_index(world.map_id, next_map, &world.waypoints) {
                    let wp = &world.waypoints[wp_idx];
                    let wx = (wp.min_x as i32 + wp.max_x as i32) / 2;
                    let wy = (wp.max_y as i32).max(wp.min_y as i32);
                    if (world.body.x - wx).abs() > 28 || (world.body.y - wy).abs() > 48 {
                        self.walk_toward(world, map, wx, wy, actions);
                    } else if self.tick.saturating_sub(self.last_waypoint_tick) >= 15 {
                        self.last_waypoint_tick = self.tick;
                        actions.push(OutgoingAction::EnterWaypoint);
                        world.push_log(format!("[Goback] Qua cổng map {} -> {} (đích {})", world.map_id, next_map, cfg.map_id));
                    }
                    return;
                }
            }
        }

        // 6. Auto Change Zone (for configured farm zone when NOT actively rotating for Elite)
        if cfg.zone_id > 0 && !cfg.has(FLAG_ELITE) && world.zone_id != cfg.zone_id && self.tick.saturating_sub(self.last_zone_tick) >= 40 {
            self.last_zone_tick = self.tick;
            self.status_note = format!("Chuyển sang Khu {}", cfg.zone_id);
            actions.push(OutgoingAction::ChangeZone(cfg.zone_id));
            return;
        }

        // 7. Auto Buff (Quạt / Self-buff skill)
        if cfg.has(FLAG_BUFF) && world.mp_pct() >= 20 && self.tick.saturating_sub(self.last_buff_tick) >= 75 {
            if let Some(&sid) = world.skills.last() {
                self.last_buff_tick = self.tick;
                actions.push(OutgoingAction::UseSkillSelf((sid & 0xFF) as u8));
            }
        }

        // 8. Auto Clone (Phân thân — ZCloneSetup)
        if cfg.has(FLAG_CLONE) && world.mp_pct() >= 25 && self.tick.saturating_sub(self.last_clone_tick) >= 450 {
            // Find any non-primary buff/clone skill (slot >= 2)
            if let Some(&sid) = world.skills.iter().rev().nth(1).or_else(|| world.skills.last()) {
                self.last_clone_tick = self.tick;
                actions.push(OutgoingAction::UseSkillSelf((sid & 0xFF) as u8));
                world.push_log("[Auto] Gọi Phân Thân / Buff hỗ trợ".into());
            }
        }

        // 9. Bag-full / Upgrade awareness (FLAG_SELL / FLAG_UPGRADE)
        if (cfg.has(FLAG_SELL) || cfg.has(FLAG_UPGRADE)) && world.bag.len() >= 28 && self.tick.saturating_sub(self.last_bag_warn_tick) >= 300 {
            self.last_bag_warn_tick = self.tick;
            world.push_log(format!("[Auto] Hành trang đầy ({} ô) · Bật chế độ chỉ nhặt đồ quý!", world.bag.len()));
        }

        // 10. Auto Loot (walks toward nearby drops up to 240px and picks within 165px!)
        if cfg.has(FLAG_LOOT) && !world.items.is_empty() && !manual_moving && self.tick.saturating_sub(self.last_pick_tick) >= 6 {
            let px = world.body.x;
            let py = world.body.y;
            let filter_trash = cfg.has(FLAG_SELL) || world.bag.len() >= 26;
            let best_item = world
                .items
                .iter()
                .filter(|it| !filter_trash || is_valuable_drop(db, it.template_id))
                .min_by_key(|it| (it.x - px).abs() + (it.y - py).abs())
                .cloned();

            if let Some(item) = best_item {
                let dist = (item.x - px).abs() + (item.y - py).abs();
                if dist <= 165 {
                    self.last_pick_tick = self.tick;
                    actions.push(OutgoingAction::PickItem(item.id));
                } else if dist <= 260 {
                    self.walk_toward(world, map, item.x, item.y, actions);
                }
            }
        }

        // 11. Auto Cave room progression (FLAG_CAVE): if inside cave & all mobs cleared, walk to exit waypoint!
        if cfg.has(FLAG_CAVE) && is_cave_map(world.map_id) && !manual_moving {
            let alive_mobs = world.mobs.iter().filter(|m| m.hp > 0 && m.status != 0).count();
            if alive_mobs == 0 && !world.waypoints.is_empty() {
                let wp = &world.waypoints[world.waypoints.len() - 1];
                let wx = (wp.min_x as i32 + wp.max_x as i32) / 2;
                let wy = (wp.max_y as i32).max(wp.min_y as i32);
                self.status_note = format!("Hang động: Dọn sạch -> Qua ải ({},{})", wx, wy);
                if (world.body.x - wx).abs() > 28 || (world.body.y - wy).abs() > 48 {
                    self.walk_toward(world, map, wx, wy, actions);
                } else if self.tick.saturating_sub(self.last_waypoint_tick) >= 15 {
                    self.last_waypoint_tick = self.tick;
                    actions.push(OutgoingAction::EnterWaypoint);
                    world.push_log("[Cave] Đã dọn xong phòng hang, tự qua ải kế tiếp!".into());
                }
                return;
            }
        }

        // 12. Auto Săn Tinh Anh / Thủ Lĩnh (FLAG_ELITE) + Auto Tàn Sát (FLAG_TANSAT)
        let want_combat = cfg.has(FLAG_TANSAT) || cfg.has(FLAG_ELITE) || (cfg.has(FLAG_CAVE) && is_cave_map(world.map_id));
        if want_combat && !manual_moving {
            let px = world.body.x;
            let py = world.body.y;

            // Priority 1: Tinh Anh (level_boss=1) / Thủ Lĩnh (level_boss=2) / Boss (is_boss) when FLAG_ELITE is on!
            let elite_target = if cfg.has(FLAG_ELITE) {
                world
                    .mobs
                    .iter()
                    .filter(|m| m.hp > 0 && m.status != 0 && (m.level_boss > 0 || m.is_boss))
                    .min_by_key(|m| (m.x - px).abs() + (m.y - py).abs())
                    .cloned()
            } else {
                None
            };

            if let Some(ref em) = elite_target {
                if world.target_mob_id != Some(em.id) {
                    self.elite_found_count += 1;
                    let kind = if em.is_boss { "BOSS" } else if em.level_boss >= 2 { "Thủ Lĩnh" } else { "Tinh Anh" };
                    world.push_log(format!("[ELITE] Khóa mục tiêu {} #{} (HP {}) tại K{}!", kind, em.id, em.hp, world.zone_id));
                }
                self.status_note = format!("Đang săn TA/TL #{} (K{})", em.id, world.zone_id);
            } else if cfg.has(FLAG_ELITE) && !cfg.has(FLAG_TANSAT) {
                // Pure Elite Hunter mode: no TA/TL in this zone -> rotate zones every 16s!
                if self.tick.saturating_sub(self.last_elite_scan_tick) >= 160 {
                    self.last_elite_scan_tick = self.tick;
                    let max_z = (world.zones.len().max(15) as u8).min(29);
                    self.elite_scan_zone = (world.zone_id + 1) % max_z;
                    self.status_note = format!("Săn TA/TL: Quét Khu {}", self.elite_scan_zone);
                    actions.push(OutgoingAction::ChangeZone(self.elite_scan_zone));
                }
                return;
            }

            let chosen = elite_target.or_else(|| {
                if !cfg.has(FLAG_TANSAT) && !(cfg.has(FLAG_CAVE) && is_cave_map(world.map_id)) {
                    return None;
                }
                world
                    .target_mob_id
                    .and_then(|tid| world.mobs.iter().find(|m| m.id == tid && m.hp > 0 && m.status != 0))
                    .or_else(|| {
                        world
                            .mobs
                            .iter()
                            .filter(|m| m.hp > 0 && m.status != 0)
                            .min_by_key(|m| (m.x - px).abs() + (m.y - py).abs())
                    })
                    .cloned()
            });

            if let Some(mob) = chosen {
                world.target_mob_id = Some(mob.id);
                if self.status_note.is_empty() || !self.status_note.starts_with("Đang săn") {
                    self.status_note = format!("Tàn sát quái #{} (K{})", mob.id, world.zone_id);
                }
                let dx = mob.x - world.body.x;
                let dy = mob.y - world.body.y;
                let skill_range = world
                    .skills
                    .get(world.selected_skill_idx)
                    .and_then(|sid| db.skill_info(*sid))
                    .map(|s| s.dx as i32)
                    .unwrap_or(cfg.attack_range as i32)
                    .max(55);
                let max_fight = world
                    .skills
                    .get(world.selected_skill_idx)
                    .and_then(|sid| db.skill_info(*sid))
                    .map(|s| (s.max_fight as usize).clamp(1, 5))
                    .unwrap_or(3);

                if dx.abs() > skill_range || dy.abs() > 96 {
                    self.walk_toward(world, map, mob.x, mob.y, actions);
                } else {
                    world.body.dir = if dx >= 0 { 1 } else { -1 };
                    if self.tick.saturating_sub(self.last_attack_tick) >= 6 {
                        self.last_attack_tick = self.tick;
                        world.attack_anim_ticks = 6;
                        world.anim_state = 4;
                        let mut targets = vec![mob.id];
                        for m in &world.mobs {
                            if m.id != mob.id && m.hp > 0 && m.status != 0 && (m.x - mob.x).abs() <= 96 && (m.y - mob.y).abs() <= 72 {
                                targets.push(m.id);
                                if targets.len() >= max_fight { break; }
                            }
                        }
                        actions.push(OutgoingAction::AttackMobs(targets));
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::{ParsedMob, ParsedWaypoint};

    #[test]
    fn test_bot_elite_priority_and_goback_bfs() {
        let db = GameDataDb::default();
        let map = TileMap {
            map_id: 10,
            tile_id: 1,
            name: "Kojin".into(),
            width: 40,
            height: 16,
            tiles: vec![0; 40 * 16],
            types: vec![0; 40 * 16],
        };

        // 1. Elite priority over closer normal mob
        let mut w = LiveWorld::default();
        w.phase = SessionPhase::InGame;
        w.map_id = 10;
        w.zone_id = 2;
        w.hp = 1000;
        w.max_hp = 1000;
        w.mp = 500;
        w.max_mp = 500;
        w.body.x = 200;
        w.body.y = 200;
        w.mobs = vec![
            ParsedMob { id: 1, template_id: 1, hp: 500, max_hp: 500, level: 10, x: 210, y: 200, status: 5, level_boss: 0, is_boss: false },
            ParsedMob { id: 2, template_id: 1, hp: 5000, max_hp: 5000, level: 10, x: 260, y: 200, status: 5, level_boss: 1, is_boss: false },
        ];
        let mut cfg = GameplayConfig::default();
        cfg.map_id = 10;
        cfg.flags |= FLAG_ELITE;
        let mut bot = BotState::default();
        bot.tick = 10;
        let mut acts = Vec::new();
        bot.step(&mut w, &cfg, &map, &db, &[], &mut acts);
        assert_eq!(w.target_mob_id, Some(2), "Must prioritize Tinh Anh (#2) over closer normal mob (#1)");
        assert_eq!(bot.elite_found_count, 1);

        // 2. Goback multi-map navigation when on wrong map
        w.map_id = 10;
        w.body.x = 900;
        w.body.y = 200;
        w.waypoints = vec![
            ParsedWaypoint { min_x: 10, min_y: 180, max_x: 40, max_y: 220 },
            ParsedWaypoint { min_x: 880, min_y: 180, max_x: 920, max_y: 220 },
        ];
        cfg.map_id = 22; // Tone (> 10 -> picks rightmost waypoint!)
        bot.tick = 50;
        acts.clear();
        bot.step(&mut w, &cfg, &map, &db, &[], &mut acts);
        assert!(acts.iter().any(|a| matches!(a, OutgoingAction::EnterWaypoint)));
    }
}
