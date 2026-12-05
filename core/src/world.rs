//! Real live world state for each NSO account session (100% driven by real server packets).

use std::collections::VecDeque;

use crate::protocol::{ParsedBagItem, ParsedCharSlot, ParsedItemMap, ParsedMob, ParsedNpc, ParsedWaypoint};
use crate::terrain::PhysicsBody;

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
            packets_rx: 0,
            packets_tx: 0,
            ping_ms: -1,
            char_slots: Vec::new(),
            char_id: 0,
            char_name: String::new(),
            gender: 1,
            head: 0,
            speed: 4,
            level: 1,
            clan: String::new(),
            hp: 0,
            max_hp: 100,
            mp: 0,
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

    pub fn reset_to_offline(&mut self, reason: String, phase: SessionPhase) {
        self.phase = phase;
        self.status_text = reason;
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
