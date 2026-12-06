//! 100% Pure-Rust Official TeaMobi Ninja School iOS Render & Touch Engine (`420x262` logical @ 4x Retina HD).
//! Emits a compact binary display-list (`NSOR` stream) blitted directly to `CGContext` on iOS at 30 FPS
//! (and 0 calls / 0.0 FPS GPU when UI is hidden!). Handles ALL camera math, parallax scenery (`bg/bg*`),
//! 24x24 TileMap (`t/1a..4b`), 30-frame `CharInfo` ninja rendering, Mobs/Bosses, NPCs, Items, Projectiles,
//! Skill FX, Floating Damage, Official iOS HUD (`hd/topbar`, `hd/mapborder`, `hd/analog1..2`, `hd/skill`,
//! `hd/focus`, `hd/select`, `hd/hpp`, `hd/mpp`, `hd/menu`, `hd/chat`), 6x5 Bag Modal, NPC Dialog,
//! Character Select (`SelectCharScr`), Auth/ReLogin Screen (`hd/tt`), AND all touch hit-testing in Rust!

use crate::gamedata::{GameDataDb, SmallImgRect};
use crate::host::{HostRuntime, CHAR_INFO_FRAMES, PREVIEW_ACCOUNT_ID};
use crate::shared::FLAG_TANSAT;
use crate::world::{LiveWorld, OutgoingAction, SessionPhase};

pub const OP_FILL_RECT: u8 = 1;
pub const OP_STROKE_RECT: u8 = 2;
pub const OP_DRAW_IMG: u8 = 3;
pub const OP_DRAW_TILE: u8 = 4;
pub const OP_DRAW_SMALL: u8 = 5;
pub const OP_DRAW_MOB: u8 = 6;
pub const OP_DRAW_TEXT: u8 = 7;
pub const OP_DRAW_CIRCLE: u8 = 8;
pub const OP_SET_CLIP: u8 = 9;

pub const LOGICAL_W: i32 = 420;
pub const LOGICAL_H: i32 = 262;

#[derive(Debug, Default, Clone)]
pub struct IosRendererState {
    pub cam_x: f32,
    pub cam_y: f32,
    pub cam_initialized: bool,
    pub frame_tick: u32,
    pub pad_active: bool,
    pub pad_dx: f32,
    pub pad_dy: f32,
    pub show_bag: bool,
    pub selected_bag_slot: Option<usize>,
}

/// Compact little-endian binary display-list builder (zero JSON overhead!).
pub struct DisplayList {
    buf: Vec<u8>,
    count: u32,
}

impl DisplayList {
    pub fn new(w: u16, h: u16) -> Self {
        let mut buf = Vec::with_capacity(8192);
        buf.extend_from_slice(b"NSOR");
        buf.extend_from_slice(&w.to_le_bytes());
        buf.extend_from_slice(&h.to_le_bytes());
        buf.extend_from_slice(&0u32.to_le_bytes()); // patched in finish()
        Self { buf, count: 0 }
    }

    #[inline]
    fn push_i16(&mut self, v: i32) {
        let c = v.clamp(i16::MIN as i32, i16::MAX as i32) as i16;
        self.buf.extend_from_slice(&c.to_le_bytes());
    }

    pub fn fill_rect(&mut self, x: i32, y: i32, w: i32, h: i32, r: u8, g: u8, b: u8, a: u8) {
        if w <= 0 || h <= 0 { return; }
        self.count += 1;
        self.buf.push(OP_FILL_RECT);
        self.push_i16(x);
        self.push_i16(y);
        self.push_i16(w);
        self.push_i16(h);
        self.buf.extend_from_slice(&[r, g, b, a]);
    }

    pub fn stroke_rect(&mut self, x: i32, y: i32, w: i32, h: i32, r: u8, g: u8, b: u8, a: u8, lw: u8) {
        if w <= 0 || h <= 0 { return; }
        self.count += 1;
        self.buf.push(OP_STROKE_RECT);
        self.push_i16(x);
        self.push_i16(y);
        self.push_i16(w);
        self.push_i16(h);
        self.buf.extend_from_slice(&[r, g, b, a, lw]);
    }

    pub fn draw_img(&mut self, path: &str, dx: i32, dy: i32, dw: i32, dh: i32, flip_x: bool) {
        if dw <= 0 || dh <= 0 { return; }
        let pb = path.as_bytes();
        let len = pb.len().min(255);
        self.count += 1;
        self.buf.push(OP_DRAW_IMG);
        self.push_i16(dx);
        self.push_i16(dy);
        self.push_i16(dw);
        self.push_i16(dh);
        self.buf.push(if flip_x { 1 } else { 0 });
        self.buf.push(len as u8);
        self.buf.extend_from_slice(&pb[..len]);
    }

    pub fn draw_tile(&mut self, tile_set: u8, tile_idx_1based: u8, dx: i32, dy: i32, sz: i32) {
        if tile_idx_1based == 0 { return; }
        self.count += 1;
        self.buf.push(OP_DRAW_TILE);
        self.buf.push(tile_set);
        self.buf.push(tile_idx_1based);
        self.push_i16(dx);
        self.push_i16(dy);
        self.push_i16(sz);
    }

    pub fn draw_small(&mut self, img_id: i16, rect: Option<SmallImgRect>, dx: i32, dy: i32, flip_x: bool) {
        if img_id < 0 { return; }
        self.count += 1;
        self.buf.push(OP_DRAW_SMALL);
        self.buf.extend_from_slice(&img_id.to_le_bytes());
        if let Some(r) = rect {
            self.buf.push(r.big_idx as u8);
            self.push_i16(r.x as i32);
            self.push_i16(r.y as i32);
            self.push_i16(r.w as i32);
            self.push_i16(r.h as i32);
        } else {
            self.buf.push((-1i8) as u8);
            self.push_i16(0);
            self.push_i16(0);
            self.push_i16(0);
            self.push_i16(0);
        }
        self.push_i16(dx);
        self.push_i16(dy);
        self.buf.push(if flip_x { 1 } else { 0 });
    }

