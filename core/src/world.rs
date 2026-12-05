//! Real live world state + smooth 20Hz interactive terrain physics & controller
//! for each NSO account session (100% driven by real server packets + real Class_cs maps).

use std::collections::{HashMap, VecDeque};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::gamedata::GameDataDb;
use crate::protocol::{ParsedBagItem, ParsedCharSlot, ParsedItemMap, ParsedMob, ParsedNpc, ParsedWaypoint};
use crate::terrain::{PhysicsBody, TileMap};

pub fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionPhase {
    Offline,
    Connecting,
    Auth,
    CharSelect,
    InGame,
    Error,
}

impl SessionPhase {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Offline => "OFFLINE",
            Self::Connecting => "CONNECTING",
            Self::Auth => "AUTH",
            Self::CharSelect => "CHAR_SELECT",
            Self::InGame => "IN_GAME",
            Self::Error => "ERROR",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PendingInteract {
    None,
    AttackMob(u8),
    TalkNpc(i16),
    PickItem(i16),
    EnterWaypoint,
}

#[derive(Debug, Clone)]
pub struct OtherPlayer {
    pub char_id: i32,
    pub name: String,
    pub level: u16,
    pub hp: i32,
    pub max_hp: i32,
    pub x: i32,
    pub y: i32,
    pub dir: i8,
    pub head: i16,
    pub body: i16,
    pub leg: i16,
    pub weapon: i16,
}

#[derive(Debug, Clone)]
pub struct VisualFx {
    pub kind: u8,     // fallback style 0..4 (slash/ice/fire/wind/impact)
    pub eff_id: i16,  // real `nj_effect` EffectCharPaint ID (> 0 when live!)
    pub x: i32,
    pub y: i32,
    pub dir: i8,
    pub age: u8,
    pub life: u8,
}

#[derive(Debug, Clone)]
pub struct ActiveProjectile {
    pub arrow_id: i16,      // real `nj_arrow` ArrowPaint ID (> 0 when live!)
    pub fallback_kind: u8,  // 0..4 visual style when offline/unloaded
    pub eff_impact_id: i16, // real `nj_effect` impact burst ID on arrival!
    pub x: f32,
    pub y: f32,
    pub tx: i32,
    pub ty: i32,
    pub speed: f32,
    pub dir: i8,
    pub target_mob_id: Option<u8>,
    pub age: u8,
    pub life: u8,
}

#[derive(Debug, Clone)]
pub struct ActiveSkillCast {
    pub skill_id: i16,
    pub fallback_kind: u8,
    pub step: u8,
    pub sub_tick: u8,
    pub airborne: bool,
    pub dir: i8,
    pub target_x: i32,
    pub target_y: i32,
    pub target_mob_id: Option<u8>,
    pub cur_char_frame: u8, // Exact `Class_ev.ed[0..29]` index!
}

#[derive(Debug, Clone)]
pub struct FloatText {
    pub x: i32,
    pub y: i32,
    pub text: String,
    pub is_heal: bool,
    pub life: u8,
}

#[derive(Debug, Clone)]
pub struct NpcDialogState {
    pub npc_id: u8,
    pub title: String,
    pub text: String,
    pub options: Vec<String>,
}

#[derive(Debug, Clone)]
pub struct ZoneEntry {
    pub zone_id: u8,
    pub players: u8,
    pub max_players: u8,
}

#[derive(Debug, Clone)]
pub struct LiveWorld {
    pub phase: SessionPhase,
    pub status_text: String,
    pub is_map_preview: bool,
    pub packets_rx: u64,
    pub packets_tx: u64,
    pub ping_ms: i32,

    // Character selection screen (real server list)
    pub char_slots: Vec<ParsedCharSlot>,

    // Real MyChar state
    pub char_id: i32,
    pub char_name: String,
    pub gender: i8,
    pub head: i16,
    pub body_part: i16,
    pub leg_part: i16,
    pub weapon_part: i16,
    pub speed: i16,
    pub level: u16,
    pub clan: String,
    pub hp: i32,
    pub max_hp: i32,
    pub mp: i32,
    pub max_mp: i32,
    pub exp: i64,
    pub yen: i64,
    pub xu: i64,
    pub luong: i32,
    pub skills: Vec<i16>,
    pub selected_skill_idx: usize,
    pub bag: Vec<ParsedBagItem>,
    pub kills: u32,
    pub body: PhysicsBody,

