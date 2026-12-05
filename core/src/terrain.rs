//! Authentic NSO 24x24 TileMap loader, 5-tileset collision bitmasks (Class_cs.java),
//! and gravity/wall/ledge character physics.

use std::collections::HashMap;
use std::fs;
use std::path::Path;

pub const TILE_SIZE: i32 = 24;

// Exact tile collision bitmask constants decoded from Class_cs.java!
pub const T_EMPTY: u32 = 0;
pub const T_TOP: u32 = 2;
pub const T_LEFT: u32 = 4;
pub const T_RIGHT: u32 = 8;
pub const T_TREE: u32 = 16;
pub const T_WATERFALL: u32 = 32;
pub const T_WATERFLOW: u32 = 64;
pub const T_TOPFALL: u32 = 128;
pub const T_OUTSIDE: u32 = 256;
pub const T_BRIDGE: u32 = 1024;
pub const T_UNDERGROUND: u32 = 2048;
pub const T_SOLIDGROUND: u32 = 4096;
pub const T_BOTTOM: u32 = 8192;

#[derive(Debug, Clone)]
pub struct TileMap {
    pub map_id: u16,
    pub tile_id: u8,
    pub name: String,
    pub width: usize,
    pub height: usize,
    pub tiles: Vec<u8>,
    pub types: Vec<u32>,
}

impl TileMap {
    pub fn from_bytes(map_id: u16, tile_id: u8, name: impl Into<String>, bytes: &[u8]) -> Option<Self> {
        if bytes.len() < 3 {
            return None;
        }
        let width = bytes[0] as usize;
        let height = bytes[1] as usize;
        if width == 0 || height == 0 || bytes.len() < 2 + width * height {
            return None;
        }
        let tiles = bytes[2..2 + width * height].to_vec();
        let types = build_collision_types(&tiles, width, height, tile_id);
        Some(Self {
            map_id,
            tile_id,
            name: name.into(),
            width,
            height,
            tiles,
            types,
        })
    }

    pub fn px_width(&self) -> i32 {
        (self.width as i32) * TILE_SIZE
    }

    pub fn px_height(&self) -> i32 {
        (self.height as i32) * TILE_SIZE
    }

    #[inline]
    pub fn tile_type_at(&self, col: i32, row: i32) -> u32 {
        if col < 0 || row < 0 || col >= self.width as i32 || row >= self.height as i32 {
            return T_SOLIDGROUND | T_LEFT | T_RIGHT;
        }
        self.types[(row as usize) * self.width + (col as usize)]
    }

    /// Exact equivalent of Class_cs.java line 278: `tileTypeAt(px, py, mask)`.
    #[inline]
    pub fn tile_type_at_pixel(&self, px: i32, py: i32, mask: u32) -> bool {
        let col = px.div_euclid(TILE_SIZE);
        let row = py.div_euclid(TILE_SIZE);
        (self.tile_type_at(col, row) & mask) == mask
    }

    /// Find the topmost walkable surface Y (in pixels) at or below `start_y` for column `px`.
    pub fn find_ground_y(&self, px: i32, start_y: i32) -> i32 {
        let col = (px / TILE_SIZE).clamp(0, (self.width as i32) - 1);
        let start_row = (start_y / TILE_SIZE).clamp(0, (self.height as i32) - 1);
        for row in start_row..(self.height as i32) {
            let flags = self.tile_type_at(col, row);
            if (flags & (T_TOP | T_BRIDGE)) != 0 {
                return row * TILE_SIZE;
            }
        }
        self.find_street_spawn_y(px)
    }

    pub fn default_spawn_x(&self) -> i32 {
        match self.map_id {
            10 => 360,
            22 => 440,
            27 => 540,
            1 => 340,
            _ => (self.px_width() / 3).clamp(72, self.px_width() - 72),
        }
    }

    /// Find the main village/map street ground surface (lowest walkable T_TOP/T_BRIDGE
    /// above the bottom border, avoiding rooftops and underwater seabeds when spawning accounts).
    pub fn find_street_spawn_y(&self, px: i32) -> i32 {
        let col = (px / TILE_SIZE).clamp(0, (self.width as i32) - 1);
        for row in (1..(self.height as i32 - 1)).rev() {
            let flags = self.tile_type_at(col, row);
            let above_flags = self.tile_type_at(col, row - 1);
            let is_water_above = (above_flags & (T_WATERFLOW | T_WATERFALL)) != 0;
            let is_wall_above = (above_flags & (T_LEFT | T_RIGHT)) != 0;
            if (flags & (T_TOP | T_BRIDGE)) != 0 && !is_water_above && !is_wall_above {
                return row * TILE_SIZE;
            }
        }
        ((self.height as i32) - 2) * TILE_SIZE
    }
}