    pub fn draw_mob(&mut self, tid: i16, dx: i32, dy: i32, flip_x: bool, hit_flash: bool, frame_idx: u8) {
        self.count += 1;
        self.buf.push(OP_DRAW_MOB);
        self.buf.extend_from_slice(&tid.to_le_bytes());
        self.push_i16(dx);
        self.push_i16(dy);
        self.buf.push(if flip_x { 1 } else { 0 });
        self.buf.push(if hit_flash { 1 } else { 0 });
        self.buf.push(frame_idx);
    }

    pub fn draw_text(&mut self, x: i32, y: i32, size: u8, align: u8, r: u8, g: u8, b: u8, shadow: bool, text: &str) {
        if text.is_empty() { return; }
        let tb = text.as_bytes();
        let len = tb.len().min(512);
        self.count += 1;
        self.buf.push(OP_DRAW_TEXT);
        self.push_i16(x);
        self.push_i16(y);
        self.buf.extend_from_slice(&[size, align, r, g, b, if shadow { 1 } else { 0 }]);
        self.buf.extend_from_slice(&(len as u16).to_le_bytes());
        self.buf.extend_from_slice(&tb[..len]);
    }

    pub fn draw_circle(&mut self, cx: i32, cy: i32, radius: i32, fill: [u8; 4], stroke: [u8; 4]) {
        if radius <= 0 { return; }
        self.count += 1;
        self.buf.push(OP_DRAW_CIRCLE);
        self.push_i16(cx);
        self.push_i16(cy);
        self.push_i16(radius);
        self.buf.extend_from_slice(&fill);
        self.buf.extend_from_slice(&stroke);
    }

    pub fn set_clip(&mut self, x: i32, y: i32, w: i32, h: i32) {
        self.count += 1;
        self.buf.push(OP_SET_CLIP);
        self.push_i16(x);
        self.push_i16(y);
        self.push_i16(w);
        self.push_i16(h);
    }

    pub fn draw_wood_frame(&mut self, x: i32, y: i32, w: i32, h: i32, selected: bool) {
        // Authentic TeaMobi mahogany box + silver corner accents (`hd/bd0`)
        if selected {
            self.fill_rect(x, y, w, h, 98, 44, 14, 238);
            self.stroke_rect(x, y, w, h, 255, 224, 102, 255, 2);
        } else {
            self.fill_rect(x, y, w, h, 72, 30, 6, 232);
            self.stroke_rect(x, y, w, h, 205, 162, 92, 255, 1);
        }
        self.draw_img("hd/bd0", x - 2, y - 2, 16, 16, false);
        self.draw_img("hd/bd0", x + w - 14, y - 2, 16, 16, true);
    }

    pub fn finish(mut self) -> Vec<u8> {
        self.buf[8..12].copy_from_slice(&self.count.to_le_bytes());
        self.buf
    }
}

fn sky_rgb(bg_id: u8) -> (u8, u8, u8) {
    match bg_id {
        3 => (48, 134, 198),   // Tone ocean sky
        5 => (28, 22, 34),     // Cave darkness
        6 => (142, 186, 218),  // Snow mountains
        7 => (56, 112, 152),   // Waterfall mist
        9 => (196, 98, 62),    // Orochi / Sunset
        _ => (94, 174, 235),   // Kojin bright sky
    }
}

fn char_frame_index(w: &LiveWorld, tick: u32) -> usize {
    if let Some(ref cast) = w.active_cast {
        return (cast.cur_char_frame as usize).min(29);
    }
    match w.anim_state {
        1 => 2 + ((tick as usize / 3) % 5),   // Run 2..6
        2 => 7,                               // Jump
        3 => 12,                              // Fall
        4 => 13 + ((tick as usize / 2) % 8),  // Ground Attack 13..20
        5 => 21,                              // Dead
        6 => 8 + ((tick as usize / 2) % 4),   // Somersault 8..11
        _ => (tick as usize / 18) % 2,        // Stand 0..1
    }
}

fn draw_ninja_parts(
    dl: &mut DisplayList,
    db: &GameDataDb,
    head: i16,
    body: i16,
    leg: i16,
    weapon: i16,
    sx: i32,
    sy: i32,
    dir: i8,
    cf_idx: usize,
) {
    let idx = cf_idx.min(CHAR_INFO_FRAMES.len() - 1);
    let cf = &CHAR_INFO_FRAMES[idx];
    let flip = dir < 0;
    let is_somersault = (8..=11).contains(&idx);
    let mut drew_any = false;

    let mut emit_part = |part_id: i16, slot: usize, ox: i16, oy: i16| {
        if let Some((img_id, dx, dy, rect)) = db.resolve_part_frame(part_id, slot) {
            let pw = rect.map(|r| r.w as i32).unwrap_or(18);
            let px = if flip {
                sx - (ox as i32 + dx as i32) - pw
            } else {
                sx + ox as i32 + dx as i32
            };
            let py = sy - oy as i32 + dy as i32;
            dl.draw_small(img_id, rect, px, py, flip);
            drew_any = true;
        }
    };

    if !is_somersault && cf[3].0 > 0 {
        emit_part(weapon, cf[3].0, cf[3].1, cf[3].2);
    }
    if !is_somersault {
        emit_part(leg, cf[1].0, cf[1].1, cf[1].2);
        emit_part(body, cf[2].0, cf[2].1, cf[2].2);
    }
    emit_part(head, cf[0].0, cf[0].1, cf[0].2);

    // Crisp classic Ninja fallback silhouette if `vData` has not downloaded yet (e.g. Offline 161-map preview!)
    if !drew_any {
        dl.fill_rect(sx - 7, sy - 20, 14, 13, 36, 48, 86, 255);     // Tunic
        dl.fill_rect(sx - 6, sy - 7, 5, 7, 24, 30, 48, 255);       // Left leg
        dl.fill_rect(sx + 1, sy - 7, 5, 7, 24, 30, 48, 255);       // Right leg
        dl.fill_rect(sx - 8, sy - 33, 16, 13, 245, 206, 168, 255); // Face
        dl.fill_rect(sx - 9, sy - 35, 18, 6, 30, 34, 46, 255);     // Hair
        dl.fill_rect(sx - 9, sy - 30, 18, 3, 210, 40, 36, 255);    // Ninja headband
        // Weapon blade
        let bx = if flip { sx - 16 } else { sx + 6 };
        dl.fill_rect(bx, sy - 24, 10, 3, 215, 232, 255, 255);
    }
}