    // Smooth Game Control & Animation State (30Hz real Class_kd terrain controller!)
    pub hold_dir: i8,
    pub hold_jump: bool,
    pub hold_down: bool,
    pub walk_target: Option<(i32, i32)>,
    pub pending_interact: PendingInteract,
    pub anim_state: u8, // 0=Stand, 1=Run, 2=Jump, 3=Fall, 4=Attack, 5=Dead, 6=DoubleJump
    pub attack_anim_ticks: u8,
    pub last_sent_x: i32,
    pub last_sent_y: i32,
    pub move_sync_div: u8,

    // Real Map state
    pub map_id: u16,
    pub map_name: String,
    pub tile_id: u8,
    pub bg_id: u8,
    pub zone_id: u8,
    pub waypoints: Vec<ParsedWaypoint>,
    pub mobs: Vec<ParsedMob>,
    pub npcs: Vec<ParsedNpc>,
    pub items: Vec<ParsedItemMap>,
    pub other_players: Vec<OtherPlayer>,
    pub target_mob_id: Option<u8>,
    pub zones: Vec<ZoneEntry>,

    // Transient UI/Viewer elements & Combat Animation Engine
    pub active_cast: Option<ActiveSkillCast>,
    pub projectiles: Vec<ActiveProjectile>,
    pub mob_hit_ticks: HashMap<u8, u8>,
    pub skill_ready_at_ms: HashMap<i16, u64>,
    pub effects: Vec<VisualFx>,
    pub float_texts: Vec<FloatText>,
    pub chat_lines: VecDeque<String>,
    pub npc_dialog: Option<NpcDialogState>,
    pub session_logs: VecDeque<String>,
}

impl Default for LiveWorld {
    fn default() -> Self {
        Self {
            phase: SessionPhase::Offline,
            status_text: "Chưa kết nối".into(),
            is_map_preview: false,
            packets_rx: 0,
            packets_tx: 0,
            ping_ms: -1,
            char_slots: Vec::new(),
            char_id: 0,
            char_name: String::new(),
            gender: 1,
            head: 0,
            body_part: -1,
            leg_part: -1,
            weapon_part: -1,
            speed: 5,
            level: 1,
            clan: String::new(),
            hp: 100,
            max_hp: 100,
            mp: 100,
            max_mp: 100,
            exp: 0,
            yen: 0,
            xu: 0,
            luong: 0,
            skills: Vec::new(),
            selected_skill_idx: 0,
            bag: Vec::new(),
            kills: 0,
            body: PhysicsBody::new(120, 216),
            hold_dir: 0,
            hold_jump: false,
            hold_down: false,
            walk_target: None,
            pending_interact: PendingInteract::None,
            anim_state: 0,
            attack_anim_ticks: 0,
            last_sent_x: -1,
            last_sent_y: -1,
            move_sync_div: 0,
            map_id: 10,
            map_name: "—".into(),
            tile_id: 1,
            bg_id: 0,
            zone_id: 0,
            waypoints: Vec::new(),
            mobs: Vec::new(),
            npcs: Vec::new(),
            items: Vec::new(),
            other_players: Vec::new(),
            target_mob_id: None,
            zones: Vec::new(),
            active_cast: None,
            projectiles: Vec::new(),
            mob_hit_ticks: HashMap::new(),
            skill_ready_at_ms: HashMap::new(),
            effects: Vec::new(),
            float_texts: Vec::new(),
            chat_lines: VecDeque::with_capacity(30),
            npc_dialog: None,
            session_logs: VecDeque::with_capacity(60),
        }
    }
}

impl LiveWorld {
    pub fn hp_pct(&self) -> u8 {
        if self.max_hp <= 0 { return 0; }
        ((self.hp.max(0) as i64 * 100) / self.max_hp as i64).clamp(0, 100) as u8
    }

