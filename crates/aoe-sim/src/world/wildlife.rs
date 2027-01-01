use super::{
    EntityId, Fixed, FixedVec2, PlayerId, RngCore, SimWorld, SoundEvent, SoundId, SpriteId,
    TileCoord, UnitKind, UnitOrder, UnitStance,
};

impl SimWorld {
    /// Authentic AoE 1 (1997 `EMPIRES.DAT` `p+72`) carcass meat decay at 20 Hz.
    ///
    /// Decay starts immediately upon animal death (`is_huntable && !alive`):
    /// - Gazelle: 0.30 food/s (15 milli-food/tick -> 150 food rots in 500 s)
    /// - Elephant: 0.20 food/s (10 milli-food/tick -> 300 food rots in 1500 s)
    /// - Lion / Alligator: 1.00 food/s (50 milli-food/tick -> 100 food rots in 100 s)
    pub(super) fn step_carcass_decay(&mut self) {
        let mut depleted: Vec<EntityId> = Vec::new();
        for res in self.resources.values_mut() {
            if !res.is_huntable || res.alive || res.remaining == 0 {
                continue;
            }
            let rate_milli: u16 = match res.sprite {
                SpriteId::ResourceGazelle => 15,
                SpriteId::ResourceElephant => 10,
                SpriteId::ResourceLion | SpriteId::ResourceCrocodile => 50,
                _ => 0,
            };
            if rate_milli == 0 {
                continue;
            }
            let total = u32::from(res.decay_milli_accum) + u32::from(rate_milli);
            let lost = total / 1_000;
            res.decay_milli_accum = (total % 1_000) as u16;
            if lost > 0 {
                res.remaining = res.remaining.saturating_sub(lost);
                if res.remaining == 0 {
                    res.decay_milli_accum = 0;
                    depleted.push(res.id);
                }
            }
        }
        if !depleted.is_empty() {
            self.resolve_depletion(depleted);
        }
    }