fn active_target_account(h: &HostRuntime) -> u32 {
    if let Some(vid) = h.viewed_account_id {
        if vid == PREVIEW_ACCOUNT_ID || h.worlds.contains_key(&vid) {
            return vid;
        }
    }
    if let Some(a) = h.accounts.iter().find(|a| {
        h.worlds
            .get(&a.id)
            .map(|w| matches!(w.phase, SessionPhase::InGame | SessionPhase::CharSelect | SessionPhase::Auth | SessionPhase::Connecting))
            .unwrap_or(false)
    }) {
        return a.id;
    }
    PREVIEW_ACCOUNT_ID
}

fn draw_scenery_bg(dl: &mut DisplayList, bg_id: u8, cam_x: i32, w: i32, h: i32) {
    let (sr, sg, sb) = sky_rgb(bg_id);
    dl.fill_rect(0, 0, w, h, sr, sg, sb, 255);
    let safe_bg = if bg_id <= 16 { bg_id } else { 0 };
    // Official TeaMobi parallax layers (`bg/bg0*` sky clouds, `bg/bg1*` far mountains, `bg/bg2*` mid hills)
    let layers: [(u8, i32, i32, i32); 3] = [
        (0, 8, 0, h / 2),
        (1, 5, h / 3, h / 2),
        (2, 3, h / 2, h / 2),
    ];
    for (layer, div, y, lh) in layers {
        let path = format!("bg/bg{}{}", layer, safe_bg);
        let tile_w = 180;
        let offset = -((cam_x / div).rem_euclid(tile_w));
        let mut x = offset;
        while x < w {
            dl.draw_img(&path, x, y, tile_w, lh, false);
            x += tile_w;
        }
    }
}