    pub fn mp_pct(&self) -> u8 {
        if self.max_mp <= 0 { return 0; }
        ((self.mp.max(0) as i64 * 100) / self.max_mp as i64).clamp(0, 100) as u8
    }

    pub fn push_chat(&mut self, line: String) {
        if self.chat_lines.len() >= 24 {
            self.chat_lines.pop_front();
        }
        self.chat_lines.push_back(line);
    }

    pub fn push_log(&mut self, line: String) {
        if self.session_logs.len() >= 50 {
            self.session_logs.pop_front();
        }
        self.session_logs.push_back(line);
    }

    pub fn decay_visuals(&mut self) {
        if self.attack_anim_ticks > 0 {
            self.attack_anim_ticks -= 1;
        }
        self.mob_hit_ticks.retain(|_, v| {
            if *v > 0 { *v -= 1; }
            *v > 0
        });
        self.effects.retain_mut(|e| {
            e.age = e.age.saturating_add(1);
            if e.life > 0 { e.life -= 1; }
            e.life > 0
        });
        self.float_texts.retain_mut(|f| {
            f.y -= 2;
            if f.life > 0 { f.life -= 1; }
            f.life > 0
        });
    }

    /// Starts a real NSO skill cast animation (`nj_skill` stand/fly poses + cast aura + projectile + impact!).
    pub fn trigger_skill_cast(
        &mut self,
        db: &GameDataDb,
        skill_id: i16,
        fallback_kind: u8,
        target_mob_id: Option<u8>,
        target_pos: (i32, i32),
    ) {
        let airborne = !self.body.on_ground;
        let dir = if (target_pos.0 - self.body.x).abs() > 4 {
            if target_pos.0 >= self.body.x { 1 } else { -1 }
        } else {
            self.body.dir
        };
        self.body.dir = dir;
        self.attack_anim_ticks = 10;

        // Track real cooldown from `vSkill` (`cooldown_ms`)!
        let cd_ms = db
            .skill_info(skill_id)
            .map(|s| s.cooldown_ms.max(250) as u64)
            .unwrap_or(550);
        self.skill_ready_at_ms.insert(skill_id, now_epoch_ms().saturating_add(cd_ms));

        let init_frame = if airborne { 22 } else { 13 };
        self.active_cast = Some(ActiveSkillCast {
            skill_id,
            fallback_kind,
            step: 0,
            sub_tick: 0,
            airborne,
            dir,
            target_x: target_pos.0,
            target_y: target_pos.1,
            target_mob_id,
            cur_char_frame: init_frame,
        });
        // Execute step 0 immediately so response is instantaneous!
        self.step_combat_visuals(db);
    }

