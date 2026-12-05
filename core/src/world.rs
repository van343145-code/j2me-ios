//! Real live world state + smooth 20Hz interactive terrain physics & controller
//! for each NSO account session (100% driven by real server packets + real Class_cs maps).

use std::collections::VecDeque;

use crate::protocol::{ParsedBagItem, ParsedCharSlot, ParsedItemMap, ParsedMob, ParsedNpc, ParsedWaypoint};
use crate::terrain::{PhysicsBody, TileMap};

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
    pub kind: u8,
    pub x: i32,
    pub y: i32,
    pub life: u8,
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

    // Smooth Game Control & Animation State (20Hz real terrain controller!)
    pub hold_dir: i8,
    pub hold_jump: bool,
    pub walk_target: Option<(i32, i32)>,
    pub pending_interact: PendingInteract,
    pub anim_state: u8, // 0=Stand, 1=Run, 2=Jump, 3=Fall, 4=Attack, 5=Dead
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

    // Transient UI/Viewer elements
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
        self.effects.retain_mut(|e| {
            if e.life > 0 { e.life -= 1; }
            e.life > 0
        });
        self.float_texts.retain_mut(|f| {
            f.y -= 2;
            if f.life > 0 { f.life -= 1; }
            f.life > 0
        });
    }

    /// Real 20Hz interactive Ninja physics + path-following controller (Class_cs terrain collision).
    /// Handles continuous Analog stick movement, Tap-to-Walk/Jump, Ledge step-up, and arrival interaction.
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

        if self.hold_dir != 0 || self.hold_jump {
            // Direct manual Analog / D-Pad control cancels tap-to-walk target
            self.walk_target = None;
            self.pending_interact = PendingInteract::None;
            move_dir = self.hold_dir;
            want_jump = self.hold_jump;
            self.hold_jump = false;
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
                if dy < -26 && self.body.on_ground {
                    want_jump = true;
                }
            }
        }

        // Step real Class_cs terrain physics (gravity, solid ground, walls, bridge, step-up!)
        let hit_wall = self.body.step(map, move_dir, want_jump);
        if hit_wall && self.walk_target.is_some() && self.body.on_ground {
            // Auto-hop low steps/obstacles when walking to a tapped spot
            self.body.step(map, move_dir, true);
        }

        // Update real animation state for CharPainter
        if self.attack_anim_ticks > 0 {
            self.anim_state = 4; // Attack
        } else if !self.body.on_ground {
            self.anim_state = if self.body.vy < 0 { 2 } else { 3 }; // Jump / Fall
        } else if move_dir != 0 {
            self.anim_state = 1; // Run
        } else {
            self.anim_state = 0; // Stand
        }

        // Advance animation/sync counter on every physics tick (online & preview)
        self.move_sync_div = self.move_sync_div.wrapping_add(1);

        // Sync real CMD_MOVE (1) smoothly to server every ~3 ticks when coordinates changed
        if !self.is_map_preview && self.phase == SessionPhase::InGame {
            let moved = (self.body.x - self.last_sent_x).abs() >= 6 || (self.body.y - self.last_sent_y).abs() >= 6;
            if moved && (self.move_sync_div % 3 == 0 || move_dir == 0) {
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
        self.walk_target = None;
        self.pending_interact = PendingInteract::None;
        self.mobs.clear();
        self.npcs.clear();
        self.items.clear();
        self.other_players.clear();
        self.waypoints.clear();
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
