use super::{
    ChaCha8Rng, GRADS_16, IsoMap, MapSize, MapType, Perlin2D, RngCore, TileCoord, TileTypeId,
    paint_deep_water, smooth_elevation,
};

impl IsoMap {
    /// Authentic 1997 Age of Empires Random Map Generator:
    /// Large open sandy/grassland regions (clean `BORDER.DRS` transitions), distinct round forest groves,
    /// smooth classic plateau hills, and classic 1997 coastal/sea/river shapes.
    #[must_use]
    #[allow(clippy::too_many_lines)]
    pub(super) fn generate_original_1997(
        map_size: MapSize,
        map_type: MapType,
        rng: &mut ChaCha8Rng,
    ) -> Self {
        let (width, height) = map_size.dimensions();
        let total = usize::from(width) * usize::from(height);
        let mut tiles = vec![TileTypeId::Grass; total];
        let blocked = vec![false; total];
        let forest_density = vec![0u8; total];
        let mut elevation = vec![0u8; total];

        let base_n = Perlin2D::from_rng(rng);
        let hill_n = Perlin2D::from_rng(rng);
        let coast_n = Perlin2D::from_rng(rng);

        let w = i32::from(width);
        let h = i32::from(height);
        let cx = w / 2;
        let cy = h / 2;
        let macro_p = (w * 42 / 100).max(24);
        let hill_p = (w * 30 / 100).max(18);
        let coast_side = rng.next_u32() % 4;
        // Classic AoE 1 Mediterranean climate: ~50% open golden desert/sand plains + sunlit grass patches!
        let desert_bias: i64 = if rng.next_u32().is_multiple_of(2) {
            40
        } else {
            -30
        };

        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                let n = base_n.fbm(x, y, macro_p, 2);
                let cn = coast_n.fbm(x, y, (w / 3).max(16), 2);
                let hn = hill_n.fbm(x, y, hill_p, 2);

                let dx = x - cx;
                let dy = y - cy;
                let dist_sq = i64::from(dx) * i64::from(dx) + i64::from(dy) * i64::from(dy);
                let r_norm =
                    ((dist_sq * 1000) / i64::from((cx.max(1) * cx.max(1)).max(1))).min(2000);

                let is_water = match map_type {
                    MapType::Inland => n < -360 && r_norm < 700,
                    MapType::Highland | MapType::HillCountry => n < -420 && r_norm < 500,
                    MapType::Coastal => {
                        let edge_dist = match coast_side {
                            0 => x,
                            1 => w - 1 - x,
                            2 => y,
                            _ => h - 1 - y,
                        };
                        i64::from(edge_dist) * 1000 / i64::from(w.max(1)) + (cn / 5) < 280
                    }
                    MapType::Mediterranean => r_norm + (cn / 3) < 270,
                    MapType::Continental => r_norm + (cn / 3) > 740,
                    MapType::Islands => {
                        // Clean classic player islands on ring + small center island
                        let ring_r = i64::from(w) * 30 / 100;
                        let mut on_land = r_norm < 90;
                        for k in 0..8 {
                            let (gx, gy) = GRADS_16[(k * 2) % 16];
                            let ix = cx + ((ring_r * gx) >> 10) as i32;
                            let iy = cy + ((ring_r * gy) >> 10) as i32;
                            let d2 = i64::from(x - ix).pow(2) + i64::from(y - iy).pow(2);
                            let ir = i64::from((w / 8).max(7));
                            if d2 * 1000 < ir * ir * (1000 + cn / 2) {
                                on_land = true;
                                break;
                            }
                        }
                        !on_land
                    }
                    MapType::Rivers => {
                        let river_y = cy + ((cn * i64::from(h / 5)) / 1000) as i32;
                        (y - river_y).abs() <= (w / 28).clamp(2, 5)
                    }
                    MapType::Narrows => {
                        let strait_x = cx + ((cn * i64::from(w / 6)) / 1000) as i32;
                        let in_bridge = (y - cy).abs() <= (h / 12).clamp(4, 9);
                        (x - strait_x).abs() <= (w / 10).clamp(5, 11) && !in_bridge
                    }
                };

                if is_water {
                    tiles[idx] = TileTypeId::Water;
                } else {
                    // Clean large-area AoE 1 Sand vs Grass regions (like the iconic 1997 Egyptian/Greek look!)
                    tiles[idx] = if n + desert_bias < 10 {
                        TileTypeId::Sand
                    } else {
                        TileTypeId::Grass
                    };
                    // Classic smooth AoE 1 plateau hills
                    let hill_thresh = match map_type {
                        MapType::HillCountry => 80,
                        MapType::Highland => 120,
                        _ => 210,
                    };
                    if hn > hill_thresh + 170 {
                        elevation[idx] =
                            if matches!(map_type, MapType::HillCountry | MapType::Highland) {
                                3
                            } else {
                                2
                            };
                    } else if hn > hill_thresh + 60 {
                        elevation[idx] = 2;
                    } else if hn > hill_thresh {
                        elevation[idx] = 1;
                    }
                }
            }
        }

        // For Rivers: carve 3 clean Shallows crossing fords across the river!
        if map_type == MapType::Rivers {
            for frac in [22, 50, 78] {
                let fx = (w * frac) / 100;
                for y in 0..h {
                    for dx in -2..=2 {
                        let x = (fx + dx).clamp(0, w - 1);
                        let idx = (y as usize) * usize::from(width) + (x as usize);
                        if tiles[idx] == TileTypeId::Water {
                            tiles[idx] = TileTypeId::Shallows;
                        }
                    }
                }
            }
        } else if map_type == MapType::Narrows {
            // Original AoE 1 Narrows: carve a Shallows ford through the center strait so BOTH armies AND ships can pass!
            for y in 0..h {
                if (y - cy).abs() <= (h / 12).clamp(4, 9) {
                    let cn = coast_n.fbm(cx, y, (w / 3).max(16), 2);
                    let strait_x = cx + ((cn * i64::from(w / 6)) / 1000) as i32;
                    for dx in -2..=2 {
                        let x = (strait_x + dx).clamp(0, w - 1);
                        let idx = (y as usize) * usize::from(width) + (x as usize);
                        tiles[idx] = TileTypeId::Shallows;
                    }
                }
            }
        }

        // Smooth shorelines & paint classic 2-tile sandy beach rim along every water coastline
        let mut map = Self {
            width,
            height,
            map_type,
            tiles,
            blocked,
            forest_density,
            elevation,
            spawn_candidates: Vec::new(),
            cliffs: Vec::new(),
            decorations: Vec::new(),
        };

        // Paint classic 2-tile sandy beach rim along every water coastline so BORDER 20000 waves look 1997-perfect!
        let mut beach_tiles = Vec::new();
        for y in 1..(h - 1) {
            for x in 1..(w - 1) {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                if map.tiles[idx] == TileTypeId::Water || map.tiles[idx] == TileTypeId::Shallows {
                    continue;
                }
                let mut near_water = false;
                for dy in -2..=2 {
                    for dx in -2..=2 {
                        let nx = (x + dx).clamp(0, w - 1);
                        let ny = (y + dy).clamp(0, h - 1);
                        let nt = map.tiles[(ny as usize) * usize::from(width) + (nx as usize)];
                        if nt == TileTypeId::Water || nt == TileTypeId::Shallows {
                            near_water = true;
                        }
                    }
                }
                if near_water {
                    beach_tiles.push(idx);
                }
            }
        }
        for idx in beach_tiles {
            map.tiles[idx] = TileTypeId::Sand;
            map.elevation[idx] = 0;
        }

        // Overlapping lobes create dense cores with a more irregular woodline.
        let grove_count = (w * h / 380).max(12);
        for _ in 0..grove_count {
            let gx = 4 + (rng.next_u32() % ((w - 8).max(1) as u32)) as i32;
            let gy = 4 + (rng.next_u32() % ((h - 8).max(1) as u32)) as i32;
            let mut center = TileCoord::new(gx, gy);
            for _ in 0..3 {
                let rad = 2 + (rng.next_u32() % 3) as i32;
                for dy in -rad..=rad {
                    for dx in -rad..=rad {
                        if dx * dx + dy * dy <= rad * rad + (rng.next_u32() % 3) as i32 {
                            let nx = center.x + dx;
                            let ny = center.y + dy;
                            if let Some(i) = map.index(TileCoord::new(nx, ny))
                                && map.tiles[i].is_walkable()
                                && map.tiles[i] != TileTypeId::Shallows
                            {
                                let depth = rad * rad - dx * dx - dy * dy;
                                let density = (184 + 60 * depth / (rad * rad)).clamp(0, 255) as u8;
                                map.forest_density[i] = map.forest_density[i].max(density);
                                if map.tiles[i] == TileTypeId::Grass {
                                    map.tiles[i] = TileTypeId::ForestFloor;
                                }
                            }
                        }
                    }
                }
                center.x += (rng.next_u32() % 7) as i32 - 3;
                center.y += (rng.next_u32() % 7) as i32 - 3;
            }
        }

        map.elevation = smooth_elevation(&map.elevation, &map.tiles, width, height);
        map.spawn_candidates = map.compute_organic_spawns(8, rng);
        let spawns_copy = map.spawn_candidates.clone();
        for sp in spawns_copy {
            map.flatten_terrace(sp, 4);
        }
        paint_deep_water(&mut map.tiles, width, height);
        map.generate_cliffs();
        map.generate_decorations();
        map
    }
}