/// Decode exact per-tile collision bitmasks matching Class_cs.java lines 8282-8790.
pub fn build_collision_types(tiles: &[u8], width: usize, height: usize, tile_id: u8) -> Vec<u32> {
    let mut n = vec![0u32; width * height];
    for idx in 0..n.len() {
        let t = tiles[idx];
        if t == 0 {
            continue;
        }
        match tile_id {
            1 => {
                if matches!(
                    t,
                    1 | 2 | 3 | 4 | 5 | 6 | 7 | 36 | 37 | 54 | 61 | 73 | 74 | 91 | 92 | 93
                        | 94 | 97 | 98 | 116 | 117 | 118 | 120
                ) {
                    n[idx] |= T_TOP;
                }
                if matches!(
                    t,
                    2 | 3 | 4 | 5 | 6 | 20 | 21 | 22 | 23 | 36 | 37 | 38 | 39 | 61
                ) {
                    n[idx] |= T_SOLIDGROUND;
                }
                if matches!(t, 8 | 9 | 10 | 12 | 13 | 14 | 30) {
                    n[idx] |= T_TREE;
                }
                if t == 17 {
                    n[idx] |= T_WATERFALL;
                }
                if t == 18 {
                    n[idx] |= T_TOPFALL;
                }
                if matches!(t, 37 | 38 | 61) {
                    n[idx] |= T_LEFT;
                }
                if matches!(t, 36 | 39 | 61) {
                    n[idx] |= T_RIGHT;
                }
                if t == 19 {
                    n[idx] |= T_WATERFLOW;
                    if idx >= width && (n[idx - width] & T_SOLIDGROUND) != 0 {
                        n[idx] |= T_SOLIDGROUND;
                    }
                }
                if t == 35 {
                    n[idx] |= T_UNDERGROUND;
                }
                if t == 7 {
                    n[idx] |= T_BRIDGE;
                }
                if matches!(t, 32 | 33 | 34) {
                    n[idx] |= T_OUTSIDE;
                }
            }
            2 => {
                if matches!(
                    t,
                    1 | 2 | 3 | 4 | 5 | 6 | 7 | 36 | 37 | 54 | 61 | 73 | 76 | 77 | 78 | 79
                        | 82 | 83 | 98 | 99 | 100 | 102 | 103 | 108 | 109 | 110 | 112 | 113
                        | 116 | 117 | 125 | 126 | 127 | 129 | 130
                ) {
                    n[idx] |= T_TOP;
                }
                if matches!(
                    t,
                    1 | 3 | 4 | 5 | 6 | 20 | 21 | 22 | 23 | 36 | 37 | 38 | 39 | 55 | 109
                        | 111 | 112 | 113 | 114 | 115 | 116 | 127 | 129 | 130
                ) {
                    n[idx] |= T_SOLIDGROUND;
                }
                if matches!(t, 8 | 9 | 10 | 12 | 13 | 14 | 30 | 135) {
                    n[idx] |= T_TREE;
                }
                if t == 17 {
                    n[idx] |= T_WATERFALL;
                }
                if t == 18 {
                    n[idx] |= T_TOPFALL;
                }
                if matches!(t, 61 | 37 | 38 | 127 | 130 | 131) {
                    n[idx] |= T_LEFT;
                }
                if matches!(t, 61 | 36 | 39 | 127 | 129 | 132) {
                    n[idx] |= T_RIGHT;
                }
                if t == 19 || t == 134 {
                    n[idx] |= T_WATERFLOW;
                    if idx >= width && (n[idx - width] & T_SOLIDGROUND) != 0 {
                        n[idx] |= T_SOLIDGROUND;
                    }
                }
                if t == 35 {
                    n[idx] |= T_UNDERGROUND;
                }
                if t == 7 {
                    n[idx] |= T_BRIDGE;
                }
                if matches!(t, 32 | 33 | 34) {
                    n[idx] |= T_OUTSIDE;
                }
                if t == 61 || t == 127 {
                    n[idx] |= T_BOTTOM;
                }
            }
            3 => {
                if matches!(
                    t,
                    1 | 2 | 3 | 4 | 5 | 6 | 7 | 11 | 14 | 17 | 43 | 51 | 63 | 65 | 67 | 68
                        | 71 | 72 | 83 | 84 | 85 | 87 | 91 | 94 | 97 | 98 | 106 | 107 | 111
                        | 113 | 117 | 118 | 119 | 125 | 126 | 129 | 130 | 131 | 133 | 136
                        | 138 | 139 | 142
                ) {
                    n[idx] |= T_TOP;
                }
                if matches!(t, 9 | 10 | 12 | 15 | 16 | 44 | 45 | 116 | 123 | 124) {
                    n[idx] |= T_SOLIDGROUND;
                }
                if t == 23 {
                    n[idx] |= T_WATERFALL;
                }
                if t == 24 {
                    n[idx] |= T_TOPFALL;
                }
                if matches!(t, 6 | 15 | 51 | 95 | 97 | 106 | 111 | 123 | 125 | 138 | 140) {
                    n[idx] |= T_LEFT;
                }
                if matches!(t, 7 | 16 | 51 | 96 | 98 | 107 | 111 | 124 | 126 | 139 | 141) {
                    n[idx] |= T_RIGHT;
                }
                if t == 25 {
                    n[idx] |= T_WATERFLOW;
                    if idx >= width && (n[idx - width] & T_SOLIDGROUND) != 0 {
                        n[idx] |= T_SOLIDGROUND;
                    }
                }
                if t == 34 {
                    n[idx] |= T_UNDERGROUND;
                }
                if t == 17 {
                    n[idx] |= T_BRIDGE;
                }
                if matches!(t, 51 | 68 | 111) {
                    n[idx] |= T_BOTTOM;
                }
            }
            4 => {
                if matches!(
                    t,
                    1 | 2 | 3 | 4 | 5 | 6 | 9 | 10 | 13 | 14 | 43 | 44 | 45 | 50 | 79 | 80
                ) {
                    n[idx] |= T_TOP;
                }
                if t == 9 || t == 11 {
                    n[idx] |= T_LEFT;
                }
                if t == 10 || t == 12 {
                    n[idx] |= T_RIGHT;
                }
                if t == 13 || t == 14 {
                    n[idx] |= T_BRIDGE;
                }
                if t == 76 || t == 77 {
                    n[idx] |= T_WATERFLOW;
                }
                if t == 78 {
                    n[idx] |= T_SOLIDGROUND;
                }
            }
            _ => {
                // Tileset 5
                if matches!(
                    t,
                    6 | 7 | 8 | 36 | 50 | 51 | 55 | 56 | 57 | 58 | 59 | 68 | 70 | 73 | 74
                        | 75 | 77 | 78 | 117 | 118 | 130
                ) {
                    n[idx] |= T_TOP;
                }
                if t == 6 || t == 117 {
                    n[idx] |= T_LEFT;
                }
                if t == 7 || t == 117 {
                    n[idx] |= T_RIGHT;
                }
                if t == 10 || t == 11 {
                    n[idx] |= T_WATERFALL;
                }
                if t == 12 || t == 13 {
                    n[idx] |= T_WATERFLOW;
                }
            }
        }
    }
    n
}

