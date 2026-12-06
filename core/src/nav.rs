//! Real Ninja School Online multi-map adjacency graph & BFS shortest-path navigator
//! ported from NSOVTIDOL (`AutoGoback` / `TileMap` waypoint graph).

use std::collections::{HashMap, VecDeque};

/// Bidirectional edges of the real Ninja School Online world map graph.
/// Covers all main villages (Kojin, Sanzu, Tone, Haruna, Hirosaki, Ookaza, Chai, Chakumi, Echigo, Oshin),
/// schools, training fields, Orochi Temple, Snow Mountains, Caves, and Ancient Village.
const NSO_WORLD_EDGES: &[(u16, u16)] = &[
    // Làng Hirosaki (1) <-> Trường Hirosaki & xung quanh
    (1, 2), (2, 3), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10),
    // Làng Kojin (10) <-> Làng Sanzu (17) <-> Làng Tone (22) <-> Làng Haruna (27)
    (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (15, 16), (16, 17),
    (17, 18), (18, 19), (19, 20), (20, 21), (21, 22),
    (22, 23), (23, 24), (24, 25), (25, 26), (26, 27),
    // Làng Haruna (27) <-> Làng Chai (32) <-> Rừng Đào / Oshin (38) <-> Làng Chakumi (43) <-> Echigo (48)
    (27, 28), (28, 29), (29, 30), (30, 31), (31, 32),
    (32, 33), (33, 34), (34, 35), (35, 36), (36, 37), (37, 38),
    (38, 39), (39, 40), (40, 41), (41, 42), (42, 43),
    (43, 44), (44, 45), (45, 46), (46, 47), (47, 48),
    // Echigo (48) <-> Rừng Sinh Tử / Đền Orochi (56..59) <-> Tuyết Sơn (60..71) <-> Làng Ookaza (72)
    (48, 49), (49, 50), (50, 51), (51, 52), (52, 53), (53, 54), (54, 55),
    (55, 56), (56, 57), (57, 58), (58, 59),
    (56, 60), (60, 61), (61, 62), (62, 63), (63, 64), (64, 65),
    (65, 66), (66, 67), (67, 68), (68, 69), (69, 70), (70, 71), (71, 72),
    // Làng Ookaza (72) shortcuts & cross-village roads
    (1, 27), (27, 72), (10, 22), (22, 32), (32, 43), (43, 48), (17, 38),
    (72, 73), (73, 74), (74, 75), (75, 76), (76, 77), (77, 78), (78, 79),
    // Hang động 3x..9x (91..109)
    (91, 92), (92, 93), (94, 95), (95, 96), (96, 97),
    (105, 106), (106, 107), (107, 108), (108, 109),
    (114, 115), (115, 116), (125, 126), (126, 127), (127, 128),
    // Làng Cổ (138)
    (138, 139), (139, 140),
];

/// Returns true for safe village/school hub maps where revive-to-town spawns the character.
pub fn is_village_map(map_id: u16) -> bool {
    matches!(map_id, 1 | 10 | 17 | 22 | 27 | 32 | 38 | 43 | 48 | 72 | 138)
}

/// Returns true for Ninja School cave instance maps.
pub fn is_cave_map(map_id: u16) -> bool {
    (91..=134).contains(&map_id) || (157..=159).contains(&map_id)
}

/// BFS shortest hop path from `start` to `goal` (including `start` and `goal`).
/// Falls back to sequential step path if either map is an unmapped custom/event map.
pub fn find_map_path(start: u16, goal: u16) -> Vec<u16> {
    if start == goal {
        return vec![start];
    }

    let mut adj: HashMap<u16, Vec<u16>> = HashMap::new();
    for &(a, b) in NSO_WORLD_EDGES {
        adj.entry(a).or_default().push(b);
        adj.entry(b).or_default().push(a);
    }

    let mut parent: HashMap<u16, u16> = HashMap::new();
    let mut q = VecDeque::new();
    q.push_back(start);
    parent.insert(start, start);

    while let Some(u) = q.pop_front() {
        if u == goal {
            let mut path = Vec::new();
            let mut cur = goal;
            path.push(cur);
            while cur != start {
                cur = parent[&cur];
                path.push(cur);
            }
            path.reverse();
            return path;
        }
        if let Some(neighbors) = adj.get(&u) {
            for &v in neighbors {
                if !parent.contains_key(&v) {
                    parent.insert(v, u);
                    q.push_back(v);
                }
            }
        }
    }

    // Fallback monotonic step for adjacent sequential IDs
    if start.abs_diff(goal) <= 8 {
        let mut path = vec![start];
        let mut cur = start;
        while cur != goal {
            if cur < goal { cur += 1; } else { cur -= 1; }
            path.push(cur);
        }
        return path;
    }

    vec![start, goal]
}

/// Picks which waypoint on the current map leads toward `next_map`:
/// - Going to a higher map ID generally uses the rightmost waypoint (`max x`).
/// - Going to a lower map ID generally uses the leftmost waypoint (`min x`).
pub fn pick_waypoint_index(
    cur_map: u16,
    next_map: u16,
    waypoints: &[crate::protocol::ParsedWaypoint],
) -> Option<usize> {
    if waypoints.is_empty() {
        return None;
    }
    if waypoints.len() == 1 {
        return Some(0);
    }
    if next_map > cur_map {
        waypoints
            .iter()
            .enumerate()
            .max_by_key(|(_, wp)| (wp.min_x + wp.max_x) / 2)
            .map(|(idx, _)| idx)
    } else {
        waypoints
            .iter()
            .enumerate()
            .min_by_key(|(_, wp)| (wp.min_x + wp.max_x) / 2)
            .map(|(idx, _)| idx)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_bfs_kojin_to_orochi_and_tone() {
        let p1 = find_map_path(10, 22);
        assert_eq!(p1.first().copied(), Some(10));
        assert_eq!(p1.last().copied(), Some(22));
        assert!(p1.len() <= 3, "Expected shortcut 10 -> 22, got {:?}", p1);

        let p2 = find_map_path(10, 58);
        assert_eq!(p2.first().copied(), Some(10));
        assert_eq!(p2.last().copied(), Some(58));
        assert!(p2.len() >= 3 && p2.len() <= 16, "Expected valid BFS route, got {:?}", p2);

        assert!(is_village_map(10));
        assert!(is_cave_map(91));
    }
}
