//! Real NSO GameData parsers extracted directly from NSOVTIDOL's Class_at.java (a/b/c/d),
//! Class_io.java (nj_image), Class_lw.java (nj_part), and Class_mh.java (Part slot counts).
//! Parses and caches:
//! - vData (-28/-122): SmallImage atlas (Big0..Big4 rects) + Part[] (Head/Body/Leg/Weapon offsets)
//! - vMap  (-28/-121): All 161+ real Vietnamese Map names, NpcTemplates (name + head/body/leg), MobTemplates (name + type + hp)
//! - vSkill(-28/-120): SkillTemplates (name + iconId + mana + cooldown + dx/dy range)
//! - vItem (-28/-119): ItemTemplates (name + type + iconId + part)

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use crate::protocol::NsoReader;

#[derive(Debug, Clone, Copy)]
pub struct SmallImgRect {
    pub big_idx: u8, // 0..4 -> Big0.png .. Big4.png
    pub x: i16,
    pub y: i16,
    pub w: i16,
    pub h: i16,
}

#[derive(Debug, Clone, Copy)]
pub struct PartImage {
    pub img_id: i16,
    pub dx: i8,
    pub dy: i8,
}

#[derive(Debug, Clone)]
pub struct PartDef {
    pub kind: u8, // 0=head(8), 1=body(18), 2=leg(10), 3=weapon(2)
    pub frames: Vec<PartImage>,
}

#[derive(Debug, Clone)]
pub struct NpcTemplate {
    pub id: u16,
    pub name: String,
    pub head: i16,
    pub body: i16,
    pub leg: i16,
}

#[derive(Debug, Clone)]
pub struct MobTemplate {
    pub id: u16,
    pub mob_type: i8,
    pub name: String,
    pub hp: i32,
    pub range_move: i8,
    pub speed: i8,
}

#[derive(Debug, Clone)]
pub struct SkillInfo {
    pub skill_id: i16,
    pub template_id: i8,
    pub name: String,
    pub icon_id: i16,
    pub mana_use: i16,
    pub cooldown_ms: i32,
    pub dx: i16,
    pub dy: i16,
    pub max_fight: i8,
}

#[derive(Debug, Clone)]
pub struct ItemTemplate {
    pub id: i16,
    pub item_type: i8, // 16=HP pot, 17=MP pot, 18=Food, etc.
    pub gender: i8,
    pub name: String,
    pub level: i8,
    pub icon_id: i16,
    pub part: i16,
}

#[derive(Debug, Clone, Copy)]
pub struct MobSubRect {
    pub x: i16,
    pub y: i16,
    pub w: i16,
    pub h: i16,
    pub dx: i16,
    pub dy: i16,
}

#[derive(Debug, Clone, Default)]
pub struct MobSpriteDef {
    pub frames: Vec<Vec<MobSubRect>>,
}

#[derive(Debug, Default)]
pub struct GameDataDb {
    pub cache_dir: PathBuf,
    pub v_data: Option<u8>,
    pub v_map: Option<u8>,
    pub v_skill: Option<u8>,
    pub v_item: Option<u8>,
    pub small_imgs: Vec<SmallImgRect>,
    pub parts: Vec<PartDef>,
    pub map_names: Vec<String>,
    pub npc_templates: Vec<NpcTemplate>,
    pub mob_templates: Vec<MobTemplate>,
    pub mob_sprites: HashMap<i16, MobSpriteDef>,
    pub skills_by_id: HashMap<i16, SkillInfo>,
    pub item_templates: Vec<ItemTemplate>,
}

impl GameDataDb {
    pub fn load_from_cache(data_root: &Path) -> Self {
        let cache_dir = data_root.join("cache").join("data");
        let _ = fs::create_dir_all(&cache_dir);
        let mut db = Self {
            cache_dir: cache_dir.clone(),
            ..Default::default()
        };
        if let Ok(b) = fs::read(cache_dir.join("sub_-122.bin")) {
            db.parse_vdata_packet(&b);
        }
        if let Ok(b) = fs::read(cache_dir.join("sub_-121.bin")) {
            db.parse_vmap_packet(&b, true);
        }
        if let Ok(b) = fs::read(cache_dir.join("sub_-120.bin")) {
            db.parse_vskill_packet(&b);
        }
        if let Ok(b) = fs::read(cache_dir.join("sub_-119.bin")) {
            db.parse_vitem_packet(&b);
        }
        db
    }

    pub fn has_all_versions(&self, vd: u8, vm: u8, vs: u8, vi: u8) -> bool {
        self.v_data == Some(vd)
            && self.v_map == Some(vm)
            && self.v_skill == Some(vs)
            && self.v_item == Some(vi)
    }