#[derive(Debug, Clone, Copy)]
pub struct PhysicsBody {
    pub x: i32,
    pub y: i32,
    pub vx: i32,
    pub vy: i32,
    pub dir: i8,
    pub on_ground: bool,
    pub jump_count: u8, // 0=ground, 1=first jump, 2=double-jump (Khinh công!)
    pub in_water: bool,
}

impl PhysicsBody {
    pub fn new(x: i32, y: i32) -> Self {
        Self { x, y, vx: 0, vy: 0, dir: 1, on_ground: false, jump_count: 0, in_water: false }
    }

    /// Exact Class_kd.java 30Hz Ninja physics:
    /// - Smooth horizontal speed (`cspeed`) + water half-speed (`T_WATERFLOW`) + natural deceleration (`vx -> 0`)
    /// - First Jump (`vy = -10`) + Mid-air Double-Jump / Khinh công (`jump_count == 1 -> vy = -10, horizontal boost`)
    /// - Drop-through one-way `T_TOP` / `T_BRIDGE` platforms when `want_down` is true (never drops through `T_SOLIDGROUND`)
    /// - Authentic `vy += 1` gravity (max 16), ceiling `T_BOTTOM` check, exact wall snap (`bh = 10`), and 1-tile step-up!
    /// Returns `(hit_wall, did_double_jump)`.
    pub fn step_nso(
        &mut self,
        map: &TileMap,
        move_dir: i8,
        want_jump: bool,
        want_down: bool,
        speed: i32,
    ) -> (bool, bool) {
        const BH: i32 = 10; // Class_kd.bh = 10
        const BI: i32 = 12; // Class_kd.bi = 12
        let cspeed = speed.clamp(4, 12);
        let mut hit_wall = false;
        let mut did_double_jump = false;

        self.in_water = map.tile_type_at_pixel(self.x, self.y - 1, T_WATERFLOW);

        // 1. Horizontal velocity (Class_kd case 2: run / smooth friction deceleration)
        if move_dir != 0 {
            self.dir = move_dir;
            let target_vx = (move_dir as i32) * cspeed;
            if self.on_ground {
                self.vx = target_vx;
            } else {
                // Smooth responsive air control
                if self.vx < target_vx {
                    self.vx = (self.vx + 2).min(target_vx);
                } else if self.vx > target_vx {
                    self.vx = (self.vx - 2).max(target_vx);
                }
            }
        } else if self.on_ground {
            // Exact Class_kd.java lines 1551-1558 friction decay
            if self.vx > 0 {
                self.vx = (self.vx - 2).max(0);
            } else if self.vx < 0 {
                self.vx = (self.vx + 2).min(0);
            }
        } else if self.vx > 0 {
            self.vx -= 1;
        } else if self.vx < 0 {
            self.vx += 1;
        }

        // 2. Jump & Ninja Double-Jump (Khinh công!)
        if want_jump {
            if self.on_ground {
                self.vy = -10;
                self.on_ground = false;
                self.jump_count = 1;
            } else if self.jump_count < 2 {
                // Mid-air Ninja Double-Jump (Class_kd case 10 / double jump!)
                self.vy = -10;
                if move_dir != 0 {
                    self.vx = (move_dir as i32) * (cspeed + 2);
                }
                self.jump_count = 2;
                did_double_jump = true;
            }
        }

        // 3. Drop-down through one-way platforms / bridges (when NOT standing on T_SOLIDGROUND)
        if want_down && self.on_ground {
            let feet_flags = map.tile_type_at_pixel(self.x, self.y, T_SOLIDGROUND);
            let below_y = self.y + TILE_SIZE;
            if !feet_flags && below_y < map.px_height() - TILE_SIZE {
                self.y += 8;
                self.vy = 2;
                self.on_ground = false;
                self.jump_count = 1;
            }
        }

        // 4. Apply horizontal motion with water slow + exact Class_kd wall collision & 1-tile step-up
        let step_dx = if self.in_water { self.vx / 2 } else { self.vx };
        if step_dx != 0 {
            let move_sign = if step_dx > 0 { 1 } else { -1 };
            let candidate_x = (self.x + step_dx).clamp(TILE_SIZE, map.px_width() - TILE_SIZE);
            let wall_mask = if move_sign > 0 { T_LEFT } else { T_RIGHT };
            let probe_x = if move_sign > 0 { candidate_x + BH } else { candidate_x - BH - 1 };
            let blocked_side = map.tile_type_at_pixel(probe_x, self.y - BI, wall_mask);

            if blocked_side {
                // Auto-hop 1-tile step (24px) just like NSO mobile auto-climb (Class_kd line 1498)!
                let higher_clear = !map.tile_type_at_pixel(probe_x, self.y - TILE_SIZE - BI, wall_mask);
                if self.on_ground && higher_clear && move_dir != 0 {
                    self.vy = -10;
                    self.on_ground = false;
                    self.jump_count = 1;
                    self.x = candidate_x;
                } else {
                    let col = probe_x.div_euclid(TILE_SIZE);
                    self.x = if move_sign > 0 {
                        (col * TILE_SIZE - BH).clamp(TILE_SIZE, map.px_width() - TILE_SIZE)
                    } else {
                        ((col + 1) * TILE_SIZE + BH).clamp(TILE_SIZE, map.px_width() - TILE_SIZE)
                    };
                    self.vx = 0;
                    hit_wall = true;
                }
            } else {
                self.x = candidate_x;
            }
        }

        // 5. Check walking off a ledge (Class_kd lines 1561-1568)
        if self.on_ground {
            let still_supported = map.tile_type_at_pixel(self.x, self.y, T_TOP)
                || map.tile_type_at_pixel(self.x, self.y, T_BRIDGE);
            if !still_supported {
                self.on_ground = false;
                self.vy = 1;
            }
        }

        // 6. Apply vertical motion & exact Class_kd.java gravity (`vy += 1` per 30Hz tick!)
        if !self.on_ground {
            let prev_y = self.y;
            let next_y = (self.y + self.vy).clamp(TILE_SIZE, map.px_height() - TILE_SIZE);

            if self.vy < 0 {
                // Rising: check ceiling collision (T_BOTTOM)
                if map.tile_type_at_pixel(self.x, next_y - 34, T_BOTTOM) {
                    self.vy = 1;
                } else {
                    self.y = next_y;
                }
            } else {
                // Falling: sweep every 4px so we land crisply on the exact 24px tile surface (Class_kd.ap)
                let mut landed = false;
                let mut sample_y = prev_y;
                while sample_y <= next_y {
                    let is_floor = map.tile_type_at_pixel(self.x, sample_y, T_TOP)
                        || map.tile_type_at_pixel(self.x, sample_y, T_BRIDGE);
                    if is_floor {
                        let surface_y = (sample_y / TILE_SIZE) * TILE_SIZE;
                        if prev_y <= surface_y + 8 {
                            self.y = surface_y;
                            self.vy = 0;
                            self.on_ground = true;
                            self.jump_count = 0;
                            landed = true;
                            break;
                        }
                    }
                    sample_y += 4;
                }
                if !landed {
                    self.y = next_y;
                    if self.y >= map.px_height() - TILE_SIZE {
                        self.vy = 0;
                        self.on_ground = true;
                        self.jump_count = 0;
                    }
                }
            }

            if !self.on_ground {
                self.vy = (self.vy + 1).min(16);
            }
        }

        (hit_wall, did_double_jump)
    }

