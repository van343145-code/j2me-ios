//! Exact NSO binary protocol encoders & decoders extracted from user's NSOVTIDOL source:
//! - Outgoing commands: source/src/Class_hj.java
//! - Incoming handlers: source/src/Class_at.java

use crate::net::NsoMessage;
use crate::shared::ProtocolVersion;

pub const CLIENT_MD5_TOKEN: &str = "5093e3a0275dc3dfa641f2eaa760a2d6";

// Top-level commands (Class_hj.java & Class_at.java)
pub const CMD_NOT_LOGIN: i8      = -29;
pub const CMD_NOT_MAP: i8        = -28;
pub const CMD_SUB_COMMAND: i8    = -30;
pub const CMD_ALERT_DIALOG: i8   = -26;
pub const CMD_SERVER_INFO: i8    = -25;
pub const CMD_SERVER_ADD_CHAT: i8 = -24;
pub const CMD_CHAT_MAP: i8       = -23;
pub const CMD_MAP_INFO: i8       = -18;
pub const CMD_ENTER_WAYPOINT: i8 = -17;
pub const CMD_PICK_ITEM: i8      = -14;
pub const CMD_REVIVE_TOWN: i8    = -10;
pub const CMD_REVIVE_HERE: i8    = -9;
pub const CMD_MOB_HIT: i8        = -1;
pub const CMD_PLAYER_DIE: i8     = 0;
pub const CMD_MOVE: i8           = 1;
pub const CMD_PLAYER_LEAVE: i8   = 2;
pub const CMD_PLAYER_ADD: i8     = 3;
pub const CMD_ATTACK_BOTH: i8    = 4;
pub const CMD_MOB_DIE: i8        = 5;
pub const CMD_ITEM_DROP: i8      = 6;
pub const CMD_ITEM_REMOVE: i8    = 7;
pub const CMD_USE_ITEM: i8       = 11;
pub const CMD_HP_UPDATE: i8      = 17;
pub const CMD_MP_UPDATE: i8      = 18;
pub const CMD_CHANGE_ZONE: i8    = 28; // Verified from Class_hj.e[13] = 28!
pub const CMD_NPC_MENU_CHOICE: i8 = 29;
pub const CMD_ZONE_LIST: i8      = 36;
pub const CMD_NPC_CHAT: i8       = 38;
pub const CMD_NPC_MENU_OPEN: i8  = 39;
pub const CMD_OPEN_NPC: i8       = 40;
pub const CMD_SELECT_SKILL: i8   = 41;
pub const CMD_ATTACK_MOB: i8     = 60;
pub const CMD_ATTACK_CHAR: i8    = 61;
pub const CMD_USE_SKILL_SELF: i8 = 74;
pub const CMD_PARTY_INVITE: i8   = 79;
pub const CMD_PARTY_ACCEPT: i8   = 80;
pub const CMD_PARTY_LEAVE: i8    = 83;

// Sub-commands under CMD_NOT_LOGIN (-29)
pub const SUB_CLIENT_INFO: i8 = -125;
pub const SUB_LOGIN: i8       = -127;

// Sub-commands under CMD_NOT_MAP (-28)
pub const SUB_SELECT_CHAR: i8   = -126;
pub const SUB_DATA_VERSIONS: i8 = -123;
pub const SUB_UPDATE_DATA: i8   = -122;
pub const SUB_UPDATE_MAP: i8    = -121;
pub const SUB_UPDATE_SKILL: i8  = -120;
pub const SUB_UPDATE_ITEM: i8   = -119;
pub const SUB_SMALL_IMAGE: i8   = -115;
pub const SUB_MAP_BIN: i8       = -109;

// Sub-commands under CMD_SUB_COMMAND (-30)
pub const SUB_ME_LOAD_ALL: i8   = -127;
pub const SUB_ME_LOAD_INFO: i8  = -126;

pub struct NsoWriter {
    buf: Vec<u8>,
}