    /// Parses CMD_NOT_MAP (-28) sub -122 (`Class_at.a(DataInputStream)`).
    /// Payload starts with sub-byte (-122), followed by vData byte, then 5 length-prefixed blobs:
    /// nj_arrow, nj_effect, nj_image, nj_part, nj_skill.
    pub fn parse_vdata_packet(&mut self, payload: &[u8]) {
        if payload.len() < 6 { return; }
        let start = if payload[0] as i8 == -122 { 1 } else { 0 };
        let mut r = NsoReader::new(&payload[start..]);
        if let Some(vd) = r.read_u8() {
            self.v_data = Some(vd);
        }

        // Class_hz.a(DataInputStream) reads 4-byte int length + byte[len]
        let _nj_arrow = read_blob(&mut r);
        let _nj_effect = read_blob(&mut r);
        let nj_image = read_blob(&mut r);
        let nj_part = read_blob(&mut r);
        let _nj_skill = read_blob(&mut r);

        if let Some(img_bytes) = nj_image {
            self.parse_nj_image(img_bytes);
        }
        if let Some(part_bytes) = nj_part {
            self.parse_nj_part(part_bytes);
        }
    }

    /// Exact Class_io.e() parser for `nj_image`.
    pub fn parse_nj_image(&mut self, bytes: &[u8]) {
        let mut r = NsoReader::new(bytes);
        let Some(count) = r.read_i16() else { return };
        if count <= 0 || count > 20000 { return; }
        let mut out = Vec::with_capacity(count as usize);
        for _ in 0..count {
            let Some(big_idx) = r.read_u8() else { break };
            let Some(x) = r.read_i16() else { break };
            let Some(y) = r.read_i16() else { break };
            let Some(w) = r.read_i16() else { break };
            let Some(h) = r.read_i16() else { break };
            out.push(SmallImgRect { big_idx, x, y, w, h });
        }
        if !out.is_empty() {
            self.small_imgs = out;
        }
    }

    /// Exact Class_lw.j() + Class_mh() parser for `nj_part`.
    pub fn parse_nj_part(&mut self, bytes: &[u8]) {
        let mut r = NsoReader::new(bytes);
        let Some(count) = r.read_i16() else { return };
        if count <= 0 || count > 10000 { return; }
        let mut out = Vec::with_capacity(count as usize);
        for _ in 0..count {
            let Some(kind) = r.read_u8() else { break };
            let n_frames: usize = match kind {
                0 => 8,  // Head
                1 => 18, // Body
                2 => 10, // Leg
                3 => 2,  // Weapon
                _ => 0,
            };
            let mut frames = Vec::with_capacity(n_frames);
            for _ in 0..n_frames {
                let Some(img_id) = r.read_i16() else { break };
                let Some(dx) = r.read_i8() else { break };
                let Some(dy) = r.read_i8() else { break };
                frames.push(PartImage { img_id, dx, dy });
            }
            out.push(PartDef { kind, frames });
        }
        if !out.is_empty() {
            self.parts = out;
        }
    }

    /// Exact Class_at.d(DataInputStream) parser for CMD_NOT_MAP (-28) sub -121 (`vMap`).
    pub fn parse_vmap_packet(&mut self, payload: &[u8], is_v251: bool) {
        if payload.len() < 4 { return; }
        let start = if payload[0] as i8 == -121 { 1 } else { 0 };
        let mut r = NsoReader::new(&payload[start..]);
        if let Some(vm) = r.read_u8() {
            self.v_map = Some(vm);
        }

        // 1. All Map Names
        if let Some(mcount) = r.read_u8() {
            let mut names = Vec::with_capacity(mcount as usize);
            for _ in 0..mcount {
                let Some(n) = r.read_utf() else { break };
                names.push(n);
            }
            if !names.is_empty() {
                self.map_names = names;
            }
        }

        // 2. All NPC Templates (exact name + head/body/leg parts!)
        if let Some(ncount_raw) = r.read_u8() {
            let ncount = ncount_raw as usize;
            let mut npcs = Vec::with_capacity(ncount);
            for idx in 0..ncount {
                let Some(name) = r.read_utf() else { break };
                let Some(head) = r.read_i16() else { break };
                let Some(body) = r.read_i16() else { break };
                let Some(leg) = r.read_i16() else { break };
                let menus = r.read_u8().unwrap_or(0) as usize;
                for _ in 0..menus {
                    let sub_cnt = r.read_u8().unwrap_or(0) as usize;
                    for _ in 0..sub_cnt {
                        let _ = r.read_utf();
                    }
                }
                npcs.push(NpcTemplate { id: idx as u16, name, head, body, leg });
            }
            if !npcs.is_empty() {
                self.npc_templates = npcs;
            }
        }

        // 3. All Mob Templates (exact Vietnamese name + type + hp + range + speed!)
        let mob_count_opt = if is_v251 {
            r.read_i16().map(|v| v.max(0) as usize)
        } else {
            r.read_u8().map(|v| v as usize)
        };
        if let Some(mob_count) = mob_count_opt {
            let mut mobs = Vec::with_capacity(mob_count.min(2000));
            for idx in 0..mob_count {
                let Some(mob_type) = r.read_i8() else { break };
                let Some(name) = r.read_utf() else { break };
                let Some(hp) = r.read_i32() else { break };
                let Some(range_move) = r.read_i8() else { break };
                let Some(speed) = r.read_i8() else { break };
                mobs.push(MobTemplate { id: idx as u16, mob_type, name, hp, range_move, speed });
            }
            if !mobs.is_empty() {
                self.mob_templates = mobs;
            }
        }
    }