    /// Backwards-compatible convenience step for unit tests & bots.
    pub fn step(&mut self, map: &TileMap, move_dir: i8, want_jump: bool) -> bool {
        self.step_nso(map, move_dir, want_jump, false, 6).0
    }
}

pub struct MapRegistry {
    maps: HashMap<u16, TileMap>,
}

impl MapRegistry {
    pub fn load_from_dir(dir: &Path) -> Self {
        let mut maps = HashMap::new();
        let known: HashMap<u16, (u8, &str)> = HashMap::from([
            (0, (2, "Khu Rừng Xanh")),
            (1, (1, "Trường Hirosaki")),
            (2, (1, "Đồi Hoa")),
            (3, (1, "Khu Rừng Rậm")),
            (4, (1, "Sông Bạch")),
            (5, (1, "Cánh Đồng Nam")),
            (10, (1, "Làng Kojin")),
            (11, (1, "Cánh Đồng")),
            (12, (1, "Đèo Gió")),
            (17, (1, "Làng Sanzu")),
            (22, (2, "Làng Tone")),
            (23, (2, "Bờ Biển")),
            (27, (2, "Làng Haruna")),
            (28, (2, "Rừng Trúc")),
            (32, (2, "Làng Chakumi")),
            (38, (2, "Rừng Đào")),
            (39, (2, "Vách Đá")),
            (43, (3, "Làng Echigo")),
            (48, (3, "Làng Oshin")),
            (50, (3, "Cổng Hang")),
            (60, (3, "Đỉnh Núi")),
            (65, (3, "Thung Lũng")),
            (70, (2, "Đồi Tuyết")),
            (72, (2, "Thác Sương")),
            (91, (4, "Hang 35")),
            (94, (4, "Hang 45")),
            (105, (4, "Hang 55")),
            (114, (4, "Hang 65")),
            (125, (4, "Hang 75")),
            (134, (4, "Hang 95")),
        ]);
        let search_dirs = [dir.to_path_buf(), dir.join("maps")];
        for sdir in &search_dirs {
            if let Ok(entries) = fs::read_dir(sdir) {
                for ent in entries.flatten() {
                    let fname = ent.file_name().to_string_lossy().into_owned();
                    let mid_opt = fname
                        .strip_prefix("map_")
                        .and_then(|s| s.strip_suffix(".bin"))
                        .unwrap_or(&fname)
                        .parse::<u16>()
                        .ok();
                    if let Some(mid) = mid_opt {
                        if maps.contains_key(&mid) {
                            continue;
                        }
                        if let Ok(bytes) = fs::read(ent.path()) {
                            let max_tile = bytes.iter().skip(2).copied().max().unwrap_or(0);
                            let (tid, name) = if let Some(&(t, n)) = known.get(&mid) {
                                (t, n.to_string())
                            } else {
                                let guessed_tid = if max_tile <= 120 { 1 } else { 2 };
                                (guessed_tid, format!("Map {}", mid))
                            };
                            if let Some(tm) = TileMap::from_bytes(mid, tid, name, &bytes) {
                                maps.insert(mid, tm);
                            }
                        }
                    }
                }
            }
        }
        Self { maps }
    }

