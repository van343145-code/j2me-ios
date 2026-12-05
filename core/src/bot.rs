//! Real headless NSOVTIDOL BotRunner operating strictly on live server WorldState + GameDataDb.
//! Zero fake combat or simulated currency — emits real NSO OutgoingActions.

use crate::gamedata::GameDataDb;
use crate::shared::{
    GameplayConfig, FLAG_AUTO_POT, FLAG_BUFF, FLAG_GOBACK, FLAG_LOOT, FLAG_REVIVE_HERE,
    FLAG_TANSAT, FLAG_USE_FOOD,
};
use crate::terrain::TileMap;
use crate::world::{LiveWorld, OutgoingAction, SessionPhase};

#[derive(Debug, Default)]
pub struct BotState {
    pub tick: u64,
    pub last_pot_tick: u64,
    pub last_attack_tick: u64,
    pub last_move_tick: u64,
    pub last_pick_tick: u64,
    pub last_buff_tick: u64,
    pub last_zone_tick: u64,
    pub last_revive_tick: u64,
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

impl BotState {
    /// Step headless automation at 10Hz on REAL live InGame state.
    pub fn step(
        &mut self,
        world: &mut LiveWorld,
        cfg: &GameplayConfig,
        map: &TileMap,
        db: &GameDataDb,
        actions: &mut Vec<OutgoingAction>,
    ) {
        self.tick += 1;
        if world.phase != SessionPhase::InGame || world.is_map_preview {
            return;
        }
        // Yield movement to manual user control when Analog or tap-to-walk is active
        let manual_moving = world.hold_dir != 0 || world.walk_target.is_some();

        // 1. Dead -> Auto Revive / Goback
        if world.hp <= 0 {
            if cfg.has(FLAG_GOBACK) && self.tick.saturating_sub(self.last_revive_tick) >= 25 {
                self.last_revive_tick = self.tick;
                let to_town = !cfg.has(FLAG_REVIVE_HERE);
                actions.push(OutgoingAction::Revive(to_town));
                world.push_log(if to_town {
                    "[Auto] Hồi sinh về làng...".into()
                } else {
                    "[Auto] Hồi sinh tại chỗ...".into()
                });
            }
            return;
        }

        // 2. Auto Pot HP / MP / Food (using real server ItemTemplate types!)
        if cfg.has(FLAG_AUTO_POT) && self.tick.saturating_sub(self.last_pot_tick) >= 12 {
            let hp_p = world.hp_pct();
            let mp_p = world.mp_pct();
            if hp_p < cfg.hp_min {
                if let Some(item) = world.bag.iter().find(|it| is_hp_potion(db, it.template_id))
                    .or_else(|| if cfg.has(FLAG_USE_FOOD) { world.bag.iter().find(|it| is_food_item(db, it.template_id)) } else { None })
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

        // 3. Auto Change Zone
        if cfg.zone_id > 0 && world.zone_id != cfg.zone_id && self.tick.saturating_sub(self.last_zone_tick) >= 40 {
            self.last_zone_tick = self.tick;
            actions.push(OutgoingAction::ChangeZone(cfg.zone_id));
            return;
        }

        // 4. Auto Buff (Quạt / Self skill)
        if cfg.has(FLAG_BUFF) && self.tick.saturating_sub(self.last_buff_tick) >= 80 {
            if let Some(&sid) = world.skills.last() {
                self.last_buff_tick = self.tick;
                actions.push(OutgoingAction::UseSkillSelf((sid & 0xFF) as u8));
            }
        }

        // 5. Auto Loot (ItemFilter)
        if cfg.has(FLAG_LOOT) && !world.items.is_empty() && self.tick.saturating_sub(self.last_pick_tick) >= 6 {
            let px = world.body.x;
            let py = world.body.y;
            if let Some(item) = world.items.iter().min_by_key(|it| (it.x - px).abs() + (it.y - py).abs()) {
                let dist = (item.x - px).abs() + (item.y - py).abs();
                if dist <= 165 {
                    self.last_pick_tick = self.tick;
                    actions.push(OutgoingAction::PickItem(item.id));
                }
            }
        }

        // 6. Auto Tàn sát (ZTrainSetup) using real skill dx/dy range + Class_cs terrain physics
        if cfg.has(FLAG_TANSAT) && !world.mobs.is_empty() && !manual_moving {
            let px = world.body.x;
            let py = world.body.y;
            let chosen = world
                .target_mob_id
                .and_then(|tid| world.mobs.iter().find(|m| m.id == tid && m.hp > 0 && m.status != 0))
                .or_else(|| {
                    world
                        .mobs
                        .iter()
                        .filter(|m| m.hp > 0 && m.status != 0)
                        .min_by_key(|m| (m.x - px).abs() + (m.y - py).abs())
                })
                .cloned();

            if let Some(mob) = chosen {
                world.target_mob_id = Some(mob.id);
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