    /// Exact Class_at.c(DataInputStream) parser for CMD_NOT_MAP (-28) sub -120 (`vSkill`).
    pub fn parse_vskill_packet(&mut self, payload: &[u8]) {
        if payload.len() < 4 { return; }
        let start = if payload[0] as i8 == -120 { 1 } else { 0 };
        let mut r = NsoReader::new(&payload[start..]);
        if let Some(vs) = r.read_u8() {
            self.v_skill = Some(vs);
        }

        let opt_cnt = r.read_u8().unwrap_or(0) as usize;
        for _ in 0..opt_cnt {
            let _ = r.read_utf();
        }

        let nclass_cnt = r.read_u8().unwrap_or(0) as usize;
        let mut map = HashMap::new();
        for _ in 0..nclass_cnt {
            let Some(_cname) = r.read_utf() else { break };
            let tmpl_cnt = r.read_u8().unwrap_or(0) as usize;
            for _ in 0..tmpl_cnt {
                let Some(tid) = r.read_i8() else { break };
                let Some(name) = r.read_utf() else { break };
                let _max_pt = r.read_i8();
                let _stype = r.read_i8();
                let icon_id = r.read_i16().unwrap_or(0);
                let _desc = r.read_utf();
                let lv_cnt = r.read_u8().unwrap_or(0) as usize;
                for _ in 0..lv_cnt {
                    let Some(skill_id) = r.read_i16() else { break };
                    let _pt = r.read_i8();
                    let _lv = r.read_i8();
                    let mana_use = r.read_i16().unwrap_or(0);
                    let cooldown_ms = r.read_i32().unwrap_or(500);
                    let dx = r.read_i16().unwrap_or(100);
                    let dy = r.read_i16().unwrap_or(80);
                    let max_fight = r.read_i8().unwrap_or(1);
                    let opt_n = r.read_u8().unwrap_or(0) as usize;
                    for _ in 0..opt_n {
                        let _ = r.read_i16();
                        let _ = r.read_i8();
                    }
                    map.insert(skill_id, SkillInfo {
                        skill_id,
                        template_id: tid,
                        name: name.clone(),
                        icon_id,
                        mana_use,
                        cooldown_ms,
                        dx,
                        dy,
                        max_fight,
                    });
                }
            }
        }
        if !map.is_empty() {
            self.skills_by_id = map;
        }
    }

    /// Exact Class_at.b(DataInputStream) parser for CMD_NOT_MAP (-28) sub -119 (`vItem`).
    pub fn parse_vitem_packet(&mut self, payload: &[u8]) {
        if payload.len() < 4 { return; }
        let start = if payload[0] as i8 == -119 { 1 } else { 0 };
        let mut r = NsoReader::new(&payload[start..]);
        if let Some(vi) = r.read_u8() {
            self.v_item = Some(vi);
        }

        let opt_cnt = r.read_u8().unwrap_or(0) as usize;
        for _ in 0..opt_cnt {
            let _ = r.read_utf();
            let _ = r.read_i8();
        }
        let Some(icount) = r.read_i16() else { return };
        if icount <= 0 || icount > 20000 { return; }
        let mut out = Vec::with_capacity(icount as usize);
        for idx in 0..icount {
            let Some(item_type) = r.read_i8() else { break };
            let Some(gender) = r.read_i8() else { break };
            let Some(name) = r.read_utf() else { break };
            let Some(_desc) = r.read_utf() else { break };
            let Some(level) = r.read_i8() else { break };
            let Some(icon_id) = r.read_i16() else { break };
            let Some(part) = r.read_i16() else { break };
            let _up = r.read_bool();
            out.push(ItemTemplate { id: idx, item_type, gender, name, level, icon_id, part });
        }
        if !out.is_empty() {
            self.item_templates = out;
        }
    }

    // ======================= LOOKUP HELPERS =======================