impl NsoWriter {
    pub fn new() -> Self {
        Self { buf: Vec::with_capacity(64) }
    }
    pub fn write_i8(&mut self, v: i8) { self.buf.push(v as u8); }
    pub fn write_u8(&mut self, v: u8) { self.buf.push(v); }
    pub fn write_bool(&mut self, v: bool) { self.buf.push(if v { 1 } else { 0 }); }
    pub fn write_i16(&mut self, v: i16) { self.buf.extend_from_slice(&v.to_be_bytes()); }
    pub fn write_i32(&mut self, v: i32) { self.buf.extend_from_slice(&v.to_be_bytes()); }
    pub fn write_utf(&mut self, s: &str) {
        let b = s.as_bytes();
        self.write_i16(b.len() as i16);
        self.buf.extend_from_slice(b);
    }
    pub fn into_bytes(self) -> Vec<u8> { self.buf }
}

pub struct NsoReader<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> NsoReader<'a> {
    pub fn new(data: &'a [u8]) -> Self { Self { data, pos: 0 } }
    pub fn remaining(&self) -> usize { self.data.len().saturating_sub(self.pos) }
    pub fn read_u8(&mut self) -> Option<u8> {
        if self.remaining() < 1 { return None; }
        let v = self.data[self.pos];
        self.pos += 1;
        Some(v)
    }
    pub fn read_i8(&mut self) -> Option<i8> { self.read_u8().map(|v| v as i8) }
    pub fn read_bool(&mut self) -> Option<bool> { self.read_u8().map(|v| v != 0) }
    pub fn read_i16(&mut self) -> Option<i16> {
        if self.remaining() < 2 { return None; }
        let v = i16::from_be_bytes([self.data[self.pos], self.data[self.pos + 1]]);
        self.pos += 2;
        Some(v)
    }
    pub fn read_i32(&mut self) -> Option<i32> {
        if self.remaining() < 4 { return None; }
        let v = i32::from_be_bytes([
            self.data[self.pos], self.data[self.pos + 1],
            self.data[self.pos + 2], self.data[self.pos + 3],
        ]);
        self.pos += 4;
        Some(v)
    }
    pub fn read_i64(&mut self) -> Option<i64> {
        if self.remaining() < 8 { return None; }
        let v = i64::from_be_bytes([
            self.data[self.pos], self.data[self.pos + 1],
            self.data[self.pos + 2], self.data[self.pos + 3],
            self.data[self.pos + 4], self.data[self.pos + 5],
            self.data[self.pos + 6], self.data[self.pos + 7],
        ]);
        self.pos += 8;
        Some(v)
    }
    pub fn read_utf(&mut self) -> Option<String> {
        let len = self.read_i16()? as u16 as usize;
        if self.remaining() < len { return None; }
        let s = String::from_utf8_lossy(&self.data[self.pos..self.pos + len]).into_owned();
        self.pos += len;
        Some(s)
    }
    pub fn read_bytes(&mut self, len: usize) -> Option<&'a [u8]> {
        if self.remaining() < len { return None; }
        let s = &self.data[self.pos..self.pos + len];
        self.pos += len;
        Some(s)
    }
}

// ======================= OUTGOING PACKET BUILDERS (Class_hj.java) =======================

pub fn build_client_info(version: ProtocolVersion) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_CLIENT_INFO);
    w.write_u8(0); // typeClient
    w.write_u8(1); // zoomLevel = 1 (x1 assets)
    w.write_bool(false);
    w.write_i32(420);
    w.write_i32(252);
    w.write_bool(false);
    w.write_bool(true); // touch
    w.write_utf("NSOVTIDOL-iOS-ARM64");
    if version.numeric_code() >= 217 {
        w.write_utf(CLIENT_MD5_TOKEN);
    }
    w.write_u8(0);
    w.write_i32(0);
    w.write_u8(0);
    w.write_i32(0);
    w.write_utf("NSOVTIDOL");
    if version.numeric_code() >= 251 {
        w.write_bool(true);
    }
    NsoMessage { cmd: CMD_NOT_LOGIN, payload: w.into_bytes() }
}

pub fn build_login(
    user: &str,
    pass: &str,
    version: ProtocolVersion,
    random_token: &str,
    server_type: u8,
) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_LOGIN);
    w.write_utf(user);
    w.write_utf(pass);
    w.write_utf(version.version_string());
    w.write_utf("");
    w.write_utf("");
    w.write_utf(random_token);
    w.write_u8(server_type);
    NsoMessage { cmd: CMD_NOT_LOGIN, payload: w.into_bytes() }
}