fn paint_in_game(
    dl: &mut DisplayList,
    h: &mut HostRuntime,
    aid: u32,
    cw: i32,
    ch: i32,
) {
    let (map_id, tile_id, bg_id, px, py) = {
        let Some(w) = (if aid == PREVIEW_ACCOUNT_ID { Some(&h.preview_world) } else { h.worlds.get(&aid) }) else {
            return;
        };
        (w.map_id, w.tile_id, w.bg_id, w.body.x, w.body.y)
    };
    let map = h.maps.get_or_default(map_id);
    let map_px_w = map.px_width().max(cw);
    let map_px_h = map.px_height().max(ch);

    // Smooth camera tracking (`GameScr.cmx / cmy`)
    let target_cx = (px - cw / 2).clamp(0, (map_px_w - cw).max(0)) as f32;
    let target_cy = (py - (ch * 3) / 5).clamp(0, (map_px_h - ch).max(0)) as f32;
    if !h.ios_ui.cam_initialized {
        h.ios_ui.cam_x = target_cx;
        h.ios_ui.cam_y = target_cy;
        h.ios_ui.cam_initialized = true;
    } else {
        h.ios_ui.cam_x += (target_cx - h.ios_ui.cam_x) * 0.22;
        h.ios_ui.cam_y += (target_cy - h.ios_ui.cam_y) * 0.22;
    }
    let cam_x = h.ios_ui.cam_x.round() as i32;
    let cam_y = h.ios_ui.cam_y.round() as i32;
    let tick = h.ios_ui.frame_tick;

    // 1. Parallax Sky & Official 4x HD Scenery
    draw_scenery_bg(dl, bg_id, cam_x, cw, ch);

    // 2. Visible 24x24 TileMap (`t/1a..4b`)
    let col0 = (cam_x / 24).max(0) as usize;
    let col1 = (((cam_x + cw) / 24) + 1).min(map.width as i32) as usize;
    let row0 = (cam_y / 24).max(0) as usize;
    let row1 = (((cam_y + ch) / 24) + 1).min(map.height as i32) as usize;
    let ts = tile_id.clamp(1, 4);
    for row in row0..row1 {
        let dy = (row as i32) * 24 - cam_y;
        let base = row * map.width;
        for col in col0..col1 {
            let tidx = map.tiles[base + col];
            if tidx > 0 {
                dl.draw_tile(ts, tidx, (col as i32) * 24 - cam_x, dy, 24);
            }
        }
    }

    let world = if aid == PREVIEW_ACCOUNT_ID { &h.preview_world } else { match h.worlds.get(&aid) { Some(w) => w, None => return } };
    let db = &h.gamedata;

    // 3. Waypoints
    for wp in &world.waypoints {
        let cx = ((wp.min_x as i32 + wp.max_x as i32) / 2) - cam_x;
        let cy = wp.max_y as i32 - cam_y - 16;
        if cx >= -30 && cx <= cw + 30 {
            let pulse = ((tick / 4) % 4) as i32;
            dl.draw_circle(cx, cy, 12 + pulse, [60, 190, 255, 75], [140, 235, 255, 210]);
            dl.draw_text(cx, cy - 22, 8, 1, 180, 240, 255, true, "Chuyển Map");
        }
    }

    // 4. NPCs (real 3-part SmallImage + golden name)
    for npc in &world.npcs {
        let sx = npc.x - cam_x;
        let sy = npc.y - cam_y;
        if sx < -40 || sx > cw + 40 { continue; }
        if let Some((nh, nb, nl)) = db.npc_parts(npc.template_id) {
            draw_ninja_parts(dl, db, nh, nb, nl, -1, sx, sy, 1, 0);
        } else {
            draw_ninja_parts(dl, db, -1, -1, -1, -1, sx, sy, 1, 0);
        }
        let nname = db.npc_name(npc.template_id);
        dl.draw_text(sx, sy - 46, 8, 1, 255, 230, 110, true, &nname);
    }

    // 5. Dropped Items
    for it in &world.items {
        let sx = it.x - cam_x;
        let sy = it.y - cam_y;
        if sx < -30 || sx > cw + 30 { continue; }
        let bob = ((tick / 6) % 2) as i32 * 2;
        if let Some(info) = db.item_info(it.template_id) {
            let rect = db.resolve_small_img(info.icon_id);
            dl.draw_small(info.icon_id, rect, sx - 8, sy - 16 - bob, false);
        } else {
            dl.draw_circle(sx, sy - 8 - bob, 5, [255, 215, 64, 230], [255, 255, 255, 220]);
        }
    }

    // 6. Mobs (real cached PNG frames + Boss/TA/TL glow + HP bar + target lock `hd/focus`)
    for m in &world.mobs {
        if m.hp <= 0 || m.status == 0 { continue; }
        let sx = m.x - cam_x;
        let sy = m.y - cam_y;
        if sx < -48 || sx > cw + 48 { continue; }
        let is_hit = world.mob_hit_ticks.get(&m.id).copied().unwrap_or(0) > 0;
        let is_target = world.target_mob_id == Some(m.id);

        if m.is_boss || m.level_boss > 0 {
            let glow = if m.is_boss { [255, 60, 60, 70] } else if m.level_boss >= 2 { [255, 165, 0, 75] } else { [80, 180, 255, 70] };
            dl.draw_circle(sx, sy - 16, 19, glow, [255, 235, 120, 200]);
        }
        let frame_idx = ((tick / 6) % 3) as u8;
        dl.draw_mob(m.template_id, sx, sy, false, is_hit, frame_idx);

        if is_target {
            dl.draw_img("hd/focus", sx - 8, sy - 46 + ((tick / 5) % 3) as i32, 16, 12, false);
        }

        // HP bar
        let bw = 28;
        let pct = ((m.hp as i64 * bw as i64) / (m.max_hp.max(1) as i64)).clamp(0, bw as i64) as i32;
        dl.fill_rect(sx - bw / 2, sy - 34, bw, 4, 20, 12, 12, 220);
        dl.fill_rect(sx - bw / 2, sy - 34, pct, 4, if m.level_boss > 0 { 255 } else { 230 }, if m.level_boss > 0 { 165 } else { 42 }, 36, 255);
        if m.level_boss > 0 || m.is_boss {
            let tag = if m.is_boss { "BOSS" } else if m.level_boss >= 2 { "Thủ Lĩnh" } else { "Tinh Anh" };
            dl.draw_text(sx, sy - 45, 8, 1, 255, 215, 80, true, tag);
        }
    }

    // 7. Other Players
    for op in &world.other_players {
        let sx = op.x - cam_x;
        let sy = op.y - cam_y;
        if sx < -40 || sx > cw + 40 { continue; }
        draw_ninja_parts(dl, db, op.head, op.body, op.leg, op.weapon, sx, sy, op.dir, 0);
        dl.draw_text(sx, sy - 45, 8, 1, 170, 245, 255, true, &op.name);
    }

    // 8. MyChar (exact 30-frame TeaMobi `CharInfo`)
    let my_sx = world.body.x - cam_x;
    let my_sy = world.body.y - cam_y;
    let cf_idx = char_frame_index(world, tick);
    draw_ninja_parts(dl, db, world.head, world.body_part, world.leg_part, world.weapon_part, my_sx, my_sy, world.body.dir, cf_idx);
    let my_name = if world.char_name.is_empty() { "Ninja" } else { world.char_name.as_str() };
    dl.draw_text(my_sx, my_sy - 48, 8, 1, 255, 255, 130, true, my_name);

    // 9. Active Skill Projectiles (`nj_arrow`) & Visual FX (`nj_effect`) & Floating Damage
    for proj in &world.projectiles {
        let sx = proj.x as i32 - cam_x;
        let sy = proj.y as i32 - cam_y;
        let col = match proj.fallback_kind {
            1 => [100, 215, 255, 240],
            2 => [255, 110, 40, 240],
            3 => [110, 255, 150, 240],
            _ => [255, 235, 110, 240],
        };
        dl.draw_circle(sx, sy, 6, col, [255, 255, 255, 240]);
    }
    for fx in &world.effects {
        let sx = fx.x - cam_x;
        let sy = fx.y - cam_y;
        let r = 8 + (fx.age as i32 * 2);
        let alpha = ((fx.life as i32 * 22).clamp(40, 230)) as u8;
        let col = match fx.kind {
            1 => [110, 220, 255, alpha],
            2 => [255, 105, 45, alpha],
            3 => [120, 255, 160, alpha],
            4 => [255, 220, 80, alpha],
            _ => [255, 245, 160, alpha],
        };
        dl.draw_circle(sx, sy, r, [col[0], col[1], col[2], alpha / 2], col);
    }
    for ft in &world.float_texts {
        let sx = ft.x - cam_x;
        let sy = ft.y - cam_y - (15 - ft.life as i32);
        if ft.is_heal {
            dl.draw_text(sx, sy, 9, 1, 90, 255, 120, true, &ft.text);
        } else {
            dl.draw_text(sx, sy, 10, 1, 255, 230, 75, true, &ft.text);
        }
    }

    // ==================== OFFICIAL TEAMOBI iOS HUD (`ninja1..6.jpg`) ====================
    // A. Top-Left Official `hd/topbar` (`142x45`) + live HP/MP fill + Lv + Char name
    dl.draw_img("hd/topbar", 3, 2, 142, 45, false);
    let hp_fill = ((world.hp as i64 * 82) / (world.max_hp.max(1) as i64)).clamp(0, 82) as i32;
    let mp_fill = ((world.mp as i64 * 82) / (world.max_mp.max(1) as i64)).clamp(0, 82) as i32;
    dl.fill_rect(47, 13, hp_fill, 6, 228, 28, 34, 255);
    dl.fill_rect(47, 23, mp_fill, 6, 28, 122, 245, 255);
    dl.draw_text(21, 16, 9, 1, 255, 236, 115, true, &format!("{}", world.level.max(1)));
    dl.draw_text(48, 3, 8, 0, 255, 255, 255, true, my_name);
    dl.draw_text(48, 32, 7, 0, 255, 224, 110, true, &format!("HP:{} MP:{}", world.hp, world.mp));

    // Top-Left Quick Buttons under Topbar: Menu / Chat / Bag
    dl.draw_img("hd/menu", 6, 50, 24, 24, false);
    dl.draw_img("hd/chat", 34, 50, 24, 24, false);
    dl.fill_rect(62, 51, 34, 22, 68, 28, 8, 225);
    dl.stroke_rect(62, 51, 34, 22, 214, 168, 96, 255, 1);
    dl.draw_text(79, 57, 8, 1, 255, 232, 115, true, "Túi");

    // B. Top-Right Official `hd/mapborder` Minimap (`64x42`) + Map & Zone label
    let mm_x = cw - 68;
    let mm_y = 3;
    let mm_w = 64;
    let mm_h = 42;
    dl.fill_rect(mm_x + 2, mm_y + 2, mm_w - 4, mm_h - 4, 18, 28, 38, 220);
    // Mini player dot + mob dots
    let pmx = mm_x + 4 + ((world.body.x * (mm_w - 8)) / map_px_w.max(1)).clamp(0, mm_w - 8);
    let pmy = mm_y + 4 + ((world.body.y * (mm_h - 8)) / map_px_h.max(1)).clamp(0, mm_h - 8);
    for m in &world.mobs {
        if m.hp <= 0 { continue; }
        let mx = mm_x + 4 + ((m.x * (mm_w - 8)) / map_px_w.max(1)).clamp(0, mm_w - 8);
        let my = mm_y + 4 + ((m.y * (mm_h - 8)) / map_px_h.max(1)).clamp(0, mm_h - 8);
        dl.fill_rect(mx - 1, my - 1, 2, 2, 240, 60, 60, 230);
    }
    dl.fill_rect(pmx - 2, pmy - 2, 4, 4, 255, 235, 70, 255);
    dl.draw_img("hd/mapborder", mm_x, mm_y, mm_w, mm_h, false);
    let map_label = format!("[{}] {} K{}", world.map_id, world.map_name, world.zone_id);
    dl.draw_text(cw - 4, mm_y + mm_h + 2, 8, 2, 255, 240, 150, true, &map_label);

    // C. Bottom-Left Official TeaMobi iOS Analog `GamePad` (`hd/analog1` + `hd/analog2`)
    let pad_cx = 44;
    let pad_cy = ch - 44;
    dl.draw_img("hd/analog1", pad_cx - 32, pad_cy - 32, 64, 64, false);
    let knob_x = pad_cx + h.ios_ui.pad_dx.round() as i32;
    let knob_y = pad_cy + h.ios_ui.pad_dy.round() as i32;
    dl.draw_img("hd/analog2", knob_x - 14, knob_y - 14, 28, 28, false);

    // D. Bottom-Right Official TeaMobi iOS Action Arc: Center Attack (`hd/select`) + 5 Skills (`hd/skill`) + HP/MP Pots (`hd/hpp`/`hd/mpp`)
    let atk_cx = cw - 42;
    let atk_cy = ch - 42;
    dl.draw_img("hd/select", atk_cx - 24, atk_cy - 24, 48, 48, false);
    dl.draw_text(atk_cx, atk_cy - 5, 8, 1, 255, 245, 160, true, "Đánh");

    // 5 skill slots in official TeaMobi arc around attack button
    let skill_coords: [(i32, i32); 5] = [
        (cw - 92, ch - 26),
        (cw - 86, ch - 58),
        (cw - 64, ch - 84),
        (cw - 32, ch - 94),
        (cw - 122, ch - 26),
    ];
    for (idx, &(sx, sy)) in skill_coords.iter().enumerate() {
        dl.draw_img("hd/skill", sx - 13, sy - 13, 26, 26, false);
        if world.selected_skill_idx == idx {
            dl.stroke_rect(sx - 13, sy - 13, 26, 26, 255, 232, 86, 255, 2);
        }
        if let Some(&sid) = world.skills.get(idx) {
            if let Some(sk) = db.skill_info(sid) {
                let r = db.resolve_small_img(sk.icon_id);
                dl.draw_small(sk.icon_id, r, sx - 9, sy - 9, false);
            } else {
                dl.draw_text(sx, sy - 5, 8, 1, 255, 235, 140, true, &format!("S{}", idx + 1));
            }
        } else {
            dl.draw_text(sx, sy - 5, 8, 1, 180, 190, 205, true, &format!("{}", idx + 1));
        }
    }

    // Quick HP & MP Pot buttons (`hd/hpp`, `hd/mpp`)
    dl.draw_img("hd/hpp", cw - 126, ch - 60, 24, 24, false);
    dl.draw_img("hd/mpp", cw - 126, ch - 88, 24, 24, false);

    // E. Official 6x5 Emerald Bag Modal (`Hành trang`) when toggled!
    if h.ios_ui.show_bag {
        let bx = (cw - 216) / 2;
        let by = (ch - 186) / 2;
        dl.draw_wood_frame(bx, by, 216, 186, false);
        dl.draw_img("hd/bd2", bx + 78, by - 10, 60, 18, false);
        dl.draw_text(bx + 108, by + 6, 9, 1, 255, 232, 110, true, &format!("HÀNH TRANG ({} ô)", world.bag.len()));
        // Close [X]
        dl.fill_rect(bx + 194, by + 4, 18, 16, 160, 32, 32, 240);
        dl.draw_text(bx + 203, by + 7, 9, 1, 255, 255, 255, true, "X");

        // 6x5 dark emerald slots (matching official iOS bag screenshot!)
        for slot in 0..30usize {
            let col = (slot % 6) as i32;
            let row = (slot / 6) as i32;
            let sx = bx + 12 + col * 32;
            let sy = by + 24 + row * 28;
            let sel = h.ios_ui.selected_bag_slot == Some(slot);
            dl.fill_rect(sx, sy, 28, 24, 14, 52, 54, 245);
            dl.stroke_rect(sx, sy, 28, 24, if sel { 255 } else { 70 }, if sel { 255 } else { 130 }, if sel { 255 } else { 126 }, 255, if sel { 2 } else { 1 });
            if let Some(it) = world.bag.get(slot) {
                if let Some(info) = db.item_info(it.template_id) {
                    let r = db.resolve_small_img(info.icon_id);
                    dl.draw_small(info.icon_id, r, sx + 5, sy + 3, false);
                }
                if it.quantity > 1 {
                    dl.draw_text(sx + 26, sy + 14, 7, 2, 255, 240, 120, true, &format!("{}", it.quantity));
                }
            }
        }
        dl.draw_text(bx + 108, by + 168, 8, 1, 255, 225, 120, true, &format!("Yên: {} · Xu: {} · Lượng: {}", world.yen, world.xu, world.luong));
    }

    // F. Official NPC Dialog Overlay when open
    if let Some(ref dlg) = world.npc_dialog {
        let dx = (cw - 240) / 2;
        let dy = (ch - 150) / 2;
        dl.draw_wood_frame(dx, dy, 240, 150, false);
        dl.draw_text(dx + 120, dy + 8, 9, 1, 255, 232, 110, true, &dlg.title);
        for (i, opt) in dlg.options.iter().take(5).enumerate() {
            let ry = dy + 26 + (i as i32) * 23;
            dl.fill_rect(dx + 12, ry, 216, 20, 96, 44, 14, 235);
            dl.stroke_rect(dx + 12, ry, 216, 20, 214, 168, 96, 255, 1);
            dl.draw_text(dx + 120, ry + 5, 8, 1, 255, 255, 255, true, opt);
        }
    }
}