    pub fn resolve_small_img(&self, img_id: i16) -> Option<SmallImgRect> {
        if img_id < 0 { return None; }
        let r = self.small_imgs.get(img_id as usize).copied()?;
        // CRITICAL (exact Class_fn.java:107): Big0..Big4 are 255x255!
        // Any entry with big_idx > 4, zero size, or out-of-bounds is a dynamic server PNG (-28/-115)!
        if r.big_idx <= 4
            && r.x >= 0
            && r.y >= 0
            && r.w > 0
            && r.h > 0
            && (r.x + r.w) <= 255
            && (r.y + r.h) <= 255
        {
            Some(r)
        } else {
            None
        }
    }

    /// Resolve a Part (head/body/leg/weapon) + frame slot index -> (img_id, dx, dy, optional Big atlas rect).
    pub fn resolve_part_frame(&self, part_id: i16, slot: usize) -> Option<(i16, i8, i8, Option<SmallImgRect>)> {
        if part_id < 0 { return None; }
        let p = self.parts.get(part_id as usize)?;
        let f = p.frames.get(slot).or_else(|| p.frames.first())?;
        if f.img_id < 0 { return None; }
        Some((f.img_id, f.dx, f.dy, self.resolve_small_img(f.img_id)))
    }

    pub fn npc_name(&self, tid: u8) -> String {
        self.npc_templates
            .get(tid as usize)
            .map(|n| n.name.clone())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| format!("NPC #{}", tid))
    }

    pub fn npc_parts(&self, tid: u8) -> Option<(i16, i16, i16)> {
        self.npc_templates.get(tid as usize).map(|n| (n.head, n.body, n.leg))
    }

    pub fn mob_name(&self, tid: i16) -> String {
        if tid >= 0 {
            if let Some(m) = self.mob_templates.get(tid as usize) {
                if !m.name.is_empty() {
                    return m.name.clone();
                }
            }
        }
        format!("Quái #{}", tid)
    }

    pub fn item_name(&self, tid: i16) -> String {
        if tid >= 0 {
            if let Some(it) = self.item_templates.get(tid as usize) {
                if !it.name.is_empty() {
                    return it.name.clone();
                }
            }
        }
        format!("Vật phẩm #{}", tid)
    }

    pub fn item_info(&self, tid: i16) -> Option<&ItemTemplate> {
        if tid < 0 { return None; }
        self.item_templates.get(tid as usize)
    }

    pub fn skill_info(&self, skill_id: i16) -> Option<&SkillInfo> {
        self.skills_by_id.get(&skill_id)
    }

    pub fn map_name(&self, map_id: u16) -> Option<&str> {
        self.map_names.get(map_id as usize).map(|s| s.as_str()).filter(|s| !s.is_empty())
    }
}

fn read_blob<'a>(r: &mut NsoReader<'a>) -> Option<&'a [u8]> {
    let len = r.read_i32()?;
    if len <= 0 || len > 16 * 1024 * 1024 {
        return None;
    }
    r.read_bytes(len as usize)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::NsoWriter;

    #[test]
    fn test_parse_nj_image_part_and_vmap() {
        let mut iw = NsoWriter::new();
        iw.write_i16(2);
        iw.write_u8(0); iw.write_i16(27); iw.write_i16(36); iw.write_i16(24); iw.write_i16(22);
        iw.write_u8(4); iw.write_i16(66); iw.write_i16(120); iw.write_i16(16); iw.write_i16(16);

        let mut pw = NsoWriter::new();
        pw.write_i16(1);
        pw.write_u8(0); // Head (8 frames)
        for _ in 0..8 {
            pw.write_i16(0); pw.write_i8(-12); pw.write_i8(-20);
        }

        let mut db = GameDataDb::default();
        db.parse_nj_image(&iw.into_bytes());
        db.parse_nj_part(&pw.into_bytes());
        assert_eq!(db.small_imgs.len(), 2);
        assert_eq!(db.small_imgs[0].x, 27);
        let (img_id, dx, dy, rect) = db.resolve_part_frame(0, 0).unwrap();
        assert_eq!((img_id, dx, dy), (0, -12, -20));
        assert_eq!(rect.unwrap().w, 24);

        let mut mw = NsoWriter::new();
        mw.write_i8(-121);
        mw.write_i8(1); // vMap
        mw.write_u8(2);
        mw.write_utf("Làng Tone");
        mw.write_utf("Trường Hirosaki");
        mw.write_u8(1); // 1 npc
        mw.write_utf("Cô Toyotomi");
        mw.write_i16(10); mw.write_i16(11); mw.write_i16(12);
        mw.write_u8(0);
        mw.write_i16(1); // 1 mob (v251)
        mw.write_i8(1); mw.write_utf("Ốc Sên"); mw.write_i32(500); mw.write_i8(2); mw.write_i8(3);
        db.parse_vmap_packet(&mw.into_bytes(), true);
        assert_eq!(db.map_name(0), Some("Làng Tone"));
        assert_eq!(db.npc_name(0), "Cô Toyotomi");
        assert_eq!(db.mob_name(0), "Ốc Sên");
    }
}