    /// Advances active `SkillPaint` cast frames & flying `ActiveProjectile`s at 30Hz!
    pub fn step_combat_visuals(&mut self, db: &GameDataDb) {
        // 1. Advance active skill cast
        if let Some(mut cast) = self.active_cast.take() {
            let mut keep = true;
            if cast.sub_tick == 0 {
                let sp_opt = db.skill_paint_for_skill(cast.skill_id);
                let px = self.body.x;
                let py = self.body.y;
                let d = cast.dir as i32;

                if let Some(sp) = sp_opt {
                    let steps = if cast.airborne && !sp.fly.is_empty() { &sp.fly } else { &sp.stand };
                    if let Some(sip) = steps.get(cast.step as usize) {
                        cast.cur_char_frame = (sip.status.max(0) as u8).min(29);
                        // Spawn real caster aura / slash `EffectCharPaint`s (`effS0`, `effS1`, `effS2`)!
                        for &(eid, edx, edy) in &[
                            (sip.eff_s0_id, sip.e0_dx, sip.e0_dy),
                            (sip.eff_s1_id, sip.e1_dx, sip.e1_dy),
                            (sip.eff_s2_id, sip.e2_dx, sip.e2_dy),
                        ] {
                            if eid > 0 {
                                let len = db.effect_paint(eid).map(|e| e.frames.len() as u8).unwrap_or(4).max(3);
                                self.effects.push(VisualFx {
                                    kind: cast.fallback_kind,
                                    eff_id: eid,
                                    x: px + d * (edx as i32),
                                    y: py + (edy as i32),
                                    dir: cast.dir,
                                    age: 0,
                                    life: len.saturating_mul(2).max(6),
                                });
                            }
                        }
                        // Spawn real `ArrowPaint` projectile!
                        if sip.arrow_id > 0 {
                            self.projectiles.push(ActiveProjectile {
                                arrow_id: sip.arrow_id,
                                fallback_kind: cast.fallback_kind,
                                eff_impact_id: sp.eff_id,
                                x: (px + d * (sip.adx as i32)) as f32,
                                y: (py + (sip.ady as i32) - 18) as f32,
                                tx: cast.target_x,
                                ty: cast.target_y - 18,
                                speed: 24.0,
                                dir: cast.dir,
                                target_mob_id: cast.target_mob_id,
                                age: 0,
                                life: 24,
                            });
                        } else if cast.step as usize + 1 >= steps.len() && sp.eff_id > 0 {
                            // Melee skill impact directly on target!
                            let len = db.effect_paint(sp.eff_id).map(|e| e.frames.len() as u8).unwrap_or(5).max(4);
                            self.effects.push(VisualFx {
                                kind: cast.fallback_kind,
                                eff_id: sp.eff_id,
                                x: cast.target_x,
                                y: cast.target_y - 18,
                                dir: cast.dir,
                                age: 0,
                                life: len.saturating_mul(2).max(8),
                            });
                            if let Some(mid) = cast.target_mob_id {
                                self.mob_hit_ticks.insert(mid, 6);
                            }
                        }
                        cast.step += 1;
                    } else {
                        keep = false;
                    }
                } else {
                    // Authentic 4-step offline / fallback ninja slash + projectile combo!
                    let base = if cast.airborne { 22u8 } else { 13u8 };
                    let seq = [base, base + 2, base + 4, base + 6];
                    if (cast.step as usize) < seq.len() {
                        cast.cur_char_frame = seq[cast.step as usize];
                        if cast.step == 0 {
                            // Caster slash arc!
                            self.effects.push(VisualFx {
                                kind: cast.fallback_kind,
                                eff_id: 0,
                                x: px + d * 24,
                                y: py - 20,
                                dir: cast.dir,
                                age: 0,
                                life: 10,
                            });
                        } else if cast.step == 1 {
                            // Launch flying kunai / elemental projectile toward target!
                            self.projectiles.push(ActiveProjectile {
                                arrow_id: 0,
                                fallback_kind: cast.fallback_kind,
                                eff_impact_id: 0,
                                x: (px + d * 18) as f32,
                                y: (py - 22) as f32,
                                tx: cast.target_x,
                                ty: cast.target_y - 18,
                                speed: 24.0,
                                dir: cast.dir,
                                target_mob_id: cast.target_mob_id,
                                age: 0,
                                life: 22,
                            });
                        }
                        cast.step += 1;
                    } else {
                        keep = false;
                    }
                }
            }
            if keep {
                cast.sub_tick = (cast.sub_tick + 1) % 2; // 15Hz skill frame pace (exact NSO feel!)
                self.attack_anim_ticks = self.attack_anim_ticks.max(2);
                self.active_cast = Some(cast);
            }
        }

        // 2. Advance flying projectiles & trigger impact burst + mob hit-flash on arrival!
        let mut arrived_fx: Vec<(u8, i16, i32, i32, i8, Option<u8>)> = Vec::new();
        for p in &mut self.projectiles {
            if let Some(mid) = p.target_mob_id {
                if let Some(m) = self.mobs.iter().find(|x| x.id == mid && x.hp > 0) {
                    p.tx = m.x;
                    p.ty = m.y - 18;
                }
            }
            let dx = (p.tx as f32) - p.x;
            let dy = (p.ty as f32) - p.y;
            let dist = (dx * dx + dy * dy).sqrt();
            p.age = p.age.saturating_add(1);
            if dist <= p.speed || p.life <= 1 {
                p.x = p.tx as f32;
                p.y = p.ty as f32;
                p.life = 0;
                arrived_fx.push((p.fallback_kind, p.eff_impact_id, p.tx, p.ty, p.dir, p.target_mob_id));
            } else {
                p.x += (dx / dist) * p.speed;
                p.y += (dy / dist) * p.speed;
                p.life = p.life.saturating_sub(1);
            }
        }
        self.projectiles.retain(|p| p.life > 0);

        for (fkind, impact_id, ix, iy, dir, mid_opt) in arrived_fx {
            let life = db.effect_paint(impact_id).map(|e| (e.frames.len() as u8).saturating_mul(2).max(8)).unwrap_or(10);
            self.effects.push(VisualFx {
                kind: fkind,
                eff_id: impact_id,
                x: ix,
                y: iy,
                dir,
                age: 0,
                life,
            });
            if let Some(mid) = mid_opt {
                self.mob_hit_ticks.insert(mid, 6);
                // In offline preview mode, apply practice damage & respawn cleanly so user can test full combat loop!
                if self.is_map_preview {
                    if let Some(m) = self.mobs.iter_mut().find(|x| x.id == mid) {
                        let dmg = 1480 + ((self.move_sync_div as i32 * 73) % 920);
                        m.hp = (m.hp - dmg).max(0);
                        self.float_texts.push(FloatText { x: ix, y: iy - 22, text: format!("-{}", dmg), is_heal: false, life: 16 });
                        if m.hp == 0 {
                            m.hp = m.max_hp;
                            self.kills += 1;
                            self.float_texts.push(FloatText { x: ix, y: iy - 38, text: "+350 EXP".into(), is_heal: true, life: 18 });
                        }
                    }
                }
            }
        }
    }

