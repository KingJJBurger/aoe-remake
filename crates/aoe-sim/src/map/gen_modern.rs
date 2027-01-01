use super::{
    ChaCha8Rng, GRADS_16, IsoMap, MapSize, MapType, NOISE_SHIFT, Perlin2D, RngCore, TileTypeId,
    isqrt_i32, paint_deep_water, smooth_elevation, smooth_terrain,
};

impl IsoMap {
    /// Deterministically generates a realistic multi-noise terrain map for `map_size` and `map_type`.
    #[must_use]
    #[allow(clippy::too_many_lines)]
    pub fn generate(map_size: MapSize, map_type: MapType, rng: &mut ChaCha8Rng) -> Self {
        let (width, height) = map_size.dimensions();
        let total = usize::from(width) * usize::from(height);
        let mut tiles = vec![TileTypeId::Grass; total];
        let blocked = vec![false; total];
        let mut forest_density = vec![0u8; total];
        let mut elevation = vec![0u8; total];

        // Minecraft-inspired Multi-Noise stack: 8 independent seeded Perlin fields!
        let continental = Perlin2D::from_rng(rng);
        let erosion = Perlin2D::from_rng(rng);
        let river_primary = Perlin2D::from_rng(rng);
        let river_branch = Perlin2D::from_rng(rng);
        let temperature = Perlin2D::from_rng(rng);
        let humidity = Perlin2D::from_rng(rng);
        let horiz_warp = Perlin2D::from_rng(rng);
        let vert_warp = Perlin2D::from_rng(rng);

        let w = i32::from(width);
        let h = i32::from(height);
        let cx = w / 2;
        let cy = h / 2;

        // Free 16-angle orientation for Coastal & Narrows so coastlines/straits vary in 360 deg!
        let angle_idx = (rng.next_u32() % 16) as usize;
        let (dir_cos, dir_sin) = GRADS_16[angle_idx]; // unit vector scaled by 1024

        // Per-seed organic basin center offset so Mediterranean/Continental are never dead-center circles!
        let shift_col = ((rng.next_u32() % ((w / 6).max(3) as u32)) as i32) - (w / 12);
        let shift_row = ((rng.next_u32() % ((h / 6).max(3) as u32)) as i32) - (h / 12);
        let hub_col = cx + shift_col;
        let hub_row = cy + shift_row;

        // Per-seed elliptical eccentricity for Mediterranean / Continental (aspect 75%..125%)
        let ecc_x = 80 + (rng.next_u32() % 41) as i32;
        let ecc_y = 80 + (rng.next_u32() % 41) as i32;

        // Scale-adaptive wavelengths (inspired by Minecraft's macro/meso/micro octaves)
        let macro_p = (w * 38 / 100).max(20);
        let river_p = (w * 66 / 100).max(28);
        let biome_p = (w * 26 / 100).max(14);
        let warp_p = (w * 32 / 100).max(16);
        let warp_amp = (w * 15 / 100).max(7);

        // Whether `Rivers` gets a secondary branching tributary river on this seed (60% chance)
        let has_tributary = (rng.next_u32() % 100) < 60;
        // Per-seed Narrows land-bridge offset along the strait
        let bridge_offset = ((rng.next_u32() % ((w / 4).max(5) as u32)) as i32) - (w / 8);

        for y in 0..h {
            for x in 0..w {
                let idx = (y as usize) * usize::from(width) + (x as usize);

                // Double-stage domain warping -> natural curving bays, oxbows, asymmetric islands
                let dwx = ((horiz_warp.fbm(x, y, warp_p, 2) * i64::from(warp_amp)) / 1000) as i32;
                let dwy = ((vert_warp.fbm(x, y, warp_p, 2) * i64::from(warp_amp)) / 1000) as i32;
                let wx = x + dwx;
                let wy = y + dwy;

                let cont = continental.fbm(wx, wy, macro_p, 4); // [-1000, 1000]
                let eros = erosion.fbm(x, y, biome_p, 3); // [-1000, 1000]
                let temp = temperature.fbm(x, y, biome_p, 3); // [-1000, 1000]
                let humid = humidity.fbm(wx, wy, biome_p, 3); // [-1000, 1000]

                // Forest density driven by humidity + mild continental elevation (Minecraft woodland biome!)
                // Normalized to true multi-octave fBm spread (~[-520, +520]) for rich organic woodlines.
                let raw_forest = humid + (cont / 4) - (temp / 3);
                let f_byte = (((raw_forest + 520) * 255) / 1040).clamp(0, 255) as u8;
                forest_density[idx] = f_byte;

                // Minecraft Multi-Noise Climate -> Land Biome Classifier
                let classify_land =
                    |c_v: i64, e_v: i64, t_v: i64, h_v: i64, fb: u8| -> TileTypeId {
                        if fb >= 166 && h_v > 20 {
                            TileTypeId::ForestFloor
                        } else if t_v > 220 && h_v < -110 {
                            TileTypeId::Sand // Sun-baked Mediterranean steppe / dune patch
                        } else if e_v > 240 || (t_v > 100 && h_v < -90) || c_v > 360 {
                            TileTypeId::Dirt // Rocky highland plateau / dry ochre hills
                        } else {
                            TileTypeId::Grass // Fertile Mediterranean meadow
                        }
                    };

                // Elliptical distance from offset basin center
                let edx = ((wx - hub_col) * ecc_x) / 100;
                let edy = ((wy - hub_row) * ecc_y) / 100;
                let dist_basin = isqrt_i32(edx * edx + edy * edy);

                let tile = match map_type {
                    MapType::Highland => {
                        // Rolling continental highlands with organic ridged lakes & forested valleys
                        let river_val = river_primary.fbm(wx, wy, river_p, 3).abs();
                        let is_lake = cont < -280 || (river_val < 18 && cont < -60);
                        if is_lake {
                            if eros > 160 && cont > -340 {
                                TileTypeId::Shallows
                            } else {
                                TileTypeId::Water
                            }
                        } else {
                            classify_land(cont, eros + 70, temp, humid, f_byte)
                        }
                    }
                    MapType::Inland => {
                        // Original AoE 1 "Binnenland": expansive fertile land, 1-2 small organic lakes, rich woods!
                        if cont < -325 {
                            TileTypeId::Water
                        } else {
                            classify_land(
                                cont,
                                eros,
                                temp - 35,
                                humid + 65,
                                f_byte.saturating_add(14),
                            )
                        }
                    }
                    MapType::HillCountry => {
                        // Original AoE 1 "Hügelland": dramatic dry ochre plateaus, lush green valleys, rare oases!
                        if cont < -400 && humid > 60 {
                            TileTypeId::Water
                        } else {
                            classify_land(cont + 90, eros + 145, temp + 95, humid - 45, f_byte)
                        }
                    }
                    MapType::Coastal => {
                        // Free 360-degree domain-warped coastline with bays, headlands & barrier islets
                        let proj = ((i64::from(wx - cx) * dir_cos + i64::from(wy - cy) * dir_sin)
                            >> NOISE_SHIFT) as i32;
                        let sea_line = (w / 7) + ((cont * i64::from(w / 5)) / 1000) as i32;
                        if proj > sea_line && cont < 380 {
                            TileTypeId::Water
                        } else {
                            classify_land(cont, eros, temp, humid, f_byte)
                        }
                    }
                    MapType::Continental => {
                        // Asymmetric domain-warped super-continent ringed by navigable sea + outer islets
                        let edge_r = (w * 39 / 100) + ((cont * i64::from(w / 6)) / 1000) as i32;
                        if (dist_basin > edge_r && cont < 420)
                            || (cont < -520 && dist_basin < edge_r / 2)
                        {
                            TileTypeId::Water
                        } else {
                            classify_land(cont, eros, temp, humid, f_byte)
                        }
                    }
                    MapType::Mediterranean => {
                        // Irregular inland sea with peninsulas, deep coves & rocky central islets!
                        let sea_r = (w * 24 / 100) + ((cont * i64::from(w / 8)) / 1000) as i32;
                        let inner_isle = dist_basin < (w / 10) && cont > 290;
                        if dist_basin < sea_r && !inner_isle {
                            TileTypeId::Water
                        } else {
                            classify_land(cont, eros, temp + 70, humid, f_byte)
                        }
                    }
                    MapType::Islands => {
                        // True Perlin Archipelago! Organic islands of varying sizes, bays & straits.
                        // Edge fade keeps ocean along borders so islands feel genuine and navigable.
                        let edge_dist = x.min(y).min(w - 1 - x).min(h - 1 - y);
                        let border_penalty = if edge_dist < 5 {
                            i64::from(5 - edge_dist) * 85
                        } else {
                            0
                        };
                        let arch_val = cont + (eros / 4) - border_penalty;
                        if arch_val > 12 {
                            classify_land(cont, eros, temp + 30, humid + 35, f_byte)
                        } else {
                            TileTypeId::Water
                        }
                    }
                    MapType::Rivers => {
                        // TRUE Minecraft-style Ridged Zero-Contour River Networks!
                        // Zero geometric '+' or 'X' — crisp, meandering rivers, forks & natural fords!
                        let r1 = river_primary.fbm(wx, wy, river_p, 3).abs();
                        let r2 = river_branch.fbm(wx, wy, (river_p * 82) / 100, 3).abs();

                        // River width breathes naturally between narrow rapids (4-6 tiles) and wider pools (8-10 tiles)
                        let main_w = 24 + ((eros + 500).clamp(0, 1000) * 18) / 1000;
                        let branch_w = 19;
                        let in_main = r1 < main_w;
                        let in_branch = has_tributary && r2 < branch_w && cont < 80;

                        if in_main || in_branch {
                            // Natural rocky/sandy Shallows fords where erosion hits crossing bands!
                            let is_ford =
                                (eros > 165 && eros < 255) || (eros < -175 && eros > -265);
                            if is_ford {
                                TileTypeId::Shallows
                            } else {
                                TileTypeId::Water
                            }
                        } else {
                            // Extra lush fertile riverbanks near water
                            let near_bank =
                                r1 < main_w + 35 || (has_tributary && r2 < branch_w + 28);
                            let h_boost = if near_bank { humid + 110 } else { humid };
                            classify_land(cont, eros, temp, h_boost, f_byte)
                        }
                    }
                    MapType::Narrows => {
                        // Original AoE 1 "Engpass": Two large continents divided by an angled Perlin sea strait
                        // with 2 well-separated narrow land/shallows chokepoint crossings!
                        let across = ((i64::from(wx - cx) * dir_cos + i64::from(wy - cy) * dir_sin)
                            >> NOISE_SHIFT) as i32;
                        let along = ((i64::from(wx - cx) * (-dir_sin)
                            + i64::from(wy - cy) * dir_cos)
                            >> NOISE_SHIFT) as i32;
                        let strait_half_w = (w / 10).max(5) + ((cont * 4) / 1000) as i32;
                        let bridge_a = bridge_offset - (w * 18 / 100);
                        let bridge_b = bridge_offset + (w * 20 / 100);
                        let on_bridge =
                            (along - bridge_a).abs() <= 3 || (along - bridge_b).abs() <= 2;
                        if across.abs() < strait_half_w {
                            if on_bridge {
                                if across.abs() <= 2 {
                                    TileTypeId::Shallows
                                } else {
                                    TileTypeId::Sand
                                }
                            } else {
                                TileTypeId::Water
                            }
                        } else {
                            classify_land(cont, eros, temp, humid, f_byte)
                        }
                    }
                };
                tiles[idx] = tile;

                // Discrete AoE 1 Hills & Plateaus (elevation 0..=3) driven by continental + erosion!
                if !matches!(tile, TileTypeId::Water | TileTypeId::Shallows) {
                    let hill_score = cont + (eros / 2);
                    let elev: u8 = match map_type {
                        MapType::HillCountry => {
                            if hill_score > 350 {
                                3
                            } else if hill_score > 165 {
                                2
                            } else {
                                u8::from(hill_score > -10)
                            }
                        }
                        MapType::Highland => {
                            if hill_score > 410 {
                                3
                            } else if hill_score > 220 {
                                2
                            } else {
                                u8::from(hill_score > 65)
                            }
                        }
                        MapType::Islands => u8::from(hill_score > 270),
                        _ => {
                            if hill_score > 440 {
                                3
                            } else if hill_score > 280 {
                                2
                            } else {
                                u8::from(hill_score > 135)
                            }
                        }
                    };
                    elevation[idx] = elev;
                }
            }
        }

        // Smooth isolated 1-tile water puddles & tiny 1-tile land specks (cellular automata polish!)
        let smoothed = smooth_terrain(&tiles, width, height);
        tiles = smoothed;

        // Natural Shoreline Pass: paint organic sandy beaches along Water edges
        let pre_beach = tiles.clone();
        for y in 1..(h - 1) {
            for x in 1..(w - 1) {
                let idx = (y as usize) * usize::from(width) + (x as usize);
                if matches!(pre_beach[idx], TileTypeId::Water | TileTypeId::Shallows) {
                    elevation[idx] = 0;
                    continue;
                }
                let mut water_neighbors = 0;
                for (ox, oy) in [
                    (-1, 0),
                    (1, 0),
                    (0, -1),
                    (0, 1),
                    (-1, -1),
                    (1, 1),
                    (-1, 1),
                    (1, -1),
                ] {
                    let n_idx = ((y + oy) as usize) * usize::from(width) + ((x + ox) as usize);
                    if pre_beach[n_idx] == TileTypeId::Water {
                        water_neighbors += 1;
                    }
                }
                if water_neighbors >= 1 {
                    tiles[idx] = TileTypeId::Sand;
                    forest_density[idx] = forest_density[idx].min(90);
                    elevation[idx] = 0;
                }
            }
        }

        // Enforce AoE 1 smooth ramp continuity: |elev(a) - elev(b)| <= 1 across all neighbors,
        // and keep water/shallows strictly at 0.
        elevation = smooth_elevation(&elevation, &tiles, width, height);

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

        // Compute fair, organic, well-spaced spawns using Max-Min Best-Candidate sampling!
        map.spawn_candidates = map.compute_organic_spawns(8, rng);
        // Flatten gentle buildable terraces around every candidate spawn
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