fn paint_char_select(dl: &mut DisplayList, h: &HostRuntime, aid: u32, cw: i32, ch: i32) {
    draw_scenery_bg(dl, 0, (h.ios_ui.frame_tick as i32) / 2, cw, ch);
    dl.draw_text(cw / 2, 16, 11, 1, 255, 232, 110, true, "CHỌN NHÂN VẬT (Bản iOS Gốc · Rust)");
    let Some(w) = h.worlds.get(&aid) else { return };
    let card_w = 96;
    let card_h = 132;
    let gap = 16;
    let start_x = (cw - (3 * card_w + 2 * gap)) / 2;
    let y = (ch - card_h) / 2 + 8;

    for i in 0..3usize {
        let x = start_x + (i as i32) * (card_w + gap);
        let has_char = i < w.char_slots.len();
        dl.draw_wood_frame(x, y, card_w, card_h, has_char && i == 0);
        if let Some(c) = w.char_slots.get(i) {
            draw_ninja_parts(dl, &h.gamedata, c.head, c.body, c.leg, c.weapon, x + card_w / 2, y + 74, 1, 0);
            dl.draw_text(x + card_w / 2, y + 86, 9, 1, 255, 235, 115, true, &c.name);
            dl.draw_text(x + card_w / 2, y + 101, 8, 1, 255, 255, 255, true, &format!("Lv.{}", c.level));
            dl.draw_text(x + card_w / 2, y + 114, 7, 1, 170, 235, 255, true, &c.sect);
        } else {
            dl.draw_text(x + card_w / 2, y + 60, 9, 1, 160, 170, 185, true, "Trống");
        }
    }
}