    /// Real 30Hz Class_kd Ninja physics + path-following controller (Class_cs terrain collision).
    /// Handles continuous Analog stick movement, Double-Jump (Khinh công), Drop-down bridge, Tap-to-Walk/Jump, and arrival interaction.
    pub fn step_local_physics(&mut self, map: &TileMap) -> Vec<OutgoingAction> {
        let mut actions = Vec::new();
        if self.phase != SessionPhase::InGame && !self.is_map_preview {
            return actions;
        }
        if self.hp <= 0 && !self.is_map_preview {
            self.anim_state = 5; // Dead
            return actions;
        }

        let mut move_dir: i8 = 0;
        let mut want_jump = false;
        let mut want_down = false;

        if self.hold_dir != 0 || self.hold_jump || self.hold_down {
            // Direct manual Analog / D-Pad control cancels tap-to-walk target
            self.walk_target = None;
            self.pending_interact = PendingInteract::None;
            move_dir = self.hold_dir;
            want_jump = self.hold_jump;
            want_down = self.hold_down;
            self.hold_jump = false;
            self.hold_down = false;
        } else if let Some((tx, ty)) = self.walk_target {
            let dx = tx - self.body.x;
            let dy = ty - self.body.y;
            let stop_dist = match self.pending_interact {
                PendingInteract::AttackMob(_) => 64,
                PendingInteract::TalkNpc(_) => 44,
                PendingInteract::PickItem(_) => 34,
                PendingInteract::EnterWaypoint => 18,
                PendingInteract::None => 10,
            };
            if dx.abs() <= stop_dist && dy.abs() <= 56 {
                // Arrived! Trigger pending interaction cleanly
                self.walk_target = None;
                let act = self.pending_interact;
                self.pending_interact = PendingInteract::None;
                if !self.is_map_preview {
                    match act {
                        PendingInteract::AttackMob(mid) => {
                            self.attack_anim_ticks = 6;
                            actions.push(OutgoingAction::AttackMobs(vec![mid]));
                        }
                        PendingInteract::TalkNpc(tid) => actions.push(OutgoingAction::OpenNpc(tid)),
                        PendingInteract::PickItem(iid) => actions.push(OutgoingAction::PickItem(iid)),
                        PendingInteract::EnterWaypoint => actions.push(OutgoingAction::EnterWaypoint),
                        PendingInteract::None => {}
                    }
                }
            } else {
                move_dir = if dx > 4 { 1 } else if dx < -4 { -1 } else { 0 };
                if dy < -26 && (self.body.on_ground || (self.body.vy >= 0 && self.body.jump_count == 1)) {
                    want_jump = true;
                } else if dy > 32 && self.body.on_ground && dx.abs() < 64 {
                    want_down = true;
                }
            }
        }

        // Step exact Class_kd.java 30Hz Ninja physics (speed, gravity +1, double-jump, drop-down, wall snap!)
        let was_on_ground = self.body.on_ground;
        let cspeed = (self.speed as i32).max(5);
        let (hit_wall, did_double_jump) = self.body.step_nso(map, move_dir, want_jump, want_down, cspeed);
        if hit_wall && self.walk_target.is_some() && self.body.on_ground {
            let _ = self.body.step_nso(map, move_dir, true, false, cspeed);
        }
        if did_double_jump {
            // Spawn Ninja Khinh Công dust/cloud burst under feet!
            self.effects.push(VisualFx { kind: 3, eff_id: 0, x: self.body.x, y: self.body.y - 6, dir: self.body.dir, age: 0, life: 8 });
        }

        // Update real animation state for CharPainter
        if self.attack_anim_ticks > 0 {
            self.anim_state = 4; // Attack
        } else if !self.body.on_ground {
            if self.body.jump_count >= 2 && self.body.vy < 4 {
                self.anim_state = 6; // Double-jump somersault!
            } else {
                self.anim_state = if self.body.vy < 0 { 2 } else { 3 }; // Jump / Fall
            }
        } else if self.body.vx != 0 {
            self.anim_state = 1; // Run
        } else {
            self.anim_state = 0; // Stand
        }

        // Advance animation/sync counter on every physics tick (online & preview)
        self.move_sync_div = self.move_sync_div.wrapping_add(1);

        // Sync real CMD_MOVE (1) matching Class_kd.bm(): every >=24px delta OR on landing/stopping!
        if !self.is_map_preview && self.phase == SessionPhase::InGame {
            let dx_sent = (self.body.x - self.last_sent_x).abs();
            let dy_sent = (self.body.y - self.last_sent_y).abs();
            let just_landed = !was_on_ground && self.body.on_ground;
            let stopped_moved = move_dir == 0 && self.body.vx == 0 && (dx_sent >= 4 || dy_sent >= 4);
            if dx_sent >= 24 || dy_sent >= 24 || just_landed || stopped_moved {
                self.last_sent_x = self.body.x;
                self.last_sent_y = self.body.y;
                actions.push(OutgoingAction::MoveTo(self.body.x as i16, self.body.y as i16));
            }
        }

        actions
    }

