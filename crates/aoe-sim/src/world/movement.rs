use super::{
    BTreeMap, EntityId, Fixed, FixedVec2, IsoMap, SimWorld, TileCoord, Unit, UnitOrder,
    angle_to_offset, isqrt_i64,
};

impl SimWorld {
    /// Deterministic O(N) fixed-point soft separation so units never stack invisibly on one pixel.
    /// Walking units only receive lateral separation (never pushed backward) so they never get stuck!
    pub(super) fn apply_unit_separation(&mut self) {
        const MIN_SEP: i64 = 560; // ~0.56 tiles
        const MAX_PUSH: i64 = 26; // max milli-tiles per tick

        let mut grid: BTreeMap<(i32, i32), Vec<EntityId>> = BTreeMap::new();
        for u in self.units.values() {
            let t = u.pos.to_tile();
            grid.entry((t.x, t.y)).or_default().push(u.id);
        }

        let ids: Vec<EntityId> = self.units.keys().copied().collect();
        let mut nudges: Vec<(EntityId, i64, i64)> = Vec::new();
        for uid in ids {
            let Some(u) = self.units.get(&uid) else {
                continue;
            };
            let is_naval = u.kind.is_naval();
            let u_tile = u.pos.to_tile();
            let mut push_x: i64 = 0;
            let mut push_y: i64 = 0;

            for dy in -1..=1 {
                for dx in -1..=1 {
                    let Some(bucket) = grid.get(&(u_tile.x + dx, u_tile.y + dy)) else {
                        continue;
                    };
                    for &oid in bucket {
                        if oid == uid {
                            continue;
                        }
                        let Some(o) = self.units.get(&oid) else {
                            continue;
                        };
                        if o.kind.is_naval() != is_naval {
                            continue;
                        }
                        let mut rx = u.pos.x.raw() - o.pos.x.raw();
                        let mut ry = u.pos.y.raw() - o.pos.y.raw();
                        if rx == 0 && ry == 0 {
                            // Deterministic tie-breaker when two units spawned on exact same spot
                            let angle =
                                ((uid.wrapping_mul(73) ^ oid.wrapping_mul(31)) % 360) as i32;
                            let (ax, ay) = angle_to_offset(angle, 10);
                            rx = i64::from(ax) * 10;
                            ry = i64::from(ay) * 10;
                        }
                        let dist_sq = rx.saturating_mul(rx) + ry.saturating_mul(ry);
                        if dist_sq < MIN_SEP * MIN_SEP {
                            let dist = isqrt_i64(dist_sq).max(1);
                            let overlap = MIN_SEP - dist;
                            let strength = (overlap * 28) / MIN_SEP;
                            push_x += (rx * strength) / dist;
                            push_y += (ry * strength) / dist;
                        }
                    }
                }
            }

            if push_x == 0 && push_y == 0 {
                continue;
            }
            // Anti-stuck rule: walking units keep only the lateral component (never pushed backward!)
            if !u.path.is_empty()
                && let Some(&wp) = u.path.first()
            {
                let wp_pos = FixedVec2::tile_center(wp);
                let fx = wp_pos.x.raw() - u.pos.x.raw();
                let fy = wp_pos.y.raw() - u.pos.y.raw();
                let f_len_sq = fx * fx + fy * fy;
                if f_len_sq > 0 {
                    let dot = push_x * fx + push_y * fy;
                    if dot < 0 {
                        push_x -= (dot * fx) / f_len_sq;
                        push_y -= (dot * fy) / f_len_sq;
                    }
                }
                push_x /= 2;
                push_y /= 2;
            }
            let mag_sq = push_x * push_x + push_y * push_y;
            if mag_sq > MAX_PUSH * MAX_PUSH {
                let mag = isqrt_i64(mag_sq).max(1);
                push_x = (push_x * MAX_PUSH) / mag;
                push_y = (push_y * MAX_PUSH) / mag;
            }
            if push_x != 0 || push_y != 0 {
                nudges.push((uid, push_x, push_y));
            }
        }

        for (uid, dx, dy) in nudges {
            if let Some(u) = self.units.get(&uid) {
                let is_naval = u.kind.is_naval();
                let np = FixedVec2::new(
                    Fixed::from_milli(u.pos.x.raw() + dx),
                    Fixed::from_milli(u.pos.y.raw() + dy),
                );
                let nt = np.to_tile();
                if self.map.is_traversable(nt, is_naval)
                    && let Some(u_mut) = self.units.get_mut(&uid)
                {
                    u_mut.pos = np;
                }
            }
        }
    }

    /// Deterministic 8-way isometric screen compass direction (`0=E, 1=SE, 2=S, 3=SW, 4=W, 5=NW, 6=N, 7=NE`).
    /// Accounts for the exact 2:1 isometric projection (`screen_x ∝ 2*(dx-dy)`, `screen_y ∝ dx+dy`)
    /// so every cardinal and diagonal tile step faces its true on-screen visual direction.
    pub(super) fn iso_facing_dir(dx: i64, dy: i64) -> u8 {
        let horiz = (dx - dy) * 2;
        let vert = dx + dy;
        let abs_h = horiz.abs();
        let abs_v = vert.abs();
        if abs_h * 5 > abs_v * 12 {
            if horiz >= 0 { 0 } else { 4 }
        } else if abs_v * 5 > abs_h * 12 {
            if vert >= 0 { 2 } else { 6 }
        } else if horiz >= 0 {
            if vert >= 0 { 1 } else { 7 }
        } else if vert >= 0 {
            3
        } else {
            5
        }
    }