    pub fn len(&self) -> usize {
        self.maps.len()
    }

    pub fn is_empty(&self) -> bool {
        self.maps.is_empty()
    }

    pub fn get(&self, map_id: u16) -> Option<&TileMap> {
        self.maps.get(&map_id)
    }

    /// Fallback synthetic flat map if asset directory isn't mounted yet.
    pub fn get_or_default(&self, map_id: u16) -> TileMap {
        if let Some(m) = self.maps.get(&map_id) {
            return m.clone();
        }
        let w = 80usize;
        let h = 14usize;
        let mut tiles = vec![0u8; w * h];
        for c in 0..w {
            tiles[12 * w + c] = 2;
            tiles[13 * w + c] = 61;
        }
        let types = build_collision_types(&tiles, w, h, 1);
        TileMap {
            map_id,
            tile_id: 1,
            name: format!("Map {}", map_id),
            width: w,
            height: h,
            tiles,
            types,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn test_real_kojin_and_tone_terrain_physics() {
        let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join("assets").join("maps");
        let reg = MapRegistry::load_from_dir(&dir);

        // Verify Làng Kojin (map/10, tileset 1)
        let kojin = reg.get(10).expect("map/10 must exist in assets/maps");
        assert_eq!(kojin.width, 80);
        assert_eq!(kojin.height, 14);
        // Drop from above the gatehouse roof (y=150 at col 15) -> lands on authentic Kojin roof row 8 (y=192)!
        let mut roof_body = PhysicsBody::new(360, 150);
        for _ in 0..25 {
            roof_body.step(kojin, 0, false);
        }
        assert!(roof_body.on_ground, "Character must land on real Kojin rooftop");
        assert_eq!(roof_body.y, 8 * TILE_SIZE, "Expected Kojin rooftop row 8 (y=192)");

        // Drop below the roof (y=230 at col 15) -> lands on street grass floor row 12 (y=288)!
        let mut body = PhysicsBody::new(360, 230);
        for _ in 0..30 {
            body.step(kojin, 0, false);
        }
        assert!(body.on_ground, "Character must land on real Kojin grass floor");
        assert_eq!(body.y, 12 * TILE_SIZE, "Expected row 12 grass surface (y=288)");
        assert_eq!(kojin.find_street_spawn_y(360), 12 * TILE_SIZE);

        // Walk right toward the raised stone step in Kojin (col 22 -> row 11, y=264)
        for _ in 0..45 {
            body.step(kojin, 1, false);
        }
        assert!(body.x > 400);

        // Let character land on the raised step, then verify Jump (1) -> Ninja Double-Jump (2)!
        for _ in 0..25 {
            body.step(kojin, 0, false);
        }
        assert!(body.on_ground && body.jump_count == 0);
        body.step_nso(kojin, 1, true, false, 6);
        assert_eq!(body.jump_count, 1);
        let (_, dbl) = body.step_nso(kojin, 1, true, false, 6);
        assert!(dbl && body.jump_count == 2);

        // Verify Làng Tone (map/22, tileset 2) wooden boardwalk at row 9 (y=216)
        let tone = reg.get(22).expect("map/22 must exist in assets/maps");
        assert_eq!(tone.find_street_spawn_y(460), 9 * TILE_SIZE);
        let mut b2 = PhysicsBody::new(460, 180);
        for _ in 0..30 {
            b2.step(tone, 0, false);
        }
        assert!(b2.on_ground, "Character must land on real Tone wooden deck");
        assert_eq!(b2.y, 9 * TILE_SIZE, "Expected row 9 Tone boardwalk (y=216)");
    }
}