pub fn build_request_data(sub_cmd: i8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(sub_cmd);
    NsoMessage { cmd: CMD_NOT_MAP, payload: w.into_bytes() }
}

pub fn build_select_char(char_name: &str) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_SELECT_CHAR);
    w.write_utf(char_name);
    NsoMessage { cmd: CMD_NOT_MAP, payload: w.into_bytes() }
}

pub fn build_request_small_image(img_id: i32) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_SMALL_IMAGE);
    w.write_i32(img_id);
    NsoMessage { cmd: CMD_NOT_MAP, payload: w.into_bytes() }
}

pub fn build_request_map_bin(map_id: u8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i8(SUB_MAP_BIN);
    w.write_u8(map_id);
    NsoMessage { cmd: CMD_NOT_MAP, payload: w.into_bytes() }
}

pub fn build_move(x: i16, y: i16) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i16(x);
    w.write_i16(y);
    NsoMessage { cmd: CMD_MOVE, payload: w.into_bytes() }
}

pub fn build_attack_mobs(mob_ids: &[u8]) -> NsoMessage {
    let mut w = NsoWriter::new();
    for &id in mob_ids {
        w.write_u8(id);
    }
    NsoMessage { cmd: CMD_ATTACK_MOB, payload: w.into_bytes() }
}

pub fn build_select_skill(skill_template_id: i16) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i16(skill_template_id);
    NsoMessage { cmd: CMD_SELECT_SKILL, payload: w.into_bytes() }
}

pub fn build_use_skill_self(skill_id: u8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_u8(skill_id);
    NsoMessage { cmd: CMD_USE_SKILL_SELF, payload: w.into_bytes() }
}

pub fn build_pick_item(item_map_id: i16) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i16(item_map_id);
    NsoMessage { cmd: CMD_PICK_ITEM, payload: w.into_bytes() }
}

pub fn build_use_item(bag_index: u8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_u8(bag_index);
    NsoMessage { cmd: CMD_USE_ITEM, payload: w.into_bytes() }
}

pub fn build_change_zone(zone_id: u8, item_idx: i8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_u8(zone_id);
    w.write_i8(item_idx);
    NsoMessage { cmd: CMD_CHANGE_ZONE, payload: w.into_bytes() }
}

pub fn build_request_zones() -> NsoMessage {
    NsoMessage { cmd: CMD_ZONE_LIST, payload: Vec::new() }
}

pub fn build_enter_waypoint() -> NsoMessage {
    NsoMessage { cmd: CMD_ENTER_WAYPOINT, payload: Vec::new() }
}

pub fn build_open_npc(npc_template_id: i16) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i16(npc_template_id);
    NsoMessage { cmd: CMD_OPEN_NPC, payload: w.into_bytes() }
}

pub fn build_npc_menu_choice(npc_id: u8, menu_idx: u8, sub_idx: u8) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_u8(0);
    w.write_u8(npc_id);
    w.write_u8(menu_idx);
    w.write_u8(sub_idx);
    NsoMessage { cmd: CMD_NPC_MENU_CHOICE, payload: w.into_bytes() }
}

pub fn build_revive_town() -> NsoMessage {
    NsoMessage { cmd: CMD_REVIVE_TOWN, payload: Vec::new() }
}

pub fn build_revive_here() -> NsoMessage {
    NsoMessage { cmd: CMD_REVIVE_HERE, payload: Vec::new() }
}

pub fn build_chat_map(text: &str) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_utf(text);
    NsoMessage { cmd: CMD_CHAT_MAP, payload: w.into_bytes() }
}

pub fn build_party_invite(char_name: &str) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_utf(char_name);
    NsoMessage { cmd: CMD_PARTY_INVITE, payload: w.into_bytes() }
}

pub fn build_party_accept(char_id: i32) -> NsoMessage {
    let mut w = NsoWriter::new();
    w.write_i32(char_id);
    NsoMessage { cmd: CMD_PARTY_ACCEPT, payload: w.into_bytes() }
}

// ======================= INCOMING PACKET PARSERS (Class_at.java) =======================

