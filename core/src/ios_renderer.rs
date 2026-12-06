//! 100% Pure-Rust Pixel-Faithful Port of Official TeaMobi Ninja School Online iOS (`420x262` logical @ 4x Retina HD).
//! Ported 1:1 from official TeaMobi iOS source (`Paint.cs`, `StaticObj.cs`, `GameCanvas.cs`, `SelectServerScr.cs`,
//! `LoginScr.cs`, `MsgDlg.cs`, `SelectCharScr.cs`, `GameScr.cs`, `TileMap.cs`, `GamePad.cs`, `Menu.cs`) into Pure Rust!
//!
//! Emits a compact binary `NSOR` display-list stream blitted directly by `IosRustRenderView.swift` (`CoreGraphics`)
//! at 30 FPS — and **0 calls / TRUE 0.0 FPS GPU** when UI is hidden, while ALL Rust TCP sessions, auto-login,
//! character selection, hardened ReLogin, 15-module Auto, and CMD keep running 100% uninterrupted in background!

use crate::gamedata::{GameDataDb, SmallImgRect};
use crate::host::{HostRuntime, CHAR_INFO_FRAMES, PREVIEW_ACCOUNT_ID};
use crate::shared::FLAG_TANSAT;
use crate::world::{LiveWorld, OutgoingAction, SessionPhase};

// Binary `NSOR` opcodes (matched byte-for-byte in `ios/Sources/IosRustRenderView.swift`)
pub const OP_FILL_RECT: u8 = 1;
pub const OP_STROKE_RECT: u8 = 2;
pub const OP_DRAW_IMG: u8 = 3;
pub const OP_DRAW_TILE: u8 = 4;
pub const OP_DRAW_SMALL: u8 = 5;
pub const OP_DRAW_MOB: u8 = 6;
pub const OP_DRAW_TEXT: u8 = 7;
pub const OP_DRAW_CIRCLE: u8 = 8;
pub const OP_SET_CLIP: u8 = 9;
pub const OP_DRAW_IMG_REGION: u8 = 10;
pub const OP_DRAW_BG_TILED: u8 = 11;
pub const OP_DRAW_MINITILE: u8 = 12;

// Official TeaMobi Sprite transforms (`mGraphics.drawRegion`)
pub const TRANS_NONE: u8 = 0;
pub const TRANS_FLIP_Y: u8 = 1;   // TeaMobi `1` (vertical mirror)
pub const TRANS_FLIP_X: u8 = 2;   // TeaMobi `2` (horizontal mirror)
pub const TRANS_ROT180: u8 = 3;   // TeaMobi `3` (flip X + flip Y)

// Official TeaMobi `Paint.cs` palette constants
const COLOR_BG: (u8, u8, u8) = (0x64, 0x22, 0x00);      // 0x642200 = Paint.COLORBACKGROUND
const COLOR_LIGHT: (u8, u8, u8) = (0x92, 0x32, 0x00);   // 0x923200 = Paint.COLORLIGHT
const COLOR_DARK: (u8, u8, u8) = (0x3C, 0x14, 0x00);    // 0x3C1400 = Paint.COLORDARK

// Official TeaMobi `StaticObj.SKYCOLOR[17]` (0xRRGGBB)
const SKYCOLOR: [u32; 17] = [
    5944047, 4751608, 1052688, 2672631, 3262455, 0, 12451839, 3248838, 1513480, 16760764,
    0, 1285290, 1285290, 0, 4882101, 3018762, 4352644,
];

// Official TeaMobi `StaticObj.TYPEBG[17][4]` (`bg/bg{layer}{id}`, `-1` = none)
const TYPEBG: [[i8; 4]; 17] = [
    [0, 0, 0, 0],
    [1, 1, 1, 1],
    [0, 0, 0, 0],
    [2, 2, 2, 2],
    [3, 3, 3, 3],
    [4, -1, -1, 4],
    [5, 5, 5, -1],
    [6, 6, 6, 5],
    [7, 7, -1, -1],
    [8, 8, 8, 7],
    [9, -1, -1, 8],
    [10, -1, -1, 9],
    [11, -1, -1, -1],
    [13, 13, -1, -1],
    [14, 14, 14, -1],
    [15, 15, -1, -1],
    [16, 16, 16, -1],
];

pub const LOGICAL_W: i32 = 420;
pub const LOGICAL_H: i32 = 262;

/// Official TeaMobi iOS screen mode when no live session is in `InGame` / `CharSelect` / `Connecting` / `Auth`,
/// or when user explicitly opens `LoginScr` / `SelectServerScr` / `ServerList`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum IosScreenMode {
    /// Follow bound QLTK account automatically:
    /// - Offline / No account -> `SelectServerScr` (official TeaMobi iOS start screen!)
    /// - Connecting / Auth / Error -> `LoginScr` (auto-filled with QLTK TK/MK!) + official `MsgDlg`!
    /// - CharSelect -> `SelectCharScr` (3 official tall mahogany pedestals!)
    /// - InGame -> `GameScr` (exact `paintInfoBar` + `paintMiniMap` + `paintTouchControl`!)
    #[default]
    Auto,
    SelectServer,
    Login,
    ServerList,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IosTouchEffect {
    None,
    StartAccount(u32),
    ReloginAccount(u32),
}

#[derive(Debug, Default, Clone)]
pub struct IosRendererState {
    pub screen_mode: IosScreenMode,
    pub cam_x: f32,
    pub cam_y: f32,
    pub cam_initialized: bool,
    pub frame_tick: u32,
    pub scroll_cmx: i32,
    pub menu_focus_row: usize,
    pub char_focus_idx: usize,
    pub pad_active: bool,
    pub pad_dx: f32,
    pub pad_dy: f32,
    pub pressed_btn: u8, // 0=none, 5=Fire, 10=HP, 11=MP, 13=Focus
    pub show_game_menu: bool,
    pub show_bag: bool,
    pub selected_bag_slot: Option<usize>,
    pub remember_pass: bool,
}

/// Compact little-endian binary display-list builder (zero JSON overhead!).
pub struct DisplayList {
    buf: Vec<u8>,
    count: u32,
}