fn paint_connecting_or_splash(dl: &mut DisplayList, h: &HostRuntime, aid: u32, cw: i32, ch: i32) {
    draw_scenery_bg(dl, 0, (h.ios_ui.frame_tick as i32) / 2, cw, ch);
    // Official TeaMobi 4x HD Ninja School Logo (`hd/tt`)
    dl.draw_img("hd/tt", (cw - 168) / 2, 16, 168, 96, false);

    let bx = (cw - 280) / 2;
    let by = 126;
    dl.draw_wood_frame(bx, by, 280, 96, false);
    if let Some(w) = h.worlds.get(&aid) {
        let acc_user = h.accounts.iter().find(|a| a.id == aid).map(|a| a.user.as_str()).unwrap_or("");
        dl.draw_text(cw / 2, by + 16, 10, 1, 255, 232, 110, true, &format!("Tài khoản: {} · [{}]", acc_user, w.phase.as_str()));
        dl.draw_text(cw / 2, by + 40, 9, 1, 255, 255, 255, true, &w.status_text);
        dl.draw_text(cw / 2, by + 66, 8, 1, 150, 240, 185, true, "Lõi 100% Rust Siêu Nhẹ · ReLogin Tự Động · 0 FPS Ready");
    } else {
        dl.draw_text(cw / 2, by + 24, 10, 1, 255, 232, 110, true, "NSOVTIDOL · 100% RUST iOS ENGINE");
        dl.draw_text(cw / 2, by + 50, 9, 1, 255, 255, 255, true, "Chọn tài khoản bên dưới hoặc gõ lệnh CMD!");
    }
}