#[derive(Debug, Clone)]
pub struct ParsedCharSlot {
    pub gender: i8,
    pub name: String,
    pub sect: String,
    pub level: u8,
    pub head: i16,
    pub weapon: i16,
    pub body: i16,
    pub leg: i16,
}

/// Parses CMD_NOT_MAP (-28) sub -126 (Class_at.java lines 26075-26224).
pub fn parse_char_list(payload: &[u8]) -> Option<Vec<ParsedCharSlot>> {
    let mut r = NsoReader::new(payload);
    if r.read_i8()? != SUB_SELECT_CHAR {
        return None;
    }
    let count = r.read_i8()?.max(0) as usize;
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        let gender = r.read_i8()?;
        let name = r.read_utf()?;
        let sect = r.read_utf()?;
        let level = r.read_u8()?;
        let head = r.read_i16()?;
        let weapon = r.read_i16()?;
        let body = r.read_i16()?;
        let leg = r.read_i16()?;
        out.push(ParsedCharSlot { gender, name, sect, level, head, weapon, body, leg });
    }
    Some(out)
}

#[derive(Debug, Clone)]
pub struct ParsedBagItem {
    pub index: u8,
    pub template_id: i16,
    pub is_lock: bool,
    pub quantity: i32,
}

#[derive(Debug, Clone)]
pub struct ParsedMyCharAll {
    pub char_id: i32,
    pub name: String,
    pub gender: i8,
    pub head: i16,
    pub speed: i16,
    pub level: u16,
    pub clan: String,
    pub max_hp: i32,
    pub hp: i32,
    pub max_mp: i32,
    pub mp: i32,
    pub exp: i64,
    pub skills: Vec<i16>,
    pub yen: i64,
    pub xu: i64,
    pub luong: i32,
    pub bag: Vec<ParsedBagItem>,
}

/// Parses CMD_SUB_COMMAND (-30) sub -127 ME_LOAD_ALL (Class_at.java lines 18728-19125).
pub fn parse_me_load_all(payload: &[u8], is_v251: bool) -> Option<ParsedMyCharAll> {
    let mut r = NsoReader::new(payload);
    if r.read_i8()? != SUB_ME_LOAD_ALL {
        return None;
    }
    let char_id = r.read_i32()?;
    let name = r.read_utf()?;
    let _task_id = r.read_i8()?;
    let gender = r.read_i8()?;
    let head = r.read_i8()? as i16;
    let speed = r.read_i16()?;
    let level = r.read_u8()? as u16;
    let clan = r.read_utf()?;
    let _clan_type = r.read_i8()?;
    let _status = r.read_i8()?;
    let max_hp = r.read_i32()?.max(1);
    let hp = r.read_i32()?.max(0);
    let max_mp = r.read_i32()?.max(1);
    let mp = r.read_i32()?.max(0);
    let exp = r.read_i64()?;
    let _exp_down = r.read_i64()?;
    let _p1 = r.read_i16()?;
    let _p2 = r.read_i16()?;
    let _class_id = r.read_i8()?;
    let _p3 = r.read_i16()?;
    let _p4 = r.read_i16()?;
    let _p5 = r.read_i16()?;
    let _d1 = r.read_i32()?;
    let _d2 = r.read_i32()?;
    let _cu = r.read_i16()?;

    let skill_count = r.read_u8().unwrap_or(0) as usize;
    let mut skills = Vec::with_capacity(skill_count);
    for _ in 0..skill_count {
        if let Some(sid) = r.read_i16() {
            skills.push(sid);
        }
    }

    let (yen, xu) = if is_v251 {
        (r.read_i64().unwrap_or(0), r.read_i64().unwrap_or(0))
    } else {
        (r.read_i32().unwrap_or(0) as i64, r.read_i32().unwrap_or(0) as i64)
    };
    let luong = r.read_i32().unwrap_or(0);

    let bag_cap = r.read_u8().unwrap_or(0) as usize;
    let mut bag = Vec::new();
    for idx in 0..bag_cap {
        let Some(tid) = r.read_i16() else { break };
        if tid != -1 {
            let is_lock = r.read_bool().unwrap_or(false);
            let qty = r.read_i16().unwrap_or(1) as i32;
            bag.push(ParsedBagItem { index: idx as u8, template_id: tid, is_lock, quantity: qty.max(1) });
        }
    }

    Some(ParsedMyCharAll {
        char_id, name, gender, head, speed, level, clan,
        max_hp, hp, max_mp, mp, exp, skills, yen, xu, luong, bag,
    })
}