    pub(super) fn face_toward(unit: &mut Unit, target: FixedVec2) {
        let dx = target.x.raw() - unit.pos.x.raw();
        let dy = target.y.raw() - unit.pos.y.raw();
        let horiz = dx - dy;
        let vert = dx + dy;
        if horiz < -5 {
            unit.facing_left = true;
        } else if horiz > 5 {
            unit.facing_left = false;
        }
        if horiz.abs() > 5 || vert.abs() > 5 {
            unit.facing_dir = Self::iso_facing_dir(dx, dy);
        }
    }

    pub(super) fn advance_along_path(unit: &mut Unit, speed: Fixed, map: &IsoMap) {
        if let Some(&next_tile) = unit.path.first() {
            let target_pos = FixedVec2::tile_center(next_tile);
            Self::face_toward(unit, target_pos);
            // Authentic AoE 1 Hill Slope Movement: climbing uphill slows land units (~68%), downhill slightly faster (~112%).
            let eff_speed = if unit.kind.is_naval() {
                speed
            } else {
                let cur_e = map.elevation_at(unit.pos.to_tile());
                let nxt_e = map.elevation_at(next_tile);
                match nxt_e.cmp(&cur_e) {
                    std::cmp::Ordering::Greater => {
                        Fixed::from_milli(((speed.raw() * 68) / 100).max(18))
                    }
                    std::cmp::Ordering::Less => Fixed::from_milli((speed.raw() * 112) / 100),
                    std::cmp::Ordering::Equal => speed,
                }
            };
            let (new_pos, arrived) = unit.pos.step_toward(target_pos, eff_speed);
            unit.pos = new_pos;
            if arrived {
                unit.path.remove(0);
            }
        }
    }

    pub(super) fn resolve_transports(
        &mut self,
        board_events: Vec<(EntityId, EntityId)>,
        unload_events: Vec<(EntityId, TileCoord)>,
    ) {
        // 1b. Apply Transport Ship Boarding & Unloading
        for (uid, transport_id) in board_events {
            let aboard_arts = self
                .artifacts
                .values()
                .filter(|a| a.aboard_transport_id == Some(transport_id))
                .count();
            if let Some(t) = self.units.get(&transport_id)
                && t.passengers.len() + aboard_arts
                    < self.effective_transport_capacity(t.owner, t.kind)
                && let Some(mut passenger) = self.units.remove(&uid)
            {
                passenger.order = UnitOrder::Idle;
                passenger.path.clear();
                if let Some(t_mut) = self.units.get_mut(&transport_id) {
                    t_mut.passengers.push(passenger);
                }
            }
        }
        for (transport_id, target) in unload_events {
            let Some(ship_tile) = self.units.get(&transport_id).map(|t| t.pos.to_tile()) else {
                continue;
            };
            // Hard coastal invariant: passengers MUST disembark onto walkable land directly
            // beside the ship's actual position (<= 2 tiles) — never teleported to a distant target!
            let mut best_shore: Option<(i32, TileCoord)> = None;
            for dy in -2..=2 {
                for dx in -2..=2 {
                    let cand = TileCoord::new(ship_tile.x + dx, ship_tile.y + dy);
                    if self.map.is_walkable(cand) {
                        let d2_to_target = (cand.x - target.x).pow(2) + (cand.y - target.y).pow(2);
                        if best_shore.is_none_or(|(bd, bt)| {
                            d2_to_target < bd
                                || (d2_to_target == bd && (cand.y, cand.x) < (bt.y, bt.x))
                        }) {
                            best_shore = Some((d2_to_target, cand));
                        }
                    }
                }
            }
            let Some((_, drop_tile)) = best_shore else {
                // No walkable shore beside the ship -> keep passengers & artifacts safely aboard.
                continue;
            };
            let inland_dest = if self.map.is_walkable(target)
                && (drop_tile.x - target.x)
                    .abs()
                    .max((drop_tile.y - target.y).abs())
                    > 2
            {
                Some(target)
            } else {
                None
            };
            let passengers = self
                .units
                .get_mut(&transport_id)
                .map_or_else(Vec::new, |t| std::mem::take(&mut t.passengers));
            for mut p_unit in passengers {
                p_unit.pos = FixedVec2::tile_center(drop_tile);
                p_unit.guard_pos = p_unit.pos;
                if let Some(dest) = inland_dest {
                    p_unit.path = self.map.find_path(drop_tile, dest);
                    p_unit.order = if p_unit.path.is_empty() {
                        UnitOrder::Idle
                    } else {
                        UnitOrder::MoveTo { target: dest }
                    };
                } else {
                    p_unit.order = UnitOrder::Idle;
                    p_unit.path.clear();
                }
                self.units.insert(p_unit.id, p_unit);
            }
            // Also disembark any Ancient Artifacts embarked aboard this Transport Ship!
            let aboard_art_ids: Vec<EntityId> = self
                .artifacts
                .values()
                .filter(|a| a.aboard_transport_id == Some(transport_id))
                .map(|a| a.id)
                .collect();
            for aid in aboard_art_ids {
                let art_path =
                    inland_dest.map_or_else(Vec::new, |dest| self.map.find_path(drop_tile, dest));
                if let Some(art) = self.artifacts.get_mut(&aid) {
                    art.aboard_transport_id = None;
                    art.board_transport_id = None;
                    art.tile = drop_tile;
                    art.pos = FixedVec2::tile_center(drop_tile);
                    art.path = art_path;
                    art.target_tile = if art.path.is_empty() {
                        None
                    } else {
                        inland_dest
                    };
                    art.moving = !art.path.is_empty();
                }
            }
        }
    }
}