/// Renders one complete logical frame (`420x262`) purely in Rust into a compact `NSOR` binary buffer.
pub fn render_ios_frame(h: &mut HostRuntime, req_w: u16, req_h: u16) -> Vec<u8> {
    let cw = (req_w as i32).clamp(320, 640);
    let ch = (req_h as i32).clamp(200, 420);
    h.ios_ui.frame_tick = h.ios_ui.frame_tick.wrapping_add(1);

    let aid = active_target_account(h);
    // Step offline Kojin preview smoothly if no live online account is active!
    if aid == PREVIEW_ACCOUNT_ID {
        if h.preview_world.mobs.is_empty() {
            h.viewed_account_id = Some(PREVIEW_ACCOUNT_ID);
            h.enter_map_preview(10, 1, 0);
        }
        h.step_viewer_preview_tick();
    }

    let phase = if aid == PREVIEW_ACCOUNT_ID {
        SessionPhase::InGame
    } else {
        h.worlds.get(&aid).map(|w| w.phase).unwrap_or(SessionPhase::Offline)
    };

    let mut dl = DisplayList::new(cw as u16, ch as u16);
    match phase {
        SessionPhase::InGame => paint_in_game(&mut dl, h, aid, cw, ch),
        SessionPhase::CharSelect => paint_char_select(&mut dl, h, aid, cw, ch),
        _ => paint_connecting_or_splash(&mut dl, h, aid, cw, ch),
    }
    dl.finish()
}