#[derive(Debug, Clone)]
pub struct ParsedWaypoint {
    pub min_x: i16,
    pub min_y: i16,
    pub max_x: i16,
    pub max_y: i16,
}

#[derive(Debug, Clone)]
pub struct ParsedMob {
    pub id: u8,
    pub template_id: i16,
    pub hp: i32,
    pub max_hp: i32,
    pub level: u8,
    pub x: i32,
    pub y: i32,
    pub status: i8,
    pub level_boss: i8,
    pub is_boss: bool,
}

#[derive(Debug, Clone)]
pub struct ParsedNpc {
    pub id: u8,
    pub status: i8,
    pub x: i32,
    pub y: i32,
    pub template_id: u8,
}

#[derive(Debug, Clone)]
pub struct ParsedItemMap {
    pub id: i16,
    pub template_id: i16,
    pub x: i32,
    pub y: i32,
}

#[derive(Debug, Clone)]
pub struct ParsedMapInfo {
    pub map_id: u16,
    pub tile_id: u8,
    pub bg_id: u8,
    pub type_map: i8,
    pub map_name: String,
    pub zone_id: u8,
    pub player_x: i32,
    pub player_y: i32,
    pub waypoints: Vec<ParsedWaypoint>,
    pub mobs: Vec<ParsedMob>,
    pub npcs: Vec<ParsedNpc>,
    pub items: Vec<ParsedItemMap>,
}

/// Parses FULL CMD_MAP_INFO (-18) matching Class_at.java lines 2295-2325 + Class_at.u lines 30091-30243!
pub fn parse_map_info(payload: &[u8], is_new_protocol: bool) -> Option<ParsedMapInfo> {
    let mut r = NsoReader::new(payload);
    // Exact 6 header fields before Class_at.u(Class_el) (lines 2295-2323):
    let map_id = r.read_u8()? as u16;
    let tile_id = r.read_u8().unwrap_or(1);
    let bg_id = r.read_u8().unwrap_or(0);
    let type_map = r.read_i8().unwrap_or(0);
    let map_name = r.read_utf()?;
    let zone_id = r.read_u8().unwrap_or(0);

    // Exact Class_at.u(Class_el) body (lines 30100-30243):
    let player_x = r.read_i16()? as i32;
    let player_y = r.read_i16()? as i32;

    let n_wp = r.read_i8()?.max(0) as usize;
    let mut waypoints = Vec::with_capacity(n_wp);
    for _ in 0..n_wp {
        waypoints.push(ParsedWaypoint {
            min_x: r.read_i16()?,
            min_y: r.read_i16()?,
            max_x: r.read_i16()?,
            max_y: r.read_i16()?,
        });
    }

    let n_mobs = r.read_i8()?.max(0) as usize;
    let mut mobs = Vec::with_capacity(n_mobs);
    for i in 0..n_mobs {
        let _b1 = r.read_bool()?;
        let _b2 = r.read_bool()?;
        let _b3 = r.read_bool()?;
        let _b4 = r.read_bool()?;
        let _b5 = r.read_bool()?;
        let template_id = if is_new_protocol { r.read_i16()? } else { r.read_u8()? as i16 };
        let _sys = r.read_i8()?;
        let hp = r.read_i32()?;
        let level = r.read_u8()?;
        let max_hp = r.read_i32()?.max(1);
        let x = r.read_i16()? as i32;
        let y = r.read_i16()? as i32;
        let status = r.read_i8()?;
        let level_boss = r.read_i8()?;
        let is_boss = r.read_bool()?;
        mobs.push(ParsedMob {
            id: i as u8,
            template_id,
            hp,
            max_hp,
            level,
            x,
            y,
            status,
            level_boss,
            is_boss,
        });
    }

    // BuNhin list
    let n_bn = r.read_i8().unwrap_or(0).max(0) as usize;
    for _ in 0..n_bn {
        let _ = r.read_utf();
        let _ = r.read_i16();
        let _ = r.read_i16();
    }

    // NPC list
    let n_npcs = r.read_i8().unwrap_or(0).max(0) as usize;
    let mut npcs = Vec::with_capacity(n_npcs);
    for i in 0..n_npcs {
        let Some(status) = r.read_i8() else { break };
        let Some(x) = r.read_i16() else { break };
        let Some(y) = r.read_i16() else { break };
        let Some(template_id) = r.read_u8() else { break };
        npcs.push(ParsedNpc { id: i as u8, status, x: x as i32, y: y as i32, template_id });
    }

    // ItemMap list
    let n_items = r.read_i8().unwrap_or(0).max(0) as usize;
    let mut items = Vec::with_capacity(n_items);
    for _ in 0..n_items {
        let Some(id) = r.read_i16() else { break };
        let Some(template_id) = r.read_i16() else { break };
        let Some(x) = r.read_i16() else { break };
        let Some(y) = r.read_i16() else { break };
        items.push(ParsedItemMap { id, template_id, x: x as i32, y: y as i32 });
    }

    Some(ParsedMapInfo {
        map_id, tile_id, bg_id, type_map, map_name, zone_id,
        player_x, player_y, waypoints, mobs, npcs, items,
    })
}