    pub(super) fn advance_wildlife(&mut self) -> Vec<SoundEvent> {
        // 0b. Live Wildlife AI: fleeing Gazelles, counter-attacking Elephants, gentle grazing
        let mut wildlife_damage_events: Vec<(EntityId, EntityId, i32, TileCoord)> = Vec::new();
        let mut wildlife_sound_events: Vec<(SoundId, TileCoord, Option<PlayerId>)> = Vec::new();
        let hunt_ids: Vec<EntityId> = self
            .resources
            .values()
            .filter(|r| r.is_huntable && r.alive)
            .map(|r| r.id)
            .collect();
        for hid in hunt_ids {
            let Some((sprite, cur_pos, cur_tile, hp, max_hp, flee_t, aggro_u, act_t)) =
                self.resources.get(&hid).map(|r| {
                    (
                        r.sprite,
                        r.pos,
                        r.tile,
                        r.hp,
                        r.max_hp,
                        r.flee_target,
                        r.aggro_unit_id,
                        r.action_timer,
                    )
                })
            else {
                continue;
            };
            if act_t > 0
                && let Some(r) = self.resources.get_mut(&hid)
            {
                r.action_timer -= 1;
            }

            // Lion & Crocodile proactive predator AI (scans 4 tiles for nearby land units & bites for 3 dmg)
            if matches!(sprite, SpriteId::ResourceLion | SpriteId::ResourceCrocodile) {
                let mut target_uid = aggro_u.filter(|id| {
                    self.units.get(id).is_some_and(|u| {
                        !u.kind.is_naval() && cur_pos.distance(u.pos) <= Fixed::from_int(7)
                    })
                });
                if target_uid.is_none() {
                    target_uid = self
                        .units
                        .values()
                        .filter(|u| {
                            !u.kind.is_naval() && cur_pos.distance(u.pos) <= Fixed::from_int(4)
                        })
                        .min_by_key(|u| (cur_pos.distance(u.pos), u.id))
                        .map(|u| u.id);
                    if let Some(tid) = target_uid
                        && let Some(r) = self.resources.get_mut(&hid)
                    {
                        r.aggro_unit_id = Some(tid);
                    }
                }
                if let Some(tuid) = target_uid
                    && let Some((tpos, ttile)) =
                        self.units.get(&tuid).map(|u| (u.pos, u.pos.to_tile()))
                {
                    let fdir = Self::iso_facing_dir(
                        tpos.x.raw() - cur_pos.x.raw(),
                        tpos.y.raw() - cur_pos.y.raw(),
                    );
                    if cur_pos.distance(tpos) <= Fixed::from_milli(1_350) {
                        if let Some(r) = self.resources.get_mut(&hid) {
                            r.facing_dir = fdir;
                            r.anim_state = 2;
                            if r.action_timer == 0 {
                                r.action_timer = 24;
                                wildlife_damage_events.push((hid, tuid, 3, ttile));
                                wildlife_sound_events.push((SoundId::LionAttack, ttile, None));
                            }
                        }
                    } else {
                        // Authentic EMPIRES.DAT speeds at 20 Hz:
                        // Alligator/Crocodile = 0.50 tiles/s (25 milli/tick — much slower than Villager 55!)
                        // Lion = 1.10 tiles/s (55 milli/tick — matches Villager speed)
                        let chase_spd = if sprite == SpriteId::ResourceCrocodile {
                            Fixed::from_milli(25)
                        } else {
                            Fixed::from_milli(55)
                        };
                        let (next_pos, _) = cur_pos.step_toward(tpos, chase_spd);
                        let next_tile = next_pos.to_tile();
                        if self.map.is_walkable(next_tile)
                            && let Some(r) = self.resources.get_mut(&hid)
                        {
                            r.pos = next_pos;
                            r.tile = next_tile;
                            r.facing_dir = fdir;
                            // Authentic 1997 Lion Run (`SLP 528 r_lion`, state 4) while chasing prey!
                            r.anim_state = if sprite == SpriteId::ResourceLion {
                                4
                            } else {
                                1
                            };
                        }
                    }
                    continue;
                }
            }

            // Elephant counter-attack against provoking hunter
            if sprite == SpriteId::ResourceElephant
                && let Some(target_uid) = aggro_u
            {
                let target_info = self
                    .units
                    .get(&target_uid)
                    .map(|u| (u.pos, u.pos.to_tile()));
                if let Some((tpos, ttile)) = target_info
                    && cur_pos.distance(tpos) <= Fixed::from_int(10)
                {
                    let fdir = Self::iso_facing_dir(
                        tpos.x.raw() - cur_pos.x.raw(),
                        tpos.y.raw() - cur_pos.y.raw(),
                    );
                    if cur_pos.distance(tpos) <= Fixed::from_milli(1_650) {
                        if let Some(r) = self.resources.get_mut(&hid) {
                            r.facing_dir = fdir;
                            r.anim_state = 2; // Attack swipe
                            if r.action_timer == 0 {
                                r.action_timer = 22;
                                wildlife_damage_events.push((hid, target_uid, 8, ttile));
                                wildlife_sound_events.push((SoundId::AttackHit, ttile, None));
                            }
                        }
                    } else {
                        // Authentic EMPIRES.DAT Elephant speed: 1.00 tiles/s -> 50 milli/tick at 20 Hz
                        let (next_pos, _) = cur_pos.step_toward(tpos, Fixed::from_milli(50));
                        let next_tile = next_pos.to_tile();
                        if self.map.is_walkable(next_tile)
                            && let Some(r) = self.resources.get_mut(&hid)
                        {
                            r.pos = next_pos;
                            r.tile = next_tile;
                            r.facing_dir = fdir;
                            // Authentic 1997 Lion Run (`SLP 528 r_lion`, state 4) while chasing prey!
                            r.anim_state = if sprite == SpriteId::ResourceLion {
                                4
                            } else {
                                1
                            };
                        }
                    }
                    continue;
                } else if let Some(r) = self.resources.get_mut(&hid) {
                    r.aggro_unit_id = None;
                    r.anim_state = 0;
                }
            }

            // Fleeing or calmly strolling toward flee_target
            if let Some(ft) = flee_t {
                let target_pos = FixedVec2::tile_center(ft);
                let spd = if hp < max_hp && sprite == SpriteId::ResourceGazelle {
                    Fixed::from_milli(55) // Authentic EMPIRES.DAT Gazelle: 1.10 tiles/s -> 55 milli/tick
                } else if sprite == SpriteId::ResourceCrocodile {
                    Fixed::from_milli(16) // Slow shoreline crawl
                } else {
                    Fixed::from_milli(22) // Calm grazing stroll
                };
                let fdir = Self::iso_facing_dir(
                    target_pos.x.raw() - cur_pos.x.raw(),
                    target_pos.y.raw() - cur_pos.y.raw(),
                );
                let (next_pos, arrived) = cur_pos.step_toward(target_pos, spd);
                let next_tile = next_pos.to_tile();
                if arrived || !self.map.is_walkable(next_tile) {
                    if let Some(r) = self.resources.get_mut(&hid) {
                        if self.map.is_walkable(next_tile) {
                            r.pos = next_pos;
                            r.tile = next_tile;
                        }
                        r.flee_target = None;
                        r.anim_state = 0;
                    }
                } else if let Some(r) = self.resources.get_mut(&hid) {
                    r.pos = next_pos;
                    r.tile = next_tile;
                    r.facing_dir = fdir;
                    // Authentic 1997 Gazelle Leap (`SLP 480`, state 4) when fleeing wounded; calm Walk (`SLP 478`/`680`, state 1) when strolling!
                    r.anim_state = if hp < max_hp && sprite == SpriteId::ResourceGazelle {
                        4
                    } else {
                        1
                    };
                }
            } else if (self.tick + u64::from(hid) * 7).is_multiple_of(110) {
                let being_hunted = self.units.values().any(
                    |u| matches!(u.order, UnitOrder::Gather { resource_id } if resource_id == hid),
                );
                if !being_hunted {
                    let dx = (self.rng.next_u32() % 5) as i32 - 2;
                    let dy = (self.rng.next_u32() % 5) as i32 - 2;
                    let cand = self
                        .map
                        .clamp_tile(TileCoord::new(cur_tile.x + dx, cur_tile.y + dy));
                    if (dx != 0 || dy != 0)
                        && self.map.is_walkable(cand)
                        && let Some(r) = self.resources.get_mut(&hid)
                    {
                        r.flee_target = Some(cand);
                    }
                }
            } else if let Some(r) = self.resources.get_mut(&hid) {
                r.anim_state = 0;
            }
        }

        // Apply wildlife attack damage & authentic AoE 1 auto-retaliation (villagers & idle soldiers fight back!)
        for (attacker_rid, target_uid, dmg, hit_tile) in wildlife_damage_events {
            if let Some(v_owner) = self.units.get(&target_uid).map(|u| u.owner) {
                if self.players.get(&v_owner).is_some_and(|p| p.god_mode) {
                    continue;
                }
                let killed = if let Some(tu) = self.units.get_mut(&target_uid) {
                    tu.hp -= dmg;
                    let dead = tu.hp <= 0;
                    if !dead {
                        if tu.kind == UnitKind::Villager
                            && !matches!(tu.order, UnitOrder::Gather { resource_id } if resource_id == attacker_rid)
                            && !matches!(tu.order, UnitOrder::Attack { target_id } if target_id == attacker_rid)
                        {
                            tu.order = UnitOrder::Gather {
                                resource_id: attacker_rid,
                            };
                            tu.path.clear();
                        } else if tu.kind != UnitKind::Villager
                            && tu.kind != UnitKind::Priest
                            && tu.stance != UnitStance::NoAttack
                            && matches!(tu.order, UnitOrder::Idle)
                        {
                            tu.order = UnitOrder::Attack {
                                target_id: attacker_rid,
                            };
                            tu.path.clear();
                        }
                    }
                    dead
                } else {
                    false
                };
                if killed && let Some(dead_u) = self.units.remove(&target_uid) {
                    self.spawn_corpse(&dead_u);
                    wildlife_sound_events.push((SoundId::UnitDeath, hit_tile, Some(v_owner)));
                    if let Some(v) = self.players.get_mut(&v_owner) {
                        v.units_lost += 1;
                    }
                }
            }
        }

        wildlife_sound_events
    }
}