/// 100% Pure-Rust touch hit-testing for the Official TeaMobi iOS viewport (`420x262` logical coordinates).
/// `event_kind`: 0 = Down, 1 = Move, 2 = Up.
pub fn handle_ios_touch(h: &mut HostRuntime, event_kind: u8, lx: i16, ly: i16) {
    let cw = LOGICAL_W;
    let ch = LOGICAL_H;
    let x = lx as i32;
    let y = ly as i32;
    let aid = active_target_account(h);
    h.viewed_account_id = Some(aid);

    // Release GamePad on Touch Up
    if event_kind == 2 {
        if h.ios_ui.pad_active {
            h.ios_ui.pad_active = false;
            h.ios_ui.pad_dx = 0.0;
            h.ios_ui.pad_dy = 0.0;
            h.viewer_set_input(0, false, false);
        }
        return;
    }

    let phase = if aid == PREVIEW_ACCOUNT_ID {
        SessionPhase::InGame
    } else {
        h.worlds.get(&aid).map(|w| w.phase).unwrap_or(SessionPhase::Offline)
    };

    // 1. CharSelect 3-card touch
    if phase == SessionPhase::CharSelect {
        if event_kind == 0 {
            let card_w = 96;
            let gap = 16;
            let start_x = (cw - (3 * card_w + 2 * gap)) / 2;
            for i in 0..3usize {
                let cx = start_x + (i as i32) * (card_w + gap);
                if x >= cx && x <= cx + card_w {
                    if let Some(cname) = h.worlds.get(&aid).and_then(|w| w.char_slots.get(i)).map(|c| c.name.clone()) {
                        h.queue_action(aid, OutgoingAction::SelectChar(cname));
                    }
                    break;
                }
            }
        }
        return;
    }

    if phase != SessionPhase::InGame {
        return;
    }

    // 2. GamePad Analog drag (`cx=44, cy=ch-44, R=34`)
    let pad_cx = 44;
    let pad_cy = ch - 44;
    let dx_pad = (x - pad_cx) as f32;
    let dy_pad = (y - pad_cy) as f32;
    let dist_pad = (dx_pad * dx_pad + dy_pad * dy_pad).sqrt();
    if (event_kind == 0 && dist_pad <= 38.0) || (event_kind == 1 && h.ios_ui.pad_active) {
        h.ios_ui.pad_active = true;
        let max_r = 22.0f32;
        if dist_pad > max_r && dist_pad > 0.001 {
            h.ios_ui.pad_dx = dx_pad * max_r / dist_pad;
            h.ios_ui.pad_dy = dy_pad * max_r / dist_pad;
        } else {
            h.ios_ui.pad_dx = dx_pad;
            h.ios_ui.pad_dy = dy_pad;
        }
        let dir = if h.ios_ui.pad_dx > 6.0 { 1 } else if h.ios_ui.pad_dx < -6.0 { -1 } else { 0 };
        let jump = h.ios_ui.pad_dy < -9.0;
        let down = h.ios_ui.pad_dy > 11.0;
        h.viewer_set_input(dir, jump, down);
        return;
    }

    if event_kind != 0 {
        return;
    }

    // 3. Bag Modal overlay touch
    if h.ios_ui.show_bag {
        let bx = (cw - 216) / 2;
        let by = (ch - 186) / 2;
        if x < bx || x > bx + 216 || y < by || y > by + 186 || (x >= bx + 190 && y <= by + 24) {
            h.ios_ui.show_bag = false;
            return;
        }
        for slot in 0..30usize {
            let col = (slot % 6) as i32;
            let row = (slot / 6) as i32;
            let sx = bx + 12 + col * 32;
            let sy = by + 24 + row * 28;
            if x >= sx && x <= sx + 28 && y >= sy && y <= sy + 24 {
                if h.ios_ui.selected_bag_slot == Some(slot) {
                    if let Some(idx) = h.worlds.get(&aid).and_then(|w| w.bag.get(slot)).map(|b| b.index) {
                        h.queue_action(aid, OutgoingAction::UseBagItem(idx));
                    }
                } else {
                    h.ios_ui.selected_bag_slot = Some(slot);
                }
                return;
            }
        }
        return;
    }

    // 4. NPC Dialog touch
    let has_npc_dlg = h.worlds.get(&aid).and_then(|w| w.npc_dialog.as_ref()).is_some();
    if has_npc_dlg {
        let dx = (cw - 240) / 2;
        let dy = (ch - 150) / 2;
        if x < dx || x > dx + 240 || y < dy || y > dy + 150 {
            if let Some(w) = h.worlds.get_mut(&aid) { w.npc_dialog = None; }
            return;
        }
        for i in 0..5usize {
            let ry = dy + 26 + (i as i32) * 23;
            if y >= ry && y <= ry + 20 {
                if let Some(nid) = h.worlds.get(&aid).and_then(|w| w.npc_dialog.as_ref()).map(|d| d.npc_id) {
                    h.queue_action(aid, OutgoingAction::NpcMenuChoice(nid, i as u8, 0));
                    if let Some(w) = h.worlds.get_mut(&aid) { w.npc_dialog = None; }
                }
                return;
            }
        }
        return;
    }

    // 5. Top-Left HUD buttons (`hd/menu`, `hd/chat`, `Túi`)
    if x >= 62 && x <= 96 && y >= 50 && y <= 74 {
        h.ios_ui.show_bag = true;
        return;
    }
    if x >= 6 && x <= 30 && y >= 50 && y <= 74 {
        // Toggle Tàn sát quick flag for viewed account!
        if aid != PREVIEW_ACCOUNT_ID {
            if let Some(a) = h.accounts.iter_mut().find(|a| a.id == aid) {
                a.config.flags ^= FLAG_TANSAT;
                a.auto_enabled = true;
            }
            h.persistence.save_accounts(&h.accounts);
        }
        return;
    }

    // 6. Bottom-Right Center Attack button (`hd/select`)
    let atk_cx = cw - 42;
    let atk_cy = ch - 42;
    if (x - atk_cx).abs() <= 24 && (y - atk_cy).abs() <= 24 {
        h.viewer_control("attack", 0);
        return;
    }

    // 7. 5-Skill Arc taps
    let skill_coords: [(i32, i32); 5] = [
        (cw - 92, ch - 26),
        (cw - 86, ch - 58),
        (cw - 64, ch - 84),
        (cw - 32, ch - 94),
        (cw - 122, ch - 26),
    ];
    for (idx, &(sx, sy)) in skill_coords.iter().enumerate() {
        if (x - sx).abs() <= 14 && (y - sy).abs() <= 14 {
            h.viewer_control("skill", idx as i32);
            h.viewer_control("attack", 0);
            return;
        }
    }

    // 8. Quick HP / MP Pot buttons
    if (x - (cw - 114)).abs() <= 14 && (y - (ch - 48)).abs() <= 14 {
        h.viewer_control("use_hp", 0);
        return;
    }
    if (x - (cw - 114)).abs() <= 14 && (y - (ch - 76)).abs() <= 14 {
        h.viewer_control("use_mp", 0);
        return;
    }

    // 9. World Tap -> Walk / Lock Mob / Talk NPC / Pick Item / Enter Waypoint!
    let wx = x + h.ios_ui.cam_x.round() as i32;
    let wy = y + h.ios_ui.cam_y.round() as i32;
    h.viewer_tap_world(wx, wy);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_pure_rust_ios_renderer_emits_valid_nsor_stream_and_touch() {
        let tmp = std::env::temp_dir().join(format!("nso_render_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        let mut h = HostRuntime::new(&tmp, &tmp);

        let bytes = render_ios_frame(&mut h, 420, 262);
        assert!(bytes.len() > 64);
        assert_eq!(&bytes[0..4], b"NSOR");
        let w = u16::from_le_bytes([bytes[4], bytes[5]]);
        let ht = u16::from_le_bytes([bytes[6], bytes[7]]);
        let cnt = u32::from_le_bytes([bytes[8], bytes[9], bytes[10], bytes[11]]);
        assert_eq!((w, ht), (420, 262));
        assert!(cnt >= 25, "Expected rich HUD + world draw commands, got {}", cnt);

        // Tap Bag button (x=78, y=60) -> opens Bag modal in Rust!
        handle_ios_touch(&mut h, 0, 78, 60);
        assert!(h.ios_ui.show_bag);
        let bytes_bag = render_ios_frame(&mut h, 420, 262);
        let cnt_bag = u32::from_le_bytes([bytes_bag[8], bytes_bag[9], bytes_bag[10], bytes_bag[11]]);
        assert!(cnt_bag > cnt + 30, "Bag overlay must emit 30 slot rects");

        // Tap outside Bag -> closes Bag!
        handle_ios_touch(&mut h, 0, 5, 5);
        assert!(!h.ios_ui.show_bag);

        // Drag GamePad right -> sets hold_dir = 1
        handle_ios_touch(&mut h, 0, 62, 262 - 44);
        assert!(h.ios_ui.pad_active);
        assert_eq!(h.preview_world.hold_dir, 1);
        handle_ios_touch(&mut h, 2, 62, 262 - 44);
        assert!(!h.ios_ui.pad_active);
        assert_eq!(h.preview_world.hold_dir, 0);

        let _ = std::fs::remove_dir_all(&tmp);
    }
}