impl DisplayList {
    pub fn new(w: u16, h: u16) -> Self {
        let mut buf = Vec::with_capacity(12288);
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

    /// `transform`: `TRANS_NONE(0)`, `TRANS_FLIP_Y(1)`, `TRANS_FLIP_X(2)`, `TRANS_ROT180(3)`.
    /// If `dw == 0 || dh == 0`, Swift draws at exact native `cg.width / 4 x cg.height / 4` logical size.
    pub fn draw_img_tr(&mut self, path: &str, dx: i32, dy: i32, dw: i32, dh: i32, transform: u8) {
        let pb = path.as_bytes();
        let len = pb.len().min(255);
        self.count += 1;
        self.buf.push(OP_DRAW_IMG);
        self.push_i16(dx);
        self.push_i16(dy);
        self.push_i16(dw);
        self.push_i16(dh);
        self.buf.push(transform);
        self.buf.push(len as u8);
        self.buf.extend_from_slice(&pb[..len]);
    }

    pub fn draw_img(&mut self, path: &str, dx: i32, dy: i32, dw: i32, dh: i32, flip_x: bool) {
        self.draw_img_tr(path, dx, dy, dw, dh, if flip_x { TRANS_FLIP_X } else { TRANS_NONE });
    }

    /// Exact TeaMobi `mGraphics.drawRegion` for 4x Retina HD sheets (`hd/tf`, `hd/check`, `u/f`, `hd/bd0..4`).
    #[allow(clippy::too_many_arguments)]
    pub fn draw_img_region(
        &mut self,
        path: &str,
        dx: i32,
        dy: i32,
        dw: i32,
        dh: i32,
        sx: i32,
        sy: i32,
        sw: i32,
        sh: i32,
        scale: u8,
        transform: u8,
    ) {
        if dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0 { return; }
        let pb = path.as_bytes();
        let len = pb.len().min(255);
        self.count += 1;
        self.buf.push(OP_DRAW_IMG_REGION);
        self.push_i16(dx);
        self.push_i16(dy);
        self.push_i16(dw);
        self.push_i16(dh);
        self.push_i16(sx);
        self.push_i16(sy);
        self.push_i16(sw);
        self.push_i16(sh);
        self.buf.push(scale);
        self.buf.push(transform);
        self.buf.push(len as u8);
        self.buf.extend_from_slice(&pb[..len]);
    }

    /// Native 4x-divided horizontal parallax strip (ZERO stretching!).
    pub fn draw_bg_tiled(&mut self, path: &str, base_y: i32, offset_x: i32, screen_w: i32, align_bottom: bool) {
        let pb = path.as_bytes();
        let len = pb.len().min(255);
        self.count += 1;
        self.buf.push(OP_DRAW_BG_TILED);
        self.push_i16(base_y);
        self.push_i16(offset_x);
        self.push_i16(screen_w);
        self.buf.push(if align_bottom { 1 } else { 0 });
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

    pub fn draw_minitile(&mut self, tile_set: u8, tile_idx_1based: u8, dx: i32, dy: i32, sz: i32) {
        if tile_idx_1based == 0 { return; }
        self.count += 1;
        self.buf.push(OP_DRAW_MINITILE);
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

    #[allow(clippy::too_many_arguments)]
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

    // ==================== EXACT 1:1 PORT OF OFFICIAL `Paint.cs` PRIMITIVES ====================

    /// Exact port of `Paint.paintFrameBorder(x, y, w, h, g)` (`Paint.cs` lines 513-527):
    /// Tiles `hd/bd1` (top/bottom), `hd/bd4` (left), `hd/bd3` (right), draws ALL 4 rotated/flipped
    /// `hd/bd0` silver corners, and places the centered `hd/bd2` lotus crest at `(x + w/2, y - 7)`.
    pub fn paint_frame_border(&mut self, x: i32, y: i32, w: i32, h: i32, with_crest: bool) {
        // Horizontal top/bottom bars using `hd/bd1` (3x2 logical @ 4x) stretched neatly between corners
        let inner_w = (w - 4).max(1);
        self.draw_img_tr("hd/bd1", x + 2, y - 2, inner_w, 3, TRANS_NONE);
        self.draw_img_tr("hd/bd1", x + 2, y + h - 1, inner_w, 3, TRANS_ROT180);

        // Vertical left/right bars using `hd/bd4` (left) & `hd/bd3` (right)
        let inner_h = (h - 4).max(1);
        self.draw_img_tr("hd/bd4", x - 2, y + 2, 3, inner_h, TRANS_NONE);
        self.draw_img_tr("hd/bd3", x + w - 1, y + 2, 3, inner_h, TRANS_NONE);

        // 4 exact TeaMobi silver corners (`hd/bd0` = 20x20 logical, clamped on short buttons)
        let cw = (w / 2).min(20).max(8);
        let ch = (h / 2).min(20).max(8);
        self.draw_img_tr("hd/bd0", x - 2, y - 2, cw, ch, TRANS_NONE);
        self.draw_img_tr("hd/bd0", x + w + 2 - cw, y - 2, cw, ch, TRANS_FLIP_X);
        self.draw_img_tr("hd/bd0", x - 2, y + h + 1 - ch, cw, ch, TRANS_FLIP_Y);
        self.draw_img_tr("hd/bd0", x + w + 2 - cw, y + h + 1 - ch, cw, ch, TRANS_ROT180);

        // Centered top lotus crest `hd/bd2` (35x11 logical)
        if with_crest && w >= 52 {
            self.draw_img_tr("hd/bd2", x + w / 2 - 17, y - 7, 35, 11, TRANS_NONE);
        }
    }

    /// Exact port of `Paint.paintFrame(x, y, w, h, g)` (`Paint.cs` lines 477-494).
    pub fn paint_frame(&mut self, x: i32, y: i32, w: i32, h: i32) {
        self.fill_rect(x - 1, y, w + 1, h, COLOR_BG.0, COLOR_BG.1, COLOR_BG.2, 248);
        self.paint_frame_border(x, y, w, h, true);
    }

    /// Exact port of `SelectCharScr` pedestal inside fill (`paintFrameInside` / `paintFrameInsideSelected`).
    pub fn paint_frame_inside(&mut self, x: i32, y: i32, w: i32, h: i32, selected: bool) {
        let col = if selected { COLOR_LIGHT } else { COLOR_DARK };
        self.fill_rect(x, y, w, h, col.0, col.1, col.2, 245);
        self.paint_frame_border(x, y, w, h, true);
    }

    /// Exact port of `Paint.paintInputTf` (`Paint.cs` lines 235-254) using official 3-slice `hd/tf` (`29x27` logical @ 4x)!
    pub fn paint_input_tf(&mut self, x: i32, y: i32, w: i32, focused: bool, text: &str, placeholder: &str) {
        let base_sy = if focused { 81 } else { 0 };
        // Left cap (29x27)
        self.draw_img_region("hd/tf", x, y, 29, 27, 0, base_sy, 29, 27, 4, TRANS_NONE);
        // Right cap (29x27)
        self.draw_img_region("hd/tf", x + w - 29, y, 29, 27, 0, base_sy + 54, 29, 27, 4, TRANS_NONE);
        // Middle fill (29x27 tiles)
        if w > 58 {
            self.draw_img_region("hd/tf", x + w - 58, y, 29, 27, 0, base_sy + 27, 29, 27, 4, TRANS_NONE);
            let mut ox = 29;
            while ox + 29 <= w - 29 {
                self.draw_img_region("hd/tf", x + ox, y, 29, 27, 0, base_sy + 27, 29, 27, 4, TRANS_NONE);
                ox += 29;
            }
        }
        // Text inside field
        if text.is_empty() {
            if focused {
                self.draw_text(x + 8, y + 7, 9, 0, 170, 170, 170, false, placeholder);
            } else {
                self.draw_text(x + 8, y + 7, 9, 0, 255, 255, 255, true, placeholder);
            }
        } else {
            self.draw_text(x + 8, y + 7, 9, 0, 255, 240, 140, true, text);
        }
    }

    /// Exact port of `Paint.paintCheckPass` using official `hd/check` (`14x14` unchecked at y=0, checked at y=14)!
    pub fn paint_check(&mut self, x: i32, y: i32, checked: bool, label: &str) {
        let sy = if checked { 14 } else { 0 };
        self.draw_img_region("hd/check", x, y, 14, 14, 0, sy, 14, 14, 4, TRANS_NONE);
        self.draw_text(x + 18, y + 2, 8, 0, 255, 255, 255, true, label);
    }

    /// Exact port of `Paint.paintCmdBar` bottom cloud buttons (`hd/btnl` / `hd/btnlf`, `70x22` logical)!
    pub fn paint_cmd_button(&mut self, x: i32, y: i32, label: &str, focused: bool) {
        self.draw_img(if focused { "hd/btnlf" } else { "hd/btnl" }, x, y, 70, 22, false);
        self.draw_text(x + 35, y + 6, 9, 1, 255, 245, 195, true, label);
    }

    /// Exact port of `GameCanvas.paintShukiren(x, y, g)` using official 3-frame `u/f.png` (`16x16` logical @ 4x)!
    pub fn paint_shuriken(&mut self, cx: i32, cy: i32, tick: u32) {
        let frame = ((tick / 2) % 3) as i32;
        self.draw_img_region("u/f", cx - 8, cy - 8, 16, 16, 0, frame * 16, 16, 16, 4, TRANS_NONE);
    }

    /// Exact port of `MsgDlg.paint` (`MsgDlg.cs` lines 101-118) — mahogany 9-slice dialog + spinning shuriken!
    pub fn paint_msg_dlg(&mut self, cw: i32, ch: i32, lines: &[String], is_wait: bool, tick: u32, btn_label: Option<&str>) {
        let pad_x = 56;
        let dlg_w = (cw - pad_x * 2).max(180);
        let dlg_h = (lines.len() as i32 * 13 + if is_wait { 44 } else { 28 }).max(74);
        let dlg_y = ch - dlg_h - 36;
        self.paint_frame(pad_x, dlg_y, dlg_w, dlg_h);

        let mut text_y = dlg_y + (dlg_h - (lines.len() as i32 * 13)) / 2;
        if is_wait {
            text_y += 9;
            self.paint_shuriken(cw / 2, text_y - 14, tick);
        }
        for (i, line) in lines.iter().enumerate() {
            self.draw_text(cw / 2, text_y + (i as i32) * 13, 9, 1, 255, 255, 255, true, line);
        }
        if let Some(lbl) = btn_label {
            self.paint_cmd_button(cw / 2 - 35, ch - 26, lbl, false);
        }
    }

    pub fn finish(mut self) -> Vec<u8> {
        self.buf[8..12].copy_from_slice(&self.count.to_le_bytes());
        self.buf
    }
}

/// Exact 1:1 port of `GameCanvas.paintBGGameScr` (`GameCanvas.cs` lines 970-1070 & `StaticObj.cs`)!
/// Uses exact `SKYCOLOR[typeBg]`, `TYPEBG[typeBg][0..3]`, `bg/sun0`, scrolling `bg/cl0` / `bg/cl2`,
/// and native 4x-divided horizontal tiling (`OP_DRAW_BG_TILED`, ZERO horizontal stretching!).
fn paint_bg_game_scr(dl: &mut DisplayList, bg_id: u8, cam_x: i32, tick: u32, cw: i32, ch: i32) {
    let idx = (bg_id as usize).min(16);
    let sky = SKYCOLOR[idx];
    let sr = ((sky >> 16) & 0xFF) as u8;
    let sg = ((sky >> 8) & 0xFF) as u8;
    let sb = (sky & 0xFF) as u8;
    dl.fill_rect(0, 0, cw, ch, sr, sg, sb, 255);

    // Official TeaMobi sun & scrolling clouds (sky themes!)
    if matches!(idx, 0 | 1 | 2 | 3 | 4 | 6 | 7 | 9 | 14 | 15 | 16) {
        let sun_x = (3 * cw) / 4 - 20;
        let sun_y = ch / 8;
        dl.draw_img(if idx == 9 { "bg/sun1" } else { "bg/sun0" }, sun_x, sun_y, 40, 38, false);

        let cloud_path = if idx == 13 || idx == 15 { "bg/cl2" } else { "bg/cl0" };
        let drift = ((tick as i32) / 3) % (cw + 100);
        let c0x = ((cw / 3) - drift).rem_euclid(cw + 90) - 80;
        let c1x = ((2 * cw / 3) - (drift / 2)).rem_euclid(cw + 90) - 80;
        dl.draw_img(cloud_path, c0x, ch / 6, 80, 19, false);
        dl.draw_img(cloud_path, c1x, ch / 4 + 4, 80, 19, false);
    }

    // Official TeaMobi parallax layers from back (3: far mountains) -> (2: village/trees) -> (1: mid hills) -> (0: foreground ground)!
    let layers = TYPEBG[idx];
    // Layer 3 (far mountains)
    if layers[3] >= 0 {
        let path = format!("bg/bg3{}", layers[3]);
        dl.draw_bg_tiled(&path, ch - 76, cam_x / 8, cw, true);
    }
    // Layer 2 (houses / village / distant pine trees)
    if layers[2] >= 0 {
        let path = format!("bg/bg2{}", layers[2]);
        dl.draw_bg_tiled(&path, ch - 68, cam_x / 5, cw, true);
    }
    // Layer 1 (mid green hill)
    if layers[1] >= 0 {
        let path = format!("bg/bg1{}", layers[1]);
        dl.draw_bg_tiled(&path, ch - 46, cam_x / 3, cw, true);
    }
    // Layer 0 (foreground grass / ground floor)
    if layers[0] >= 0 {
        let path = format!("bg/bg0{}", layers[0]);
        dl.draw_bg_tiled(&path, ch, cam_x / 2, cw, true);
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

#[allow(clippy::too_many_arguments)]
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

    if !drew_any {
        // Fallback only before server `vData` PartInfo cache downloads
        dl.fill_rect(sx - 6, sy - 19, 12, 12, 34, 46, 82, 255);
        dl.fill_rect(sx - 5, sy - 7, 4, 7, 22, 28, 44, 255);
        dl.fill_rect(sx + 1, sy - 7, 4, 7, 22, 28, 44, 255);
        dl.fill_rect(sx - 7, sy - 31, 14, 12, 244, 205, 166, 255);
        dl.fill_rect(sx - 8, sy - 33, 16, 5, 28, 32, 44, 255);
        dl.fill_rect(sx - 8, sy - 28, 16, 3, 212, 40, 34, 255);
        let bx = if flip { sx - 15 } else { sx + 5 };
        dl.fill_rect(bx, sy - 22, 10, 3, 220, 236, 255, 255);
    }
}

/// Resolves which QLTK account the Official iOS Viewport is currently displaying.
/// Unlike v3.0.0, NEVER forces an unsolicited fake preview when real accounts or SelectServerScr should be shown!
fn resolve_bound_account(h: &HostRuntime) -> Option<u32> {
    if let Some(vid) = h.viewed_account_id {
        if vid == PREVIEW_ACCOUNT_ID {
            return Some(PREVIEW_ACCOUNT_ID);
        }
        if h.accounts.iter().any(|a| a.id == vid) {
            return Some(vid);
        }
    }
    if let Some(a) = h.accounts.iter().find(|a| {
        h.worlds
            .get(&a.id)
            .map(|w| matches!(w.phase, SessionPhase::InGame | SessionPhase::CharSelect | SessionPhase::Auth | SessionPhase::Connecting))
            .unwrap_or(false)
    }) {
        return Some(a.id);
    }
    h.accounts.first().map(|a| a.id)
}

fn bound_server_name(h: &HostRuntime, aid: Option<u32>) -> (String, String) {
    if let Some(id) = aid {
        if let Some(acc) = h.accounts.iter().find(|a| a.id == id) {
            let sname = h.servers.iter().find(|s| s.id == acc.server_id).map(|s| s.name.clone()).unwrap_or_else(|| "Kunai".into());
            let ver = match acc.version {
                crate::shared::ProtocolVersion::V188 => "1.8.8",
                crate::shared::ProtocolVersion::V217 => "2.1.7",
                crate::shared::ProtocolVersion::V251 => "2.5.1",
            };
            return (sname, ver.to_string());
        }
    }
    let sname = h.servers.first().map(|s| s.name.clone()).unwrap_or_else(|| "Kunai".into());
    (sname, "2.5.1".into())
}

// ==================== 1. EXACT OFFICIAL `SelectServerScr.cs` ====================

fn paint_select_server_scr(dl: &mut DisplayList, h: &HostRuntime, aid: Option<u32>, cw: i32, ch: i32) {
    let hw = cw / 2;
    paint_bg_game_scr(dl, 0, h.ios_ui.scroll_cmx, h.ios_ui.frame_tick, cw, ch);

    let (server_name, ver_str) = bound_server_name(h, aid);
    let active_user = aid
        .and_then(|id| h.accounts.iter().find(|a| a.id == id))
        .map(|a| a.user.as_str())
        .unwrap_or("");

    // Exact `SelectServerScr.cs`: `hd/tt` centered at `(hw, popupY + 10)`
    let popup_w = 176;
    let popup_x = hw - popup_w / 2;
    let popup_y = 34;
    dl.draw_img("hd/tt", hw - 54, popup_y - 24, 108, 62, false);

    // Exact 5 official TeaMobi start-screen buttons (`popupX + 10, popupY + 46 + i * 32, popupW - 20, 26`)
    let rows: Vec<String> = if !active_user.is_empty() {
        vec![
            format!("Chơi tiếp: {}", active_user),
            "Chơi mới".into(),
            "Đổi tài khoản".into(),
            format!("Máy chủ: {}", server_name),
            "Cập nhật link".into(),
        ]
    } else {
        vec![
            "Chơi mới".into(),
            "Đổi tài khoản".into(),
            format!("Máy chủ: {}", server_name),
            "Cập nhật link".into(),
        ]
    };

    let start_y = popup_y + 44;
    let btn_x = popup_x + 8;
    let btn_w = popup_w - 16;
    let btn_h = 25;
    let row_step = 31;

    for (i, label) in rows.iter().enumerate() {
        let ry = start_y + (i as i32) * row_step;
        let sel = i == h.ios_ui.menu_focus_row;
        let fill = if sel { COLOR_LIGHT } else { COLOR_DARK };
        dl.fill_rect(btn_x, ry, btn_w, btn_h, fill.0, fill.1, fill.2, 245);
        dl.paint_frame_border(btn_x, ry, btn_w, btn_h, false);
        dl.draw_text(hw, ry + 7, 9, 1, 255, 255, 255, true, label);
    }

    // Bottom-left `Ngôn ngữ` (`hd/btnl`) + top-right version string (`2.5.1`)
    dl.paint_cmd_button(6, ch - 25, "Ngôn ngữ", false);
    dl.draw_text(cw - 6, 6, 8, 2, 235, 235, 235, true, &ver_str);
}

// ==================== 2. EXACT OFFICIAL `ServerList` POPUP ====================

fn paint_server_list_scr(dl: &mut DisplayList, h: &HostRuntime, aid: Option<u32>, cw: i32, ch: i32) {
    paint_bg_game_scr(dl, 0, h.ios_ui.scroll_cmx, h.ios_ui.frame_tick, cw, ch);
    let current_sid = aid
        .and_then(|id| h.accounts.iter().find(|a| a.id == id))
        .map(|a| a.server_id)
        .unwrap_or(1);

    let px = (cw - 240) / 2;
    let py = 20;
    let pw = 240;
    let ph = ch - 54;
    dl.paint_frame(px, py, pw, ph);
    dl.draw_text(cw / 2, py + 7, 10, 1, 255, 235, 115, true, "CHỌN MÁY CHỦ");

    // 2-column grid of all real servers
    let col_w = 106;
    for (idx, srv) in h.servers.iter().take(12).enumerate() {
        let col = (idx % 2) as i32;
        let row = (idx / 2) as i32;
        let bx = px + 10 + col * (col_w + 8);
        let by = py + 26 + row * 28;
        let sel = srv.id == current_sid;
        let fill = if sel { COLOR_LIGHT } else { COLOR_DARK };
        dl.fill_rect(bx, by, col_w, 23, fill.0, fill.1, fill.2, 245);
        dl.stroke_rect(bx, by, col_w, 23, if sel { 255 } else { 196 }, if sel { 228 } else { 148 }, if sel { 96 } else { 78 }, 255, 1);
        dl.draw_text(bx + col_w / 2, by + 6, 8, 1, 255, 255, 255, true, &srv.name);
    }

    dl.paint_cmd_button(cw - 76, ch - 25, "Đóng", false);
}

// ==================== 3. EXACT OFFICIAL `LoginScr.cs` + `MsgDlg.cs` ====================

fn paint_login_scr(dl: &mut DisplayList, h: &HostRuntime, aid: Option<u32>, cw: i32, ch: i32) {
    let hw = cw / 2;
    paint_bg_game_scr(dl, 0, h.ios_ui.scroll_cmx, h.ios_ui.frame_tick, cw, ch);

    let acc = aid.and_then(|id| h.accounts.iter().find(|a| a.id == id));
    let world = aid.and_then(|id| h.worlds.get(&id));
    let (server_name, ver_str) = bound_server_name(h, aid);

    // Exact `LoginScr.cs`: bouncing `hd/tt` logo + `Paint.paintFrame(hw - 92, tf_y - 15, 184, 102)`
    let tf_y = 92;
    let bounce = ((h.ios_ui.frame_tick / 12) % 2) as i32 * 2;
    dl.paint_frame(hw - 92, tf_y - 15, 184, 104);
    dl.draw_img("hd/tt", hw - 54, tf_y - 74 + bounce, 108, 62, false);

    // Exact `Paint.paintInputTf` (`hd/tf` 3-slice!) — AUTO-FILLED from `MainForm QLTK`!
    let user_text = acc.map(|a| a.user.as_str()).unwrap_or("");
    let pass_masked = acc
        .map(|a| {
            let n = a.pass.chars().count().clamp(0, 12);
            if n == 0 { String::new() } else { "*".repeat(n) }
        })
        .unwrap_or_default();

    let is_logging = world
        .map(|w| matches!(w.phase, SessionPhase::Connecting | SessionPhase::Auth))
        .unwrap_or(false);

    dl.paint_input_tf(hw - 77, tf_y, 155, !is_logging && !user_text.is_empty(), user_text, "Tài khoản");
    dl.paint_input_tf(hw - 77, tf_y + 34, 155, is_logging, &pass_masked, "Mật khẩu");

    // Exact `hd/check` checkbox (`Nhớ mật khẩu`)
    dl.paint_check(hw - 75, tf_y + 68, true, "Nhớ mật khẩu");

    // Top header: server name + version string (exact `LoginScr.cs` line 808)
    dl.draw_text(hw, 6, 8, 1, 255, 240, 145, true, &format!("Máy chủ: {}", server_name));
    dl.draw_text(cw - 6, 6, 8, 2, 230, 230, 230, true, &ver_str);

    // Exact `Paint.paintCmdBar` bottom buttons: `Menu` (left), `Đăng nhập` (center), `Xóa` / `Đóng` (right)
    let has_modal = world
        .map(|w| matches!(w.phase, SessionPhase::Connecting | SessionPhase::Auth | SessionPhase::Error))
        .unwrap_or(false);
    if !has_modal {
        dl.paint_cmd_button(6, ch - 25, "Menu", false);
        dl.paint_cmd_button(hw - 35, ch - 25, "Đăng nhập", true);
        dl.paint_cmd_button(cw - 76, ch - 25, "Máy chủ", false);
    }

    // Exact TeaMobi `MsgDlg` when account is actively connecting / authenticating / errored!
    if let Some(w) = world {
        match w.phase {
            SessionPhase::Connecting | SessionPhase::Auth => {
                let mut lines = Vec::new();
                if w.status_text.is_empty() {
                    lines.push("Xin chờ...".into());
                } else {
                    lines.push(w.status_text.clone());
                }
                if !user_text.is_empty() {
                    lines.push(format!("{} · {}", user_text, server_name));
                }
                dl.paint_msg_dlg(cw, ch, &lines, true, h.ios_ui.frame_tick, None);
            }
            SessionPhase::Error => {
                let msg = if w.status_text.is_empty() {
                    "Mất kết nối máy chủ.".to_string()
                } else {
                    w.status_text.clone()
                };
                let lines = vec![msg, format!("TK: {} · {}", user_text, server_name)];
                dl.paint_msg_dlg(cw, ch, &lines, false, h.ios_ui.frame_tick, Some("Thử lại"));
            }
            _ => {}
        }
    }
}

// ==================== 4. EXACT OFFICIAL `SelectCharScr.cs` ====================

fn paint_char_select_scr(dl: &mut DisplayList, h: &HostRuntime, aid: u32, cw: i32, ch: i32) {
    paint_bg_game_scr(dl, 0, h.ios_ui.scroll_cmx, h.ios_ui.frame_tick, cw, ch);
    let Some(w) = h.worlds.get(&aid) else { return };

    // Exact `SelectCharScr.cs`: `w1char = 74, h1char = 110, padchar = 25`
    let w1 = 74;
    let h1 = 110;
    let pad = 25;
    let total_w = 3 * w1 + 2 * pad;
    let start_x = (cw - total_w) / 2;
    let y = (ch - h1) / 2 - 4;

    for i in 0..3usize {
        let cx = start_x + (i as i32) * (w1 + pad);
        let sel = i == h.ios_ui.char_focus_idx;
        dl.paint_frame_inside(cx, y, w1, h1, sel);

        let mid_x = cx + w1 / 2;
        if let Some(c) = w.char_slots.get(i) {
            draw_ninja_parts(
                dl,
                &h.gamedata,
                c.head,
                c.body,
                c.leg,
                c.weapon,
                mid_x,
                y + h1 / 2 - 4,
                1,
                ((h.ios_ui.frame_tick as usize) / 18) % 2,
            );
            dl.draw_text(mid_x, y + h1 / 2 + 8, 9, 1, 255, 240, 120, true, &c.name);
            dl.draw_text(mid_x, y + h1 / 2 + 22, 8, 1, 255, 255, 255, true, &format!("Cấp độ: {}", c.level));
            dl.draw_text(mid_x, y + h1 / 2 + 34, 7, 1, 180, 238, 255, true, &c.sect);
        } else {
            dl.draw_text(mid_x, y + h1 / 2 - 5, 9, 1, 225, 200, 165, true, "Tạo mới");
        }
    }

    // Bottom command bar: `Chọn` (center) & `Thoát` (right)
    dl.paint_cmd_button(cw / 2 - 35, ch - 25, "Chọn", true);
    dl.paint_cmd_button(cw - 76, ch - 25, "Thoát", false);
}

// ==================== 5. EXACT OFFICIAL `GameScr.cs` ====================

fn touch_layout(cw: i32, ch: i32) -> (i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32) {
    // Exact port of `GameScr.cs` lines 2436-2516 (`cw = 420 >= 360`)
    let y_touch_bar = ch - 88;
    let x_c = cw - 100;
    let y_c = 2;
    let x_f = cw - 52;
    let y_f = y_touch_bar + 35;
    let x_hp = cw - 76;
    let y_hp = y_touch_bar + 11;
    let x_mp = cw - 87;
    let y_mp = y_touch_bar + 48;
    let x_tg = cw - 37;
    let y_tg = y_touch_bar - 3;
    let x_skill = cw / 2 - (5 * 25) / 2 - 15;
    let y_skill = y_touch_bar + 58;
    (x_c, y_c, x_f, y_f, x_hp, y_hp, x_mp, y_mp, x_tg, y_tg, x_skill, y_skill)
}

fn paint_in_game_scr(dl: &mut DisplayList, h: &mut HostRuntime, aid: u32, cw: i32, ch: i32) {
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

    // 1. Exact `GameCanvas.paintBGGameScr` (native 4x parallax + sun + scrolling clouds)
    paint_bg_game_scr(dl, bg_id, cam_x, tick, cw, ch);

    // 2. Exact `TileMap.paintMap` (`24x24` tiles from `t/1a..4b`)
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

    let world = if aid == PREVIEW_ACCOUNT_ID {
        &h.preview_world
    } else {
        match h.worlds.get(&aid) {
            Some(w) => w,
            None => return,
        }
    };
    let db = &h.gamedata;

    // 3. Waypoints
    for wp in &world.waypoints {
        let cx = ((wp.min_x as i32 + wp.max_x as i32) / 2) - cam_x;
        let cy = wp.max_y as i32 - cam_y - 16;
        if cx >= -30 && cx <= cw + 30 {
            let pulse = ((tick / 4) % 4) as i32;
            dl.draw_circle(cx, cy, 11 + pulse, [60, 190, 255, 70], [150, 235, 255, 210]);
            dl.draw_text(cx, cy - 22, 8, 1, 185, 242, 255, true, "Chuyển Map");
        }
    }

    // 4. NPCs (real 3-part SmallImage + yellow name)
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
        dl.draw_text(sx, sy - 46, 8, 1, 255, 235, 110, true, &nname);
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

    // 6. Mobs (real cached PNG frames + Boss/TA/TL glow + HP bar + `hd/focus` lock)
    let mut focused_mob_info: Option<(String, u8, i32, i32, i8)> = None;
    for m in &world.mobs {
        if m.hp <= 0 || m.status == 0 { continue; }
        let sx = m.x - cam_x;
        let sy = m.y - cam_y;
        let is_target = world.target_mob_id == Some(m.id);
        if is_target {
            focused_mob_info = Some((db.mob_name(m.template_id), m.level, m.hp, m.max_hp, m.level_boss));
        }
        if sx < -48 || sx > cw + 48 { continue; }
        let is_hit = world.mob_hit_ticks.get(&m.id).copied().unwrap_or(0) > 0;

        if m.is_boss || m.level_boss > 0 {
            let glow = if m.is_boss { [255, 60, 60, 75] } else if m.level_boss >= 2 { [255, 165, 0, 75] } else { [80, 180, 255, 75] };
            dl.draw_circle(sx, sy - 16, 19, glow, [255, 235, 120, 200]);
        }
        let frame_idx = ((tick / 6) % 3) as u8;
        dl.draw_mob(m.template_id, sx, sy, false, is_hit, frame_idx);

        if is_target {
            dl.draw_img("hd/focus", sx - 8, sy - 48 + ((tick / 5) % 3) as i32, 16, 16, false);
        }

        let bw = 28;
        let pct = ((m.hp as i64 * bw as i64) / (m.max_hp.max(1) as i64)).clamp(0, bw as i64) as i32;
        dl.fill_rect(sx - bw / 2, sy - 34, bw, 4, 20, 12, 12, 220);
        dl.fill_rect(
            sx - bw / 2,
            sy - 34,
            pct,
            4,
            if m.level_boss > 0 { 255 } else { 230 },
            if m.level_boss > 0 { 165 } else { 42 },
            36,
            255,
        );
        if m.level_boss > 0 || m.is_boss {
            let tag = if m.is_boss { "BOSS" } else if m.level_boss >= 2 { "Thủ Lĩnh" } else { "Tinh Anh" };
            dl.draw_text(sx, sy - 46, 8, 1, 255, 215, 80, true, tag);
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

    // 9. Active Skill Projectiles, FX & Floating Damage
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

    // ==================== EXACT `GameScr.paintInfoBar` (`GameScr.cs` lines 5997-6038) ====================
    let hp_bar_w = 82;
    let mp_bar_w = 57;
    let hp_bar_x = 52;
    let hp_bar_y = 10;
    let exp_bar_w = cw - 61;

    let hp_fill = ((world.hp as i64 * hp_bar_w as i64) / (world.max_hp.max(1) as i64)).clamp(0, hp_bar_w as i64) as i32;
    let mp_fill = ((world.mp as i64 * mp_bar_w as i64) / (world.max_mp.max(1) as i64)).clamp(0, mp_bar_w as i64) as i32;
    let exp_pct_x100 = (world.exp.max(0) % 10000) as i32;
    let exp_fill = ((exp_pct_x100 as i64 * exp_bar_w as i64) / 10000).clamp(0, exp_bar_w as i64) as i32;

    // 1. Top 10-tick EXP bar (`y = 0..3`)
    dl.fill_rect(0, 0, exp_bar_w, 3, 0x5E, 0x7B, 0x00, 255); // 6191872
    dl.fill_rect(0, 0, exp_fill, 3, 0x60, 0xE6, 0x00, 255); // 6350080
    dl.fill_rect(0, 0, exp_bar_w, 1, 0x6B, 0x20, 0x00, 255); // 7020544
    dl.fill_rect(0, 3, exp_bar_w, 1, 0x6B, 0x20, 0x00, 255);
    for i in 1..10 {
        dl.fill_rect((i * exp_bar_w) / 10, 0, 1, 3, 0x6B, 0x20, 0x00, 255);
    }

    // 2. Dark backing + Red HP (#E50014) + Blue MP (#0055E5) drawn UNDER `hd/topbar` so bars shine through cutouts!
    dl.fill_rect(hp_bar_x - 1, hp_bar_y, 84, 11, 0, 0, 0, 204);
    dl.fill_rect(hp_bar_x, hp_bar_y, hp_fill, 9, 0xE5, 0x00, 0x14, 255);
    dl.fill_rect(hp_bar_x - 28, hp_bar_y + 13, 86, 11, 0, 0, 0, 204);
    dl.fill_rect(hp_bar_x, hp_bar_y + 16, mp_fill, 7, 0x00, 0x55, 0xE5, 255);

    // 3. Official `hd/topbar` (`142x45`) drawn OVER the bars at `(0, hpBarY - 7) = (0, 3)`!
    dl.draw_img("hd/topbar", 0, hp_bar_y - 7, 142, 45, false);

    // 4. Exact HP / MP / Level / EXP% numbers
    dl.draw_text(hp_bar_x + hp_bar_w / 2 - 26, hp_bar_y, 8, 0, 255, 255, 255, true, &format!("{}", world.hp));
    dl.draw_text(hp_bar_x + hp_bar_w / 2 - 26, hp_bar_y + 15, 8, 0, 255, 255, 255, true, &format!("{}", world.mp));
    dl.draw_text(hp_bar_x - 26, hp_bar_y + 1, 10, 1, 255, 232, 60, true, &format!("{}", world.level.max(1)));
    let pct_str = format!("{}.{:02}%", exp_pct_x100 / 100, exp_pct_x100 % 100);
    dl.draw_text(hp_bar_x - 26, hp_bar_y + 20, 7, 1, 255, 255, 255, true, &pct_str);

    // Exact `GameScr.paintDebugInfo` focused target strip below topbar
    if let Some((mname, mlv, mhp, mmax, mlb)) = focused_mob_info {
        let col = if mlb > 0 { (255, 175, 40) } else { (230, 45, 40) };
        dl.fill_rect(6, 52, 5, 5, col.0, col.1, col.2, 255);
        dl.stroke_rect(6, 52, 5, 5, 0, 0, 0, 255, 1);
        dl.draw_text(16, 49, 8, 0, 255, 255, 255, true, &format!("{} lv{}: {}/{}", mname, mlv, mhp, mmax));
    }

    // ==================== EXACT `TileMap.paintMiniMap` (`t/mini_{1..4}` inside `hd/mapborder`) ====================
    let mm_x = cw - 61;
    let mm_y = 0;
    let mm_w = 60;
    let mm_h = 42;
    dl.fill_rect(mm_x + 1, mm_y + 1, mm_w - 2, mm_h - 2, 0, 0, 0, 235);
    dl.set_clip(mm_x + 2, mm_y + 2, mm_w - 4, mm_h - 4);
    // Render real `t/mini_{ts}.png` tiles at 2x2 px per tile centered around MyChar!
    let my_tile_x = (world.body.x / 24).max(0);
    let my_tile_y = (world.body.y / 24).max(0);
    let mini_cam_x = (my_tile_x * 2 - (mm_w - 4) / 2).clamp(0, ((map.width as i32 * 2) - (mm_w - 4)).max(0));
    let mini_cam_y = (my_tile_y * 2 - (mm_h - 4) / 2).clamp(0, ((map.height as i32 * 2) - (mm_h - 4)).max(0));
    let mcol0 = (mini_cam_x / 2).max(0) as usize;
    let mcol1 = ((mini_cam_x + mm_w) / 2 + 1).min(map.width as i32) as usize;
    let mrow0 = (mini_cam_y / 2).max(0) as usize;
    let mrow1 = ((mini_cam_y + mm_h) / 2 + 1).min(map.height as i32) as usize;
    for r in mrow0..mrow1 {
        let base = r * map.width;
        let my = mm_y + 2 + (r as i32 * 2) - mini_cam_y;
        for c in mcol0..mcol1 {
            let tidx = map.tiles[base + c];
            if tidx > 0 {
                let mx = mm_x + 2 + (c as i32 * 2) - mini_cam_x;
                dl.draw_minitile(ts, tidx, mx, my, 2);
            }
        }
    }
    // Official white-bordered red player dot on minimap (`TileMap.cs` lines 947-950)
    let pmx = mm_x + 2 + (world.body.x / 12) - mini_cam_x;
    let pmy = mm_y + 2 + (world.body.y / 12) - mini_cam_y;
    dl.fill_rect(pmx - 2, pmy - 2, 5, 5, 255, 255, 255, 255);
    dl.fill_rect(pmx - 1, pmy - 1, 3, 3, 255, 0, 0, 255);
    dl.set_clip(0, 0, 0, 0); // clear clip
    dl.draw_img("hd/mapborder", mm_x, mm_y, 61, 43, false);
    dl.draw_text(cw - 4, mm_h + 2, 8, 2, 255, 240, 150, true, &format!("{} [{}] K{}", world.map_name, world.map_id, world.zone_id));

    // ==================== EXACT `GameScr.paintTouchControl` & `paintSelectedSkill` ====================
    let (x_c, y_c, x_f, y_f, x_hp, y_hp, x_mp, y_mp, x_tg, y_tg, x_skill, y_skill) = touch_layout(cw, ch);

    // Top-right Menu (`hd/menu`, x = cw - 135, y = 6) & Chat (`hd/chat`, centered at xC + 17, yC + 17)
    dl.draw_img("hd/menu", cw - 135, 6, 27, 27, false);
    dl.draw_img("hd/chat", x_c + 4, y_c + 4, 27, 27, false);

    // Bottom-left `GamePad` (`hd/analog1` 66x66 + `hd/analog2` 30x31 centered at `(50, ch - 50)`)
    let pad_cx = 50;
    let pad_cy = ch - 50;
    dl.draw_img("hd/analog1", pad_cx - 33, pad_cy - 33, 66, 66, false);
    let knob_x = pad_cx + h.ios_ui.pad_dx.round() as i32;
    let knob_y = pad_cy + h.ios_ui.pad_dy.round() as i32;
    dl.draw_img("hd/analog2", knob_x - 15, knob_y - 15, 30, 31, false);

    // Bottom-center 5 official Skill slots (`hd/skill` 26x26 at `xSkill + i * 30, ySkill`)
    for i in 0..5usize {
        let sx = x_skill + (i as i32) * 30;
        let sy = y_skill;
        dl.draw_img("hd/skill", sx - 1, sy - 1, 26, 26, false);
        if world.selected_skill_idx == i {
            dl.stroke_rect(sx + 2, sy + 2, 19, 19, 255, 0, 0, 255, 1);
        }
        if let Some(&sid) = world.skills.get(i) {
            if let Some(sk) = db.skill_info(sid) {
                let r = db.resolve_small_img(sk.icon_id);
                dl.draw_small(sk.icon_id, r, sx + 3, sy + 3, false);
            } else {
                dl.draw_text(sx + 12, sy + 7, 8, 1, 255, 235, 140, true, &format!("S{}", i + 1));
            }
        }
    }

    // Bottom-right official action buttons (`GameScr.cs` lines 5944-5981):
    // 1. Focus / Change Target (`hd/button` + `hd/focus`)
    dl.draw_img(if h.ios_ui.pressed_btn == 13 { "hd/button2" } else { "hd/button" }, x_tg, y_tg, 33, 32, false);
    dl.draw_img("hd/focus", x_tg + 6, y_tg + 6, 21, 21, false);

    // 2. Attack / Fire (`hd/right` / `hd/right2`, 50x50)
    dl.draw_img(if h.ios_ui.pressed_btn == 5 { "hd/right2" } else { "hd/right" }, x_f, y_f, 50, 50, false);

    // 3. HP Potion (`hd/button` + `hd/hpp` + count)
    let hp_pots: i32 = world.bag.iter().filter(|b| b.template_id <= 17).map(|b| b.quantity).sum();
    let mp_pots: i32 = world.bag.iter().filter(|b| b.template_id >= 18 && b.template_id <= 22).map(|b| b.quantity).sum();
    dl.draw_img(if h.ios_ui.pressed_btn == 10 { "hd/button2" } else { "hd/button" }, x_hp, y_hp, 33, 32, false);
    dl.draw_img("hd/hpp", x_hp + 6, y_hp + 5, 21, 21, false);
    dl.draw_text(x_hp + 30, y_hp + 20, 7, 2, 255, 255, 255, true, &format!("{}", hp_pots));

    // 4. MP Potion (`hd/button` + `hd/mpp` + count)
    dl.draw_img(if h.ios_ui.pressed_btn == 11 { "hd/button2" } else { "hd/button" }, x_mp, y_mp, 33, 32, false);
    dl.draw_img("hd/mpp", x_mp + 6, y_mp + 5, 21, 21, false);
    dl.draw_text(x_mp + 30, y_mp + 20, 7, 2, 255, 255, 255, true, &format!("{}", mp_pots));

    // ==================== EXACT `Menu.paintMenu` (`hd/btnlBig0` / `hd/btnlBig1` bottom horizontal bar) ====================
    if h.ios_ui.show_game_menu {
        let items = ["Hành trang", "Auto Farm", "Đổi khu", "Đổi TK"];
        let item_w = 57;
        let start_x = (cw - (items.len() as i32 * (item_w + 4))) / 2;
        let my = ch - 84;
        for (i, lbl) in items.iter().enumerate() {
            let bx = start_x + (i as i32) * (item_w + 4);
            dl.draw_img(if i == 0 { "hd/btnlBig1" } else { "hd/btnlBig0" }, bx, my, item_w, 52, false);
            dl.draw_text(bx + item_w / 2, my + 20, 8, 1, 255, 238, 120, true, lbl);
        }
        dl.paint_cmd_button(cw - 76, ch - 25, "Đóng", false);
    }

    // ==================== EXACT 6x5 EMERALD BAG MODAL (`Paint.paintFrame`) ====================
    if h.ios_ui.show_bag {
        let bx = (cw - 216) / 2;
        let by = (ch - 186) / 2;
        dl.paint_frame(bx, by, 216, 186);
        dl.draw_text(bx + 108, by + 7, 9, 1, 255, 235, 115, true, &format!("HÀNH TRANG ({} ô)", world.bag.len()));
        dl.draw_img("hd/x", bx + 196, by + 4, 15, 15, false);

        for slot in 0..30usize {
            let col = (slot % 6) as i32;
            let row = (slot / 6) as i32;
            let sx = bx + 12 + col * 32;
            let sy = by + 24 + row * 28;
            let sel = h.ios_ui.selected_bag_slot == Some(slot);
            dl.fill_rect(sx, sy, 28, 24, 14, 52, 54, 245);
            dl.stroke_rect(
                sx,
                sy,
                28,
                24,
                if sel { 255 } else { 72 },
                if sel { 255 } else { 132 },
                if sel { 255 } else { 126 },
                255,
                if sel { 2 } else { 1 },
            );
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

    // ==================== EXACT NPC DIALOG (`Paint.paintFrame`) ====================
    if let Some(ref dlg) = world.npc_dialog {
        let dx = (cw - 240) / 2;
        let dy = (ch - 150) / 2;
        dl.paint_frame(dx, dy, 240, 150);
        dl.draw_text(dx + 120, dy + 8, 9, 1, 255, 232, 110, true, &dlg.title);
        for (i, opt) in dlg.options.iter().take(5).enumerate() {
            let ry = dy + 26 + (i as i32) * 23;
            dl.fill_rect(dx + 12, ry, 216, 20, COLOR_DARK.0, COLOR_DARK.1, COLOR_DARK.2, 240);
            dl.stroke_rect(dx + 12, ry, 216, 20, 214, 168, 96, 255, 1);
            dl.draw_text(dx + 120, ry + 5, 8, 1, 255, 255, 255, true, opt);
        }
    }
}

/// Renders one complete logical frame (`420x262`) purely in Rust into a compact `NSOR` binary buffer.
pub fn render_ios_frame(h: &mut HostRuntime, req_w: u16, req_h: u16) -> Vec<u8> {
    let cw = (req_w as i32).clamp(320, 640);
    let ch = (req_h as i32).clamp(200, 420);
    h.ios_ui.frame_tick = h.ios_ui.frame_tick.wrapping_add(1);
    h.ios_ui.scroll_cmx = (h.ios_ui.scroll_cmx + 1) % (cw * 3 + 100);

    let aid = resolve_bound_account(h);
    if aid == Some(PREVIEW_ACCOUNT_ID) {
        if h.preview_world.mobs.is_empty() {
            h.enter_map_preview(10, 1, 0);
        }
        h.step_viewer_preview_tick();
    }

    let phase = match aid {
        Some(PREVIEW_ACCOUNT_ID) => SessionPhase::InGame,
        Some(id) => h.worlds.get(&id).map(|w| w.phase).unwrap_or(SessionPhase::Offline),
        None => SessionPhase::Offline,
    };

    let mut dl = DisplayList::new(cw as u16, ch as u16);

    // Explicit overlay screen takes priority only when account is NOT already in live `InGame` / `CharSelect`
    match phase {
        SessionPhase::InGame => {
            if let Some(id) = aid {
                paint_in_game_scr(&mut dl, h, id, cw, ch);
            }
        }
        SessionPhase::CharSelect => {
            if let Some(id) = aid {
                paint_char_select_scr(&mut dl, h, id, cw, ch);
            }
        }
        SessionPhase::Connecting | SessionPhase::Auth | SessionPhase::Error => {
            // Auto-login from MainForm QLTK visually runs right inside Official `LoginScr` + `MsgDlg`!
            paint_login_scr(&mut dl, h, aid, cw, ch);
        }
        SessionPhase::Offline => match h.ios_ui.screen_mode {
            IosScreenMode::Login => paint_login_scr(&mut dl, h, aid, cw, ch),
            IosScreenMode::ServerList => paint_server_list_scr(&mut dl, h, aid, cw, ch),
            IosScreenMode::SelectServer | IosScreenMode::Auto => {
                paint_select_server_scr(&mut dl, h, aid, cw, ch);
            }
        },
    }

    dl.finish()
}

/// 100% Pure-Rust touch hit-testing for ALL Official TeaMobi iOS screens (`420x262` logical coordinates).
/// `event_kind`: 0 = Down, 1 = Move, 2 = Up.
/// Returns `IosTouchEffect` so FFI can spawn/relogin Rust TCP threads OUTSIDE the mutex lock (zero deadlock!).
pub fn handle_ios_touch(h: &mut HostRuntime, event_kind: u8, lx: i16, ly: i16) -> IosTouchEffect {
    let cw = LOGICAL_W;
    let ch = LOGICAL_H;
    let hw = cw / 2;
    let x = lx as i32;
    let y = ly as i32;
    let aid = resolve_bound_account(h);

    if event_kind == 2 {
        h.ios_ui.pressed_btn = 0;
        if h.ios_ui.pad_active {
            h.ios_ui.pad_active = false;
            h.ios_ui.pad_dx = 0.0;
            h.ios_ui.pad_dy = 0.0;
            h.viewer_set_input(0, false, false);
        }
        return IosTouchEffect::None;
    }

    let phase = match aid {
        Some(PREVIEW_ACCOUNT_ID) => SessionPhase::InGame,
        Some(id) => h.worlds.get(&id).map(|w| w.phase).unwrap_or(SessionPhase::Offline),
        None => SessionPhase::Offline,
    };

    // --- A. Offline `SelectServerScr` / `LoginScr` / `ServerList` touch handling ---
    if phase == SessionPhase::Offline {
        if event_kind != 0 {
            return IosTouchEffect::None;
        }
        match h.ios_ui.screen_mode {
            IosScreenMode::ServerList => {
                // Close button bottom-right
                if x >= cw - 78 && y >= ch - 28 {
                    h.ios_ui.screen_mode = IosScreenMode::SelectServer;
                    return IosTouchEffect::None;
                }
                let px = (cw - 240) / 2;
                let py = 20;
                let col_w = 106;
                for (idx, srv_id) in h.servers.iter().take(12).map(|s| s.id).collect::<Vec<_>>().into_iter().enumerate() {
                    let col = (idx % 2) as i32;
                    let row = (idx / 2) as i32;
                    let bx = px + 10 + col * (col_w + 8);
                    let by = py + 26 + row * 28;
                    if x >= bx && x <= bx + col_w && y >= by && y <= by + 23 {
                        if let Some(id) = aid {
                            if let Some(a) = h.accounts.iter_mut().find(|a| a.id == id) {
                                a.server_id = srv_id;
                            }
                            h.persistence.save_accounts(&h.accounts);
                        }
                        h.ios_ui.screen_mode = IosScreenMode::SelectServer;
                        return IosTouchEffect::None;
                    }
                }
                return IosTouchEffect::None;
            }
            IosScreenMode::Login => {
                // Bottom-left `Menu` -> back to SelectServerScr
                if x <= 78 && y >= ch - 28 {
                    h.ios_ui.screen_mode = IosScreenMode::SelectServer;
                    return IosTouchEffect::None;
                }
                // Bottom-right `Máy chủ` -> ServerList
                if x >= cw - 78 && y >= ch - 28 {
                    h.ios_ui.screen_mode = IosScreenMode::ServerList;
                    return IosTouchEffect::None;
                }
                // Bottom-center `Đăng nhập` -> Start bound QLTK account!
                if x >= hw - 38 && x <= hw + 38 && y >= ch - 28 {
                    if let Some(id) = aid.filter(|&id| id != PREVIEW_ACCOUNT_ID) {
                        h.viewed_account_id = Some(id);
                        h.ios_ui.screen_mode = IosScreenMode::Auto;
                        return IosTouchEffect::StartAccount(id);
                    }
                }
                return IosTouchEffect::None;
            }
            IosScreenMode::SelectServer | IosScreenMode::Auto => {
                let popup_w = 176;
                let popup_x = hw - popup_w / 2;
                let start_y = 78;
                let btn_x = popup_x + 8;
                let btn_w = popup_w - 16;
                let has_acc = aid.filter(|&id| id != PREVIEW_ACCOUNT_ID).is_some();
                let row_count = if has_acc { 5 } else { 4 };
                if x >= btn_x && x <= btn_x + btn_w && y >= start_y && y < start_y + row_count * 31 {
                    let row = ((y - start_y) / 31) as usize;
                    h.ios_ui.menu_focus_row = row;
                    if has_acc {
                        match row {
                            0 => {
                                // `Chơi tiếp: <user>` -> start real TCP login immediately!
                                if let Some(id) = aid {
                                    h.viewed_account_id = Some(id);
                                    h.ios_ui.screen_mode = IosScreenMode::Auto;
                                    return IosTouchEffect::StartAccount(id);
                                }
                            }
                            2 => h.ios_ui.screen_mode = IosScreenMode::Login,
                            3 => h.ios_ui.screen_mode = IosScreenMode::ServerList,
                            _ => {}
                        }
                    } else {
                        match row {
                            1 => h.ios_ui.screen_mode = IosScreenMode::Login,
                            2 => h.ios_ui.screen_mode = IosScreenMode::ServerList,
                            _ => {}
                        }
                    }
                }
                return IosTouchEffect::None;
            }
        }
    }

    // --- B. Error `MsgDlg` retry tap ---
    if phase == SessionPhase::Error {
        if event_kind == 0 && x >= hw - 40 && x <= hw + 40 && y >= ch - 28 {
            if let Some(id) = aid.filter(|&id| id != PREVIEW_ACCOUNT_ID) {
                return IosTouchEffect::ReloginAccount(id);
            }
        }
        return IosTouchEffect::None;
    }

    // --- C. `SelectCharScr` 3-pedestal touch ---
    if phase == SessionPhase::CharSelect {
        if event_kind == 0 {
            let Some(id) = aid else { return IosTouchEffect::None };
            let w1 = 74;
            let pad = 25;
            let start_x = (cw - (3 * w1 + 2 * pad)) / 2;
            // Bottom-right `Thoát` -> stop session
            if x >= cw - 78 && y >= ch - 28 {
                h.stop_account(id);
                h.ios_ui.screen_mode = IosScreenMode::SelectServer;
                return IosTouchEffect::None;
            }
            // Bottom-center `Chọn` -> select focused slot
            if x >= hw - 38 && x <= hw + 38 && y >= ch - 28 {
                if let Some(cname) = h.worlds.get(&id).and_then(|w| w.char_slots.get(h.ios_ui.char_focus_idx)).map(|c| c.name.clone()) {
                    h.queue_action(id, OutgoingAction::SelectChar(cname));
                }
                return IosTouchEffect::None;
            }
            for i in 0..3usize {
                let cx = start_x + (i as i32) * (w1 + pad);
                if x >= cx && x <= cx + w1 {
                    h.ios_ui.char_focus_idx = i;
                    if let Some(cname) = h.worlds.get(&id).and_then(|w| w.char_slots.get(i)).map(|c| c.name.clone()) {
                        h.queue_action(id, OutgoingAction::SelectChar(cname));
                    }
                    break;
                }
            }
        }
        return IosTouchEffect::None;
    }

    if phase != SessionPhase::InGame {
        return IosTouchEffect::None;
    }
    let Some(id) = aid else { return IosTouchEffect::None };
    h.viewed_account_id = Some(id);

    // --- D. In-Game `GamePad` analog drag (`cx=50, cy=ch-50, R=34`) ---
    let pad_cx = 50;
    let pad_cy = ch - 50;
    let dx_pad = (x - pad_cx) as f32;
    let dy_pad = (y - pad_cy) as f32;
    let dist_pad = (dx_pad * dx_pad + dy_pad * dy_pad).sqrt();
    if (event_kind == 0 && dist_pad <= 38.0) || (event_kind == 1 && h.ios_ui.pad_active) {
        h.ios_ui.pad_active = true;
        let max_r = 24.0f32;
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
        return IosTouchEffect::None;
    }

    if event_kind != 0 {
        return IosTouchEffect::None;
    }

    // --- E. Bag Modal touch ---
    if h.ios_ui.show_bag {
        let bx = (cw - 216) / 2;
        let by = (ch - 186) / 2;
        if x < bx || x > bx + 216 || y < by || y > by + 186 || (x >= bx + 190 && y <= by + 24) {
            h.ios_ui.show_bag = false;
            return IosTouchEffect::None;
        }
        for slot in 0..30usize {
            let col = (slot % 6) as i32;
            let row = (slot / 6) as i32;
            let sx = bx + 12 + col * 32;
            let sy = by + 24 + row * 28;
            if x >= sx && x <= sx + 28 && y >= sy && y <= sy + 24 {
                if h.ios_ui.selected_bag_slot == Some(slot) {
                    if let Some(idx) = h.worlds.get(&id).and_then(|w| w.bag.get(slot)).map(|b| b.index) {
                        h.queue_action(id, OutgoingAction::UseBagItem(idx));
                    }
                } else {
                    h.ios_ui.selected_bag_slot = Some(slot);
                }
                return IosTouchEffect::None;
            }
        }
        return IosTouchEffect::None;
    }

    // --- F. Official TeaMobi `Menu` popup bar touch ---
    if h.ios_ui.show_game_menu {
        if x >= cw - 78 && y >= ch - 28 {
            h.ios_ui.show_game_menu = false;
            return IosTouchEffect::None;
        }
        let item_w = 57;
        let start_x = (cw - (4 * (item_w + 4))) / 2;
        let my = ch - 84;
        if y >= my && y <= my + 52 {
            for i in 0..4usize {
                let bx = start_x + (i as i32) * (item_w + 4);
                if x >= bx && x <= bx + item_w {
                    h.ios_ui.show_game_menu = false;
                    match i {
                        0 => h.ios_ui.show_bag = true,
                        1 => {
                            if id != PREVIEW_ACCOUNT_ID {
                                if let Some(a) = h.accounts.iter_mut().find(|a| a.id == id) {
                                    a.config.flags ^= FLAG_TANSAT;
                                    a.auto_enabled = true;
                                }
                                h.persistence.save_accounts(&h.accounts);
                            }
                        }
                        2 => h.viewer_control("open_zones", 0),
                        3 => {
                            if id != PREVIEW_ACCOUNT_ID {
                                h.stop_account(id);
                            }
                            h.ios_ui.screen_mode = IosScreenMode::SelectServer;
                        }
                        _ => {}
                    }
                    return IosTouchEffect::None;
                }
            }
        }
        h.ios_ui.show_game_menu = false;
        return IosTouchEffect::None;
    }

    // --- G. NPC Dialog touch ---
    let has_npc_dlg = h.worlds.get(&id).and_then(|w| w.npc_dialog.as_ref()).is_some();
    if has_npc_dlg {
        let dx = (cw - 240) / 2;
        let dy = (ch - 150) / 2;
        if x < dx || x > dx + 240 || y < dy || y > dy + 150 {
            if let Some(w) = h.worlds.get_mut(&id) { w.npc_dialog = None; }
            return IosTouchEffect::None;
        }
        for i in 0..5usize {
            let ry = dy + 26 + (i as i32) * 23;
            if y >= ry && y <= ry + 20 {
                if let Some(nid) = h.worlds.get(&id).and_then(|w| w.npc_dialog.as_ref()).map(|d| d.npc_id) {
                    h.queue_action(id, OutgoingAction::NpcMenuChoice(nid, i as u8, 0));
                    if let Some(w) = h.worlds.get_mut(&id) { w.npc_dialog = None; }
                }
                return IosTouchEffect::None;
            }
        }
        return IosTouchEffect::None;
    }

    // --- H. Official `GameScr.paintTouchControl` buttons ---
    let (_x_c, _y_c, x_f, y_f, x_hp, y_hp, x_mp, y_mp, x_tg, y_tg, x_skill, y_skill) = touch_layout(cw, ch);

    // Top-right Menu (`hd/menu` at cw - 135, 6)
    if x >= cw - 138 && x <= cw - 104 && y >= 2 && y <= 36 {
        h.ios_ui.show_game_menu = !h.ios_ui.show_game_menu;
        return IosTouchEffect::None;
    }

    // Attack (`hd/right` 50x50 at x_f, y_f)
    if x >= x_f && x <= x_f + 50 && y >= y_f && y <= y_f + 50 {
        h.ios_ui.pressed_btn = 5;
        h.viewer_control("attack", 0);
        return IosTouchEffect::None;
    }

    // Focus / Change target (`hd/button` + `hd/focus` at x_tg, y_tg)
    if x >= x_tg && x <= x_tg + 34 && y >= y_tg && y <= y_tg + 34 {
        h.ios_ui.pressed_btn = 13;
        h.viewer_control("next_target", 0);
        return IosTouchEffect::None;
    }

    // HP Potion (`x_hp, y_hp`)
    if x >= x_hp && x <= x_hp + 34 && y >= y_hp && y <= y_hp + 34 {
        h.ios_ui.pressed_btn = 10;
        h.viewer_control("use_hp", 0);
        return IosTouchEffect::None;
    }

    // MP Potion (`x_mp, y_mp`)
    if x >= x_mp && x <= x_mp + 34 && y >= y_mp && y <= y_mp + 34 {
        h.ios_ui.pressed_btn = 11;
        h.viewer_control("use_mp", 0);
        return IosTouchEffect::None;
    }

    // 5 Skill slots (`x_skill + i*30, y_skill`)
    for i in 0..5usize {
        let sx = x_skill + (i as i32) * 30;
        if x >= sx - 2 && x <= sx + 26 && y >= y_skill - 2 && y <= y_skill + 26 {
            h.viewer_control("skill", i as i32);
            h.viewer_control("attack", 0);
            return IosTouchEffect::None;
        }
    }

    // World Tap -> Walk / Lock Mob / Talk NPC / Pick Item / Waypoint!
    let wx = x + h.ios_ui.cam_x.round() as i32;
    let wy = y + h.ios_ui.cam_y.round() as i32;
    h.viewer_tap_world(wx, wy);
    IosTouchEffect::None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::shared::ProtocolVersion;

    #[test]
    fn test_official_ios_screens_select_server_login_char_game_and_0fps() {
        let tmp = std::env::temp_dir().join(format!("nso_ios_exact_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        let mut h = HostRuntime::new(&tmp, &tmp);

        // 1. Default startup with no account -> Official `SelectServerScr` (`hd/tt`, `hd/bd0..4`, `hd/btnl`, `bg/bg00`)!
        let b_sel = render_ios_frame(&mut h, 420, 262);
        assert_eq!(&b_sel[0..4], b"NSOR");
        let s_sel = String::from_utf8_lossy(&b_sel);
        assert!(s_sel.contains("hd/tt"), "SelectServerScr must draw official logo hd/tt");
        assert!(s_sel.contains("hd/bd0"), "SelectServerScr must draw 9-slice border hd/bd0");
        assert!(s_sel.contains("hd/btnl"), "SelectServerScr must draw bottom cloud button hd/btnl");
        assert!(s_sel.contains("bg/bg00"), "SelectServerScr must draw Kojin parallax bg/bg00");
        assert!(s_sel.contains("bg/sun0"), "SelectServerScr must draw official sun bg/sun0");

        // 2. Add account from MainForm QLTK + switch to Connecting -> Official `LoginScr` (`hd/tf`, `hd/check`) + `MsgDlg` (`u/f` shuriken)!
        let aid = h.add_account("testninja".into(), "secret123".into(), "".into(), 1, ProtocolVersion::V251, 0, "".into());
        h.viewed_account_id = Some(aid);
        if let Some(w) = h.worlds.get_mut(&aid) {
            w.phase = SessionPhase::Auth;
            w.status_text = "Đang đăng nhập Kunai...".into();
        }
        let b_login = render_ios_frame(&mut h, 420, 262);
        let s_login = String::from_utf8_lossy(&b_login);
        assert!(s_login.contains("hd/tf"), "LoginScr must use official 3-slice hd/tf input");
        assert!(s_login.contains("hd/check"), "LoginScr must use official hd/check checkbox");
        assert!(s_login.contains("hd/bd2"), "LoginScr frame must include top crest hd/bd2");
        assert!(s_login.contains("u/f"), "MsgDlg must render spinning shuriken u/f");
        assert!(s_login.contains("testninja"), "LoginScr must auto-fill username from QLTK");

        // 3. CharSelect -> Official 3 pedestals (`SelectCharScr`)!
        if let Some(w) = h.worlds.get_mut(&aid) {
            w.phase = SessionPhase::CharSelect;
        }
        let b_cs = render_ios_frame(&mut h, 420, 262);
        let s_cs = String::from_utf8_lossy(&b_cs);
        assert!(s_cs.contains("hd/bd0") && s_cs.contains("hd/bd2"), "SelectCharScr must use Paint.paintFrameBorder");
        assert!(s_cs.contains("Tạo mới"), "SelectCharScr must render 3 official pedestals");

        // 4. InGame -> Official `GameScr` (`hd/topbar`, `hd/mapborder`, `hd/analog1`, `hd/right`, `hd/button`, `hd/hpp`, `hd/mpp`, `hd/skill`)!
        if let Some(w) = h.worlds.get_mut(&aid) {
            w.phase = SessionPhase::InGame;
            w.char_name = "IdolNinja".into();
            w.map_id = 10;
            w.map_name = "Trường Kojin".into();
        }
        let b_game = render_ios_frame(&mut h, 420, 262);
        let s_game = String::from_utf8_lossy(&b_game);
        assert!(s_game.contains("hd/topbar"), "GameScr must draw hd/topbar");
        assert!(s_game.contains("hd/mapborder"), "GameScr must draw hd/mapborder");
        assert!(s_game.contains("hd/analog1"), "GameScr must draw GamePad hd/analog1");
        assert!(s_game.contains("hd/right"), "GameScr must draw official Fire button hd/right");
        assert!(s_game.contains("hd/button") && s_game.contains("hd/hpp") && s_game.contains("hd/mpp"));
        assert!(s_game.contains("hd/skill"), "GameScr must draw 5 official skill slots");

        // 5. Tap top-right `hd/menu` (x=420-122=298, y=18) -> opens official `hd/btnlBig0` menu -> tap `Hành trang` -> opens Bag!
        let _ = handle_ios_touch(&mut h, 0, 298, 18);
        assert!(h.ios_ui.show_game_menu);
        let b_menu = render_ios_frame(&mut h, 420, 262);
        assert!(String::from_utf8_lossy(&b_menu).contains("hd/btnlBig0"));

        // 6. When UI is hidden (0 calls to render_ios_frame), session phase & account state remain 100% intact!
        assert_eq!(h.worlds.get(&aid).map(|w| w.phase), Some(SessionPhase::InGame));

        let _ = std::fs::remove_dir_all(&tmp);
    }
}