/// Parses CMD_NOT_MAP (-28) sub -115 SmallImage PNG response (Class_at.java line 27140).
pub fn parse_small_image(payload: &[u8]) -> Option<(i32, Vec<u8>)> {
    let mut r = NsoReader::new(payload);
    if r.read_i8()? != SUB_SMALL_IMAGE {
        return None;
    }
    let img_id = r.read_i32()?;
    let len = r.read_i32()?.max(0) as usize;
    let bytes = r.read_bytes(len)?;
    Some((img_id, bytes.to_vec()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_char_list_and_map_info_with_header() {
        // Test real -28/-126 char list
        let mut w = NsoWriter::new();
        w.write_i8(SUB_SELECT_CHAR);
        w.write_i8(1); // 1 char
        w.write_i8(1); // gender
        w.write_utf("NinjaIdol");
        w.write_utf("Kiếm");
        w.write_u8(85);
        w.write_i16(27);
        w.write_i16(10);
        w.write_i16(20);
        w.write_i16(30);
        let chars = parse_char_list(&w.into_bytes()).unwrap();
        assert_eq!(chars.len(), 1);
        assert_eq!(chars[0].name, "NinjaIdol");
        assert_eq!(chars[0].level, 85);

        // Test real -18 MAP_INFO including the 6 header fields before Class_at.u
        let mut m = NsoWriter::new();
        m.write_u8(10); // map_id Kojin
        m.write_u8(1);  // tile_id
        m.write_u8(0);  // bg_id
        m.write_i8(0);  // type_map
        m.write_utf("Làng Kojin");
        m.write_u8(4);  // zone_id
        m.write_i16(360); // player_x
        m.write_i16(288); // player_y
        m.write_i8(0); // 0 waypoints
        m.write_i8(1); // 1 mob
        for _ in 0..5 { m.write_bool(false); }
        m.write_i16(12); // template_id (v251)
        m.write_i8(1); // sys
        m.write_i32(4500); // hp
        m.write_u8(35); // lv
        m.write_i32(5000); // max_hp
        m.write_i16(520); // x
        m.write_i16(288); // y
        m.write_i8(5); // status
        m.write_i8(0); // lvl_boss
        m.write_bool(false);
        m.write_i8(0); // 0 bunhin
        m.write_i8(1); // 1 npc
        m.write_i8(1); m.write_i16(240); m.write_i16(288); m.write_u8(5);
        m.write_i8(0); // 0 items

        let info = parse_map_info(&m.into_bytes(), true).unwrap();
        assert_eq!(info.map_id, 10);
        assert_eq!(info.map_name, "Làng Kojin");
        assert_eq!(info.zone_id, 4);
        assert_eq!(info.player_x, 360);
        assert_eq!(info.mobs.len(), 1);
        assert_eq!(info.mobs[0].hp, 4500);
        assert_eq!(info.npcs.len(), 1);
    }
}