    pub fn reset_to_offline(&mut self, reason: String, phase: SessionPhase) {
        self.phase = phase;
        self.status_text = reason;
        self.is_map_preview = false;
        self.hold_dir = 0;
        self.hold_jump = false;
        self.hold_down = false;
        self.walk_target = None;
        self.pending_interact = PendingInteract::None;
        self.mobs.clear();
        self.npcs.clear();
        self.items.clear();
        self.other_players.clear();
        self.waypoints.clear();
        self.active_cast = None;
        self.projectiles.clear();
        self.mob_hit_ticks.clear();
        self.skill_ready_at_ms.clear();
        self.effects.clear();
        self.float_texts.clear();
        self.npc_dialog = None;
    }
}

/// Real outgoing action queued by UI Viewer or BotRunner for the session network thread.
#[derive(Debug, Clone)]
pub enum OutgoingAction {
    SelectChar(String),
    MoveTo(i16, i16),
    AttackMobs(Vec<u8>),
    SelectSkill(i16),
    UseSkillSelf(u8),
    PickItem(i16),
    UseBagItem(u8),
    ChangeZone(u8),
    RequestZones,
    EnterWaypoint,
    OpenNpc(i16),
    NpcMenuChoice(u8, u8, u8),
    Revive(bool), // true = town, false = here
    ChatMap(String),
    PartyInvite(String),
    PartyAccept(i32),
    Disconnect,
}
