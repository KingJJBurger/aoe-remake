use super::{
    BuildingKind, CORPSE_DECAY_TICKS, CivilizationId, Corpse, EntityId, Fixed, FixedVec2, Hit,
    PROJECTILE_SPEED_PER_TICK, PlayerId, Projectile, ProjectileKind, ProjectileSpawn, RngCore,
    RubbleMarker, SimWorld, SoundEvent, SoundId, SpriteId, TechId, TickEvents, TileCoord, Unit,
    UnitAnimState, UnitKind, UnitOrder, UnitStance, building_stats, civ_attack_cooldown,
    civ_unit_max_hp, civ_unit_speed, damage_vs_building, resolve_class_damage, tower_stats,
    unit_accuracy_pct, unit_armor_for_class, unit_attack_classes, unit_attack_frame_delay_ticks,
    unit_base_armor, unit_conversion_resistance, unit_stats, unit_upgrade_bonuses,
};

impl SimWorld {
    #[must_use]
    pub fn effective_unit_max_hp(&self, owner: PlayerId, kind: UnitKind) -> i32 {
        let base = unit_stats(kind).max_hp;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        let mut hp = civ_unit_max_hp(p.civ, kind, base + upg.hp_bonus);
        if kind == UnitKind::Swordsman && p.civ == CivilizationId::Choson && upg.tier >= 2 {
            hp += 80;
        }
        if kind == UnitKind::Villager && p.has_tech(TechId::Jihad) {
            hp += 40;
        }
        // The scythe upgrade's 120 HP already include its required Nobility.
        if p.has_tech(TechId::Nobility)
            && !(kind == UnitKind::Chariot && p.has_tech(TechId::ScytheChariot))
            && matches!(
                kind,
                UnitKind::Scout
                    | UnitKind::Cavalry
                    | UnitKind::CamelRider
                    | UnitKind::Chariot
                    | UnitKind::ChariotArcher
                    | UnitKind::HorseArcher
            )
        {
            hp = (hp * 115) / 100;
        }
        if kind == UnitKind::Priest {
            if p.has_tech(TechId::Mysticism) {
                hp *= 2;
            }
            if p.hoyohoyo_active {
                hp = hp.max(600);
            }
        }
        hp
    }

    #[must_use]
    pub fn effective_unit_speed(&self, owner: PlayerId, kind: UnitKind) -> Fixed {
        let base = unit_stats(kind).speed_per_tick;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        let with_upg = Fixed::from_milli(base.raw() + upg.speed_milli_bonus);
        let mut spd = civ_unit_speed(p.civ, kind, with_upg);
        if kind == UnitKind::Villager && p.has_tech(TechId::Wheel) {
            spd = Fixed::from_milli(spd.raw() + 35);
        }
        if kind == UnitKind::Villager && p.has_tech(TechId::Jihad) {
            spd = Fixed::from_milli(spd.raw() + 15);
        }
        if kind == UnitKind::Hoplite && p.has_tech(TechId::Aristocracy) {
            spd = Fixed::from_milli(spd.raw() + 13);
        }
        if kind == UnitKind::Priest && p.has_tech(TechId::Polytheism) {
            spd = Fixed::from_milli((spd.raw() * 140) / 100);
        }
        if kind == UnitKind::Priest && p.hoyohoyo_active {
            spd = Fixed::from_milli((spd.raw() * 300) / 100);
        }
        if kind == UnitKind::ChariotArcher && p.upsidflintmobile_active {
            spd = Fixed::from_milli((spd.raw() * 250) / 100);
        }
        spd
    }

    #[must_use]
    pub fn effective_unit_cooldown(&self, owner: PlayerId, kind: UnitKind) -> u16 {
        let base = unit_stats(kind).attack_cooldown_ticks;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upgraded = unit_upgrade_bonuses(kind, &p.techs)
            .cooldown
            .unwrap_or(base);
        let mut cd = civ_attack_cooldown(p.civ, kind, upgraded).max(4);
        if kind == UnitKind::ChariotArcher && p.upsidflintmobile_active {
            cd = (cd / 2).max(4);
        }
        cd
    }

    #[must_use]
    pub fn effective_unit_los(&self, owner: PlayerId, kind: UnitKind) -> u8 {
        let base = unit_stats(kind).line_of_sight;
        let Some(p) = self.players.get(&owner) else {
            return base;
        };
        let upgrade = unit_upgrade_bonuses(kind, &p.techs);
        let range_bonus = self.effective_unit_range(owner, kind).raw()
            - unit_stats(kind).range.raw()
            - upgrade.range_milli_bonus;
        let scout_age_los = if kind == UnitKind::Scout {
            // EMPIRES.DAT effects 95/96/97: Scout gets +2 LOS on Tool, Bronze, and Iron Age!
            (p.age as u8) * 2
        } else {
            0
        };
        base + upgrade.los_bonus
            + scout_age_los
            + (range_bonus.max(0) / 1000) as u8
            + if p.civ == CivilizationId::Macedonian
                && !kind.is_naval()
                && unit_stats(kind).projectile.is_none()
                && kind != UnitKind::Priest
            {
                2
            } else {
                0
            }
    }

    pub(super) fn effective_building_max_hp(&self, owner: PlayerId, kind: BuildingKind) -> i32 {
        let mut hp = building_stats(kind).max_hp;
        if let Some(p) = self.players.get(&owner) {
            if kind == BuildingKind::WatchTower {
                // EMPIRES.DAT units 79/199/69/278: Watch=100, Sentry=150, Guard/Ballista=200 (independent of Alchemy!)
                hp = if p.has_tech(TechId::BallistaTower) || p.has_tech(TechId::GuardTower) {
                    200
                } else if p.has_tech(TechId::SentryTower) {
                    150
                } else {
                    100
                };
                if p.civ == CivilizationId::Babylonian {
                    hp *= 2;
                }
            }
            if kind == BuildingKind::StoneWall {
                if p.has_tech(TechId::MediumWall) {
                    hp += 100;
                }
                if p.has_tech(TechId::FortifiedWall) {
                    hp += 100;
                }
                if matches!(p.civ, CivilizationId::Babylonian | CivilizationId::Shang) {
                    hp *= 2;
                }
            }
            if p.has_tech(TechId::Architecture) {
                hp = (hp * 120) / 100;
            }
        }
        hp
    }

    pub(super) fn spawn_corpse(&mut self, unit: &Unit) {
        let cid = self.alloc_id();
        let duration = if unit.kind.is_naval() {
            150
        } else {
            CORPSE_DECAY_TICKS
        };
        self.corpses.insert(
            cid,
            Corpse {
                id: cid,
                owner: unit.owner,
                kind: unit.kind,
                sprite: SpriteId::from(unit.kind),
                pos: unit.pos,
                facing_left: unit.facing_left,
                remaining_ticks: duration,
                max_ticks: duration,
            },
        );
    }

    pub(super) fn entity_tile(&self, id: EntityId) -> Option<TileCoord> {
        if let Some(u) = self.units.get(&id) {
            return Some(u.pos.to_tile());
        }
        if let Some(b) = self.buildings.get(&id) {
            return Some(b.tile);
        }
        self.resources.get(&id).map(|r| r.tile)
    }

    pub(super) fn entity_pos(&self, id: EntityId) -> Option<FixedVec2> {
        if let Some(u) = self.units.get(&id) {
            return Some(u.pos);
        }
        if let Some(b) = self.buildings.get(&id) {
            return Some(b.center());
        }
        self.resources.get(&id).map(|r| r.pos)
    }

    pub(super) fn nearest_enemy_unit(
        &self,
        owner: PlayerId,
        from: FixedVec2,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.nearest_enemy_unit_in_band(owner, from, Fixed::ZERO, max_range)
    }

    pub(super) fn nearest_enemy_unit_in_band(
        &self,
        owner: PlayerId,
        from: FixedVec2,
        min_range: Fixed,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.units
            .values()
            .filter(|u| self.are_enemies(owner, u.owner))
            .map(|u| (from.distance(u.pos), u.id))
            .filter(|&(d, _)| d >= min_range && d <= max_range)
            .min_by_key(|&(d, id)| (d, id))
            .map(|(_, id)| id)
    }

    #[inline]
    pub(super) fn unit_min_range(kind: UnitKind) -> Fixed {
        if matches!(kind, UnitKind::Catapult | UnitKind::CatapultTrireme) {
            Fixed::from_milli(2_000) // Authentic 1997 AoE 1 siege minimum range (2 tiles)
        } else {
            Fixed::ZERO
        }
    }

    pub(super) fn nearest_injured_ally(
        &self,
        owner: PlayerId,
        self_id: EntityId,
        from: FixedVec2,
        max_range: Fixed,
    ) -> Option<EntityId> {
        self.units
            .values()
            .filter(|u| u.id != self_id && u.hp < u.max_hp && self.are_allies(owner, u.owner))
            .map(|u| (from.distance(u.pos), u.id))
            .filter(|(d, _)| *d <= max_range)
            .min_by_key(|&(d, id)| (d, id))
            .map(|(_, id)| id)
    }

    #[must_use]
    pub fn effective_unit_attack(&self, owner: PlayerId, kind: UnitKind) -> i32 {
        let mut atk = unit_stats(kind).attack;
        let Some(p) = self.players.get(&owner) else {
            return atk;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        atk += upg.attack_bonus;
        if kind == UnitKind::Slinger {
            atk += i32::from(p.has_tech(TechId::StoneMining))
                + i32::from(p.has_tech(TechId::Siegecraft));
        }
        let is_melee = matches!(
            kind,
            UnitKind::Clubman
                | UnitKind::Axeman
                | UnitKind::Swordsman
                | UnitKind::Hoplite
                | UnitKind::Scout
                | UnitKind::Cavalry
                | UnitKind::Chariot
                | UnitKind::CamelRider
        );
        if is_melee {
            if p.has_tech(TechId::Toolworking) {
                atk += 2;
            }
            if p.has_tech(TechId::Metalworking) {
                atk += 2;
            }
            if p.has_tech(TechId::Metallurgy) {
                atk += 3;
            }
        }
        if kind == UnitKind::Villager && p.has_tech(TechId::Jihad) {
            atk += 7;
        }
        if p.has_tech(TechId::Alchemy)
            && (unit_stats(kind).projectile.is_some()
                || matches!(
                    kind,
                    UnitKind::WarGalley | UnitKind::Trireme | UnitKind::CatapultTrireme
                ))
        {
            atk += 1;
        }
        if p.civ == CivilizationId::Hittite
            && matches!(
                kind,
                UnitKind::Bowman
                    | UnitKind::CompositeBowman
                    | UnitKind::ChariotArcher
                    | UnitKind::HorseArcher
                    | UnitKind::ElephantArcher
            )
        {
            atk += 1;
        }
        if kind == UnitKind::Catapult && p.big_bertha_active {
            atk = (atk * 180) / 100;
        }
        if kind == UnitKind::Catapult && p.jack_be_nimble_active {
            atk = (atk * 130) / 100;
        }
        if kind == UnitKind::CompositeBowman && p.dark_rain_active {
            atk = (atk * 150) / 100;
        }
        atk
    }

    #[must_use]
    pub fn effective_unit_armor(&self, owner: PlayerId, kind: UnitKind, ranged: bool) -> i32 {
        use UnitKind::{
            Axeman, Bowman, CamelRider, Cavalry, Chariot, ChariotArcher, Clubman, CompositeBowman,
            ElephantArcher, Hoplite, HorseArcher, Scout, Slinger, Swordsman, WarElephant,
        };
        let mut arm = unit_stats(kind).armor;
        if let Some(p) = self.players.get(&owner) {
            let upgrade = unit_upgrade_bonuses(kind, &p.techs);
            arm += upgrade.armor_bonus;
            if ranged {
                // Class 3 is independent from melee armor (class 4).
                return match kind {
                    WarElephant if p.has_tech(TechId::ArmoredElephant) => 1,
                    HorseArcher => 2,
                    Cavalry if upgrade.tier > 0 => 1,
                    Clubman | Axeman | Slinger | Swordsman | Hoplite => {
                        let base = if kind == Slinger
                            || (kind == Hoplite && p.civ == CivilizationId::Macedonian)
                        {
                            2
                        } else {
                            0
                        };
                        base + i32::from(p.has_tech(TechId::BronzeShield))
                            + i32::from(p.has_tech(TechId::IronShield))
                            + i32::from(p.has_tech(TechId::TowerShield))
                    }
                    _ => unit_base_armor(kind),
                };
            }
            let line = match kind {
                Clubman | Axeman | Swordsman | Hoplite => {
                    Some([TechId::LeatherArmor, TechId::ScaleArmor, TechId::ChainMail])
                }
                Bowman | CompositeBowman | HorseArcher | ChariotArcher | ElephantArcher => Some([
                    TechId::LeatherArcher,
                    TechId::ScaleArcher,
                    TechId::ChainArcher,
                ]),
                Cavalry | Scout | Chariot | CamelRider | WarElephant => Some([
                    TechId::LeatherCavalry,
                    TechId::ScaleCavalry,
                    TechId::ChainCavalry,
                ]),
                _ => None,
            };
            if let Some(armor) = line {
                arm += 2 * armor.iter().filter(|&&id| p.has_tech(id)).count() as i32;
            }
            if p.civ == CivilizationId::Palmyran && kind == UnitKind::Villager {
                arm += 1;
            }
        }
        arm
    }

    #[must_use]
    pub fn effective_unit_range(&self, owner: PlayerId, kind: UnitKind) -> Fixed {
        let mut r = unit_stats(kind).range;
        let Some(p) = self.players.get(&owner) else {
            return r;
        };
        let upg = unit_upgrade_bonuses(kind, &p.techs);
        r += Fixed::from_milli(upg.range_milli_bonus);
        if kind == UnitKind::Slinger {
            for tech in [TechId::StoneMining, TechId::Siegecraft] {
                if p.has_tech(tech) {
                    r += Fixed::ONE;
                }
            }
        }
        let is_wood_range_unit = matches!(
            kind,
            UnitKind::Bowman
                | UnitKind::CompositeBowman
                | UnitKind::ChariotArcher
                | UnitKind::HorseArcher
                | UnitKind::ElephantArcher
                | UnitKind::WarGalley
                | UnitKind::Trireme
        );
        if is_wood_range_unit {
            if p.has_tech(TechId::Woodworking) {
                r += Fixed::ONE;
            }
            if p.has_tech(TechId::Artisanship) {
                r += Fixed::ONE;
            }
            if p.has_tech(TechId::Craftsmanship) {
                r += Fixed::ONE;
            }
            if p.civ == CivilizationId::Minoan && kind == UnitKind::CompositeBowman {
                r += Fixed::from_int(2);
            }
        }
        if kind == UnitKind::Priest {
            if p.civ == CivilizationId::Egyptian {
                r += Fixed::from_int(3);
            }
            if p.has_tech(TechId::Afterlife) {
                r += Fixed::from_int(3);
            }
        }
        if p.civ == CivilizationId::Hittite
            && matches!(
                kind,
                UnitKind::WarGalley | UnitKind::Trireme | UnitKind::CatapultTrireme
            )
        {
            r += Fixed::from_int(4);
        }
        if p.has_tech(TechId::Engineering)
            && matches!(
                kind,
                UnitKind::Catapult | UnitKind::Ballista | UnitKind::CatapultTrireme
            )
        {
            r += Fixed::from_int(2);
        }
        if kind == UnitKind::Catapult && p.big_bertha_active {
            r += Fixed::from_int(6);
        }
        if kind == UnitKind::Ballista && p.icbm_active {
            r += Fixed::from_int(40);
        }
        if kind == UnitKind::CompositeBowman && p.dark_rain_active {
            r += Fixed::from_int(3);
        }
        r
    }

    pub(super) fn advance_projectiles(
        &mut self,
        mut projectile_spawns: Vec<ProjectileSpawn>,
        sound_events: &mut Vec<SoundEvent>,
    ) -> Vec<Hit> {
        // 2. Watch Tower / Guard Tower / Ballista Tower automatic defense
        let tower_ids: Vec<EntityId> = self
            .buildings
            .values()
            .filter(|b| b.kind == BuildingKind::WatchTower && b.is_complete())
            .map(|b| b.id)
            .collect();

        for tid in tower_ids {
            let Some((owner, center, ready)) = self.buildings.get_mut(&tid).map(|b| {
                if b.attack_timer > 0 {
                    b.attack_timer -= 1;
                }
                (b.owner, b.center(), b.attack_timer == 0)
            }) else {
                continue;
            };
            let (dmg, range, cooldown, proj_kind) = tower_stats(&self.players[&owner]);
            let tower_range = Fixed::from_int(i32::from(range));
            if ready
                && let Some(enemy_id) = self.nearest_enemy_unit(owner, center, tower_range)
                && let Some(epos) = self.entity_pos(enemy_id)
            {
                if let Some(b) = self.buildings.get_mut(&tid) {
                    b.attack_timer = cooldown;
                }
                projectile_spawns.push((
                    owner,
                    UnitKind::Bowman,
                    proj_kind,
                    center,
                    enemy_id,
                    epos,
                    dmg,
                    0,
                ));
                sound_events.push((SoundId::BowShoot, center.to_tile(), Some(owner)));
            }
        }

        // 3. Spawn projectiles (with authentic AoE 1 Ballistics one-shot velocity-leading vs fixed-point aim!)
        for (owner, attacker_kind, kind, start, target_id, target_pos, damage, splash_radius) in
            projectile_spawns
        {
            let has_ballistics = self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Ballistics));
            let target_is_building = self.buildings.contains_key(&target_id);
            let is_guided_cheat = matches!(
                kind,
                ProjectileKind::Laser | ProjectileKind::Rocket | ProjectileKind::Nuke
            );
            // Authentic 1997 Ballistics: compute ONE intercept point at launch from target velocity
            // instead of permanent homing — units walking straight get hit, sharp micro turns can still dodge!
            let mut aim_pos = target_pos;
            if has_ballistics
                && !target_is_building
                && !is_guided_cheat
                && let Some(tu) = self.units.get(&target_id)
                && let Some(&next_wp) = tu.path.first()
            {
                let wp_center = FixedVec2::tile_center(next_wp);
                let dx = wp_center.x.raw() - tu.pos.x.raw();
                let dy = wp_center.y.raw() - tu.pos.y.raw();
                let seg_len = Fixed::from_milli(dx)
                    .raw()
                    .saturating_mul(dx)
                    .saturating_add(dy.saturating_mul(dy));
                let seg_dist = crate::fixed::isqrt_u128(seg_len.max(0) as u128) as i64;
                if seg_dist > 10 {
                    let t_speed = self.effective_unit_speed(tu.owner, tu.kind).raw();
                    let flight_dist = start.distance(target_pos).raw();
                    let proj_spd = PROJECTILE_SPEED_PER_TICK.raw().max(1);
                    let flight_ticks = (flight_dist / proj_spd).clamp(1, 30);
                    let lead_x = (dx * t_speed / seg_dist) * flight_ticks;
                    let lead_y = (dy * t_speed / seg_dist) * flight_ticks;
                    let max_x = i64::from(self.map.width) * 1000 - 100;
                    let max_y = i64::from(self.map.height) * 1000 - 100;
                    aim_pos = FixedVec2::new(
                        Fixed::from_milli((target_pos.x.raw() + lead_x).clamp(100, max_x)),
                        Fixed::from_milli((target_pos.y.raw() + lead_y).clamp(100, max_y)),
                    );
                }
            }
            // Authentic long-range dispersion for volleys (> 4 tiles) without Ballistics on moving/distant units
            if !target_is_building
                && !is_guided_cheat
                && matches!(
                    kind,
                    ProjectileKind::Arrow | ProjectileKind::Bolt | ProjectileKind::Boulder
                )
            {
                let dist_milli = start.distance(target_pos).raw();
                if dist_milli > 4_000 {
                    let spread_base = ((dist_milli - 4_000) / 25).min(360);
                    let spread = if has_ballistics {
                        spread_base / 3
                    } else {
                        spread_base
                    };
                    if spread > 10 {
                        let span = (spread * 2 + 1) as u32;
                        let jx = i64::from(self.rng.next_u32() % span) - spread;
                        let jy = i64::from(self.rng.next_u32() % span) - spread;
                        let max_x = i64::from(self.map.width) * 1000 - 100;
                        let max_y = i64::from(self.map.height) * 1000 - 100;
                        aim_pos = FixedVec2::new(
                            Fixed::from_milli((aim_pos.x.raw() + jx).clamp(100, max_x)),
                            Fixed::from_milli((aim_pos.y.raw() + jy).clamp(100, max_y)),
                        );
                    }
                }
            }
            let ballistic_aim = target_is_building || is_guided_cheat;
            let has_alchemy = self
                .players
                .get(&owner)
                .is_some_and(|p| p.has_tech(TechId::Alchemy));
            let flaming = has_alchemy
                && matches!(
                    kind,
                    ProjectileKind::Arrow | ProjectileKind::Bolt | ProjectileKind::Boulder
                );
            let pid = self.alloc_id();
            self.projectiles.insert(
                pid,
                Projectile {
                    id: pid,
                    owner,
                    attacker_kind,
                    kind,
                    start,
                    pos: start,
                    target_id,
                    target_pos: aim_pos,
                    damage,
                    splash_radius,
                    ballistic_aim,
                    flaming,
                },
            );
        }

        // 4. Advance flying projectiles & apply impact / splash damage (incl. Ballistics dodging & Catapult Friendly Fire!)
        let proj_ids: Vec<EntityId> = self.projectiles.keys().copied().collect();
        let mut proj_hits: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord)> = Vec::new();
        let mut finished_projs: Vec<EntityId> = Vec::new();
        for pid in proj_ids {
            let Some(mut proj) = self.projectiles.get(&pid).cloned() else {
                continue;
            };
            // With Ballistics (or static buildings/lasers), projectile tracks/leads target;
            // without Ballistics, arrows/boulders fly to the fired spot so fast moving units can dodge!
            if proj.ballistic_aim
                && let Some(live_pos) = self.entity_pos(proj.target_id)
            {
                proj.target_pos = live_pos;
            }
            let (next_pos, arrived) = proj
                .pos
                .step_toward(proj.target_pos, PROJECTILE_SPEED_PER_TICK);
            proj.pos = next_pos;
            if arrived {
                let impact_tile = proj.target_pos.to_tile();
                if proj.kind == ProjectileKind::Boulder {
                    sound_events.push((SoundId::CatapultHit, impact_tile, Some(proj.owner)));
                }
                if proj.splash_radius > 0 {
                    let radius = Fixed::from_milli(proj.splash_radius);
                    // Authentic AoE 1 Catapult Friendly Fire: boulder splash damages ALL units in blast radius!
                    let friendly_fire = proj.kind == ProjectileKind::Boulder;
                    for u in self.units.values() {
                        if (friendly_fire || self.are_enemies(proj.owner, u.owner))
                            && u.pos.distance(proj.target_pos) <= radius
                        {
                            proj_hits.push((
                                u.id,
                                proj.owner,
                                proj.attacker_kind,
                                proj.damage,
                                impact_tile,
                            ));
                        }
                    }
                    for b in self.buildings.values() {
                        if self.are_enemies(proj.owner, b.owner)
                            && b.center().distance(proj.target_pos)
                                <= radius + Fixed::from_milli(i64::from(b.footprint) * 600)
                        {
                            proj_hits.push((
                                b.id,
                                proj.owner,
                                proj.attacker_kind,
                                proj.damage,
                                impact_tile,
                            ));
                        }
                    }
                } else {
                    // Non-ballistic shots miss if the target moved > 1.25 tiles away from impact point
                    let hit_ok = proj.ballistic_aim
                        || self.entity_pos(proj.target_id).is_none_or(|cur_p| {
                            cur_p.distance(proj.target_pos) <= Fixed::from_milli(1_250)
                        });
                    if hit_ok {
                        proj_hits.push((
                            proj.target_id,
                            proj.owner,
                            proj.attacker_kind,
                            proj.damage,
                            impact_tile,
                        ));
                    }
                }
                finished_projs.push(pid);
            } else {
                self.projectiles.insert(pid, proj);
            }
        }
        for pid in finished_projs {
            self.projectiles.remove(&pid);
        }

        proj_hits
    }

    fn convert_unit(&mut self, target: EntityId, owner: PlayerId) -> bool {
        let Some(unit) = self.units.get_mut(&target) else {
            return false;
        };
        unit.owner = owner;
        unit.order = UnitOrder::Idle;
        unit.queued_orders.clear();
        unit.path.clear();
        if let Some(p) = self.players.get_mut(&owner) {
            p.units_converted = p.units_converted.saturating_add(1);
        }
        true
    }

    /// Check again at command execution, since targets may move or change sides
    /// between the local click and its lockstep turn.
    #[must_use]
    pub fn can_sacrifice(&self, owner: PlayerId, priest: EntityId, target: EntityId) -> bool {
        let (Some(p), Some(source), Some(victim)) = (
            self.players.get(&owner),
            self.units.get(&priest),
            self.units.get(&target),
        ) else {
            return false;
        };
        self.ror_techs
            && !p.defeated
            && p.has_tech(TechId::Martyrdom)
            && source.owner == owner
            && source.kind == UnitKind::Priest
            && victim.kind != UnitKind::Priest
            && self.are_enemies(owner, victim.owner)
            && self.fog.visibility_at(p.team, victim.pos.to_tile()) == super::FOG_VISIBLE
            && source.pos.distance(victim.pos) <= self.effective_unit_range(owner, UnitKind::Priest)
    }

    pub(super) fn sacrifice_priest(&mut self, owner: PlayerId, priest: EntityId, target: EntityId) {
        if !self.can_sacrifice(owner, priest, target) {
            return;
        }
        let Some(source) = self.units.remove(&priest) else {
            return;
        };
        self.spawn_corpse(&source);
        self.emit_event(SoundId::UnitDeath, source.pos.to_tile(), Some(owner));
        if let Some(p) = self.players.get_mut(&owner) {
            p.units_lost = p.units_lost.saturating_add(1);
        }
        self.convert_unit(target, owner);
        self.emit_event(
            SoundId::ConvertDone,
            self.units[&target].pos.to_tile(),
            Some(owner),
        );
    }

    pub(super) fn resolve_combat(
        &mut self,
        heal_events: Vec<(EntityId, i32, TileCoord, PlayerId)>,
        convert_events: Vec<(EntityId, PlayerId, TileCoord)>,
        melee_damage_events: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord, i64)>,
        proj_hits: Vec<Hit>,
        sound_events: &mut Vec<SoundEvent>,
    ) {
        // 8. Apply Priest healing & conversions (units + buildings with Monotheism)
        for (tid, amt, tile, owner) in heal_events {
            if let Some(u) = self.units.get_mut(&tid) {
                u.hp = (u.hp + amt).min(u.max_hp);
                sound_events.push((SoundId::PriestHeal, tile, Some(owner)));
            }
        }
        for (tid, new_owner, tile) in convert_events {
            if self.convert_unit(tid, new_owner) {
                sound_events.push((SoundId::ConvertDone, tile, Some(new_owner)));
            } else if let Some(b) = self.buildings.get_mut(&tid) {
                b.owner = new_owner;
                b.train_queue.clear();
                b.research = None;
                if let Some(p) = self.players.get_mut(&new_owner) {
                    p.units_converted = p.units_converted.saturating_add(1);
                }
                sound_events.push((SoundId::ConvertDone, tile, Some(new_owner)));
            }
        }

        // 9. Expand melee splash (War Elephant / Scythe Chariot trample!) & apply all combat damage
        let mut all_hits: Vec<(EntityId, PlayerId, UnitKind, i32, TileCoord)> = proj_hits;
        for (target_id, attacker_owner, attacker_kind, raw_damage, hit_tile, splash_milli) in
            melee_damage_events
        {
            all_hits.push((
                target_id,
                attacker_owner,
                attacker_kind,
                raw_damage,
                hit_tile,
            ));
            if splash_milli > 0
                && let Some(epicenter) = self.entity_pos(target_id)
            {
                let rad = Fixed::from_milli(splash_milli);
                for u in self.units.values() {
                    if u.id != target_id
                        && self.are_enemies(attacker_owner, u.owner)
                        && u.pos.distance(epicenter) <= rad
                    {
                        all_hits.push((
                            u.id,
                            attacker_owner,
                            attacker_kind,
                            (raw_damage / 2).max(1),
                            hit_tile,
                        ));
                    }
                }
            }
        }

        for (target_id, attacker_owner, attacker_kind, raw_damage, hit_tile) in all_hits {
            if raw_damage <= 0 {
                continue;
            }
            if let Some((victim_owner, victim_kind)) =
                self.units.get(&target_id).map(|u| (u.owner, u.kind))
            {
                if self.players.get(&victim_owner).is_some_and(|p| p.god_mode) {
                    continue;
                }
                let siegecraft = self
                    .players
                    .get(&attacker_owner)
                    .is_some_and(|p| p.has_tech(TechId::Siegecraft));
                let melee_arm = self.effective_unit_armor(victim_owner, victim_kind, false);
                let pierce_arm = self.effective_unit_armor(victim_owner, victim_kind, true);
                let attacks = unit_attack_classes(attacker_kind, raw_damage, siegecraft);
                let dmg = resolve_class_damage(
                    attacks,
                    |cls| unit_armor_for_class(victim_kind, cls, melee_arm, pierce_arm),
                    1,
                    1,
                );
                if attacker_owner != victim_owner {
                    let should_alarm = self
                        .last_under_attack_tick
                        .get(&victim_owner)
                        .is_none_or(|&prev| self.tick.saturating_sub(prev) >= 160);
                    if should_alarm {
                        self.last_under_attack_tick.insert(victim_owner, self.tick);
                        sound_events.push((SoundId::UnderAttack, hit_tile, Some(victim_owner)));
                    }
                }
                let mut vil_retaliate_pos: Option<FixedVec2> = None;
                let killed = if let Some(target_u) = self.units.get_mut(&target_id) {
                    target_u.hp -= dmg;
                    let dead = target_u.hp <= 0;
                    if !dead
                        && target_u.kind == UnitKind::Villager
                        && matches!(target_u.order, UnitOrder::Idle | UnitOrder::Gather { .. })
                        && attacker_owner != target_u.owner
                    {
                        vil_retaliate_pos = Some(target_u.pos);
                    }
                    dead
                } else {
                    false
                };
                if let Some(vpos) = vil_retaliate_pos
                    && let Some(att_uid) = self
                        .units
                        .values()
                        .filter(|u| u.owner == attacker_owner)
                        .min_by_key(|u| u.pos.distance(vpos))
                        .map(|u| u.id)
                    && let Some(v_mut) = self.units.get_mut(&target_id)
                {
                    v_mut.order = UnitOrder::Attack { target_id: att_uid };
                }
                if killed && let Some(dead_u) = self.units.remove(&target_id) {
                    let dead_owner = dead_u.owner;
                    let dead_kind = dead_u.kind;
                    let dead_stage = dead_u.medusa_stage;
                    let dead_tile = dead_u.pos.to_tile();
                    self.spawn_corpse(&dead_u);
                    let die_sfx = if dead_kind.is_naval() {
                        SoundId::ShipSink
                    } else {
                        SoundId::UnitDeath
                    };
                    sound_events.push((die_sfx, hit_tile, Some(victim_owner)));
                    if let Some(a) = self.players.get_mut(&attacker_owner) {
                        a.units_killed += 1;
                    }
                    // MEDUSA & BLACK RIDER authentic 1997 reincarnation cheats!
                    if let Some(vp) = self.players.get(&dead_owner) {
                        if dead_kind == UnitKind::Villager && vp.medusa_active && dead_stage == 0 {
                            let new_id =
                                self.spawn_unit(dead_owner, UnitKind::HorseArcher, dead_tile);
                            if let Some(nu) = self.units.get_mut(&new_id) {
                                nu.medusa_stage = 1;
                            }
                        } else if dead_kind == UnitKind::HorseArcher
                            && (vp.black_rider_active || (vp.medusa_active && dead_stage == 1))
                        {
                            let new_id = self.spawn_unit(dead_owner, UnitKind::Catapult, dead_tile);
                            if let Some(nu) = self.units.get_mut(&new_id) {
                                nu.medusa_stage = 2;
                            }
                        }
                    }
                    if let Some(v) = self.players.get_mut(&victim_owner) {
                        v.units_lost += 1;
                    }
                }
            } else if let Some(b_owner) = self.buildings.get(&target_id).map(|b| b.owner) {
                if self.players.get(&b_owner).is_some_and(|p| p.god_mode) {
                    continue;
                }
                let siegecraft =
                    self.players
                        .get(&attacker_owner)
                        .is_some_and(|p| match attacker_kind {
                            UnitKind::WarElephant => p.has_tech(TechId::ArmoredElephant),
                            UnitKind::Villager => p.has_tech(TechId::Siegecraft),
                            _ => false,
                        });
                let razed = if let Some(target_b) = self.buildings.get_mut(&target_id) {
                    let upgraded =
                        self.players
                            .get(&b_owner)
                            .is_some_and(|p| match target_b.kind {
                                BuildingKind::WatchTower => p.has_tech(TechId::GuardTower),
                                BuildingKind::StoneWall => p.has_tech(TechId::MediumWall),
                                _ => false,
                            });
                    target_b.hp -= damage_vs_building(
                        attacker_kind,
                        target_b.kind,
                        raw_damage,
                        siegecraft,
                        upgraded,
                    );
                    target_b.hp <= 0
                } else {
                    false
                };
                if attacker_owner != b_owner {
                    let should_alarm = self
                        .last_under_attack_tick
                        .get(&b_owner)
                        .is_none_or(|&prev| self.tick.saturating_sub(prev) >= 160);
                    if should_alarm {
                        self.last_under_attack_tick.insert(b_owner, self.tick);
                        sound_events.push((SoundId::UnderAttack, hit_tile, Some(b_owner)));
                    }
                }
                if razed {
                    self.wonder_timers.remove(&target_id);
                    if let Some(b) = self.buildings.remove(&target_id) {
                        let raze_sfx = if b.kind == BuildingKind::Wonder {
                            SoundId::WonderKilled
                        } else {
                            SoundId::BuildingDestroyed
                        };
                        sound_events.push((raze_sfx, hit_tile, Some(b.owner)));
                        self.unblock_building(&b);
                        // Spawn authentic 1997 walkable Rubble debris (`Rubble_1x1/2x2/3x3`)!
                        if b.kind != BuildingKind::Farm {
                            let rid = self.alloc_id();
                            self.rubble.push(RubbleMarker {
                                id: rid,
                                tile: b.tile,
                                footprint: b.footprint,
                                remaining_ticks: 1_800, // 90s visual decay
                            });
                        }
                        if let Some(a) = self.players.get_mut(&attacker_owner) {
                            a.buildings_razed = a.buildings_razed.saturating_add(1);
                        }
                    }
                }
            } else if let Some((res_sprite, res_pos, is_alive)) = self
                .resources
                .get(&target_id)
                .filter(|r| r.is_huntable)
                .map(|r| (r.sprite, r.pos, r.alive))
                && is_alive
            {
                let killed = if let Some(res) = self.resources.get_mut(&target_id) {
                    res.hp -= raw_damage.max(1);
                    if res.hp <= 0 {
                        res.hp = 0;
                        res.alive = false;
                        res.anim_state = 3; // Dead carcass ready for butchering
                        res.flee_target = None;
                        res.aggro_unit_id = None;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };
                if killed {
                    let death_sfx = if matches!(
                        res_sprite,
                        SpriteId::ResourceLion | SpriteId::ResourceCrocodile
                    ) {
                        SoundId::LionDeath
                    } else {
                        SoundId::UnitDeath
                    };
                    sound_events.push((death_sfx, hit_tile, None));
                } else {
                    // Nearest hunter from attacker_owner determines Gazelle flee vector or Elephant aggro
                    let nearest_hunter = self
                        .units
                        .values()
                        .filter(|u| u.owner == attacker_owner && u.kind == UnitKind::Villager)
                        .min_by_key(|u| (u.pos.distance(res_pos), u.id))
                        .map(|u| (u.id, u.pos));
                    if let Some((hunter_id, hunter_pos)) = nearest_hunter {
                        if res_sprite == SpriteId::ResourceGazelle {
                            let dx = res_pos.x.raw() - hunter_pos.x.raw();
                            let dy = res_pos.y.raw() - hunter_pos.y.raw();
                            let step_x = if dx > 200 {
                                6
                            } else if dx < -200 {
                                -6
                            } else {
                                ((self.rng.next_u32() % 5) as i32) - 2
                            };
                            let step_y = if dy > 200 {
                                6
                            } else if dy < -200 {
                                -6
                            } else {
                                ((self.rng.next_u32() % 5) as i32) - 2
                            };
                            let raw_flee = self.map.clamp_tile(TileCoord::new(
                                res_pos.to_tile().x + step_x,
                                res_pos.to_tile().y + step_y,
                            ));
                            let flee_tile =
                                self.map.nearest_walkable(raw_flee, 6).unwrap_or(raw_flee);
                            if let Some(res) = self.resources.get_mut(&target_id) {
                                res.flee_target = Some(flee_tile);
                                res.anim_state = 1;
                            }
                        } else if res_sprite == SpriteId::ResourceElephant
                            && let Some(res) = self.resources.get_mut(&target_id)
                        {
                            res.aggro_unit_id = Some(hunter_id);
                        }
                    }
                }
            }
        }
    }

    pub(super) fn decay_corpses(&mut self) {
        // 0. Decay Corpses (death animations)
        let expired_corpses: Vec<EntityId> = self
            .corpses
            .iter_mut()
            .filter_map(|(&cid, c)| {
                if c.remaining_ticks <= 1 {
                    Some(cid)
                } else {
                    c.remaining_ticks -= 1;
                    None
                }
            })
            .collect();
        for cid in expired_corpses {
            self.corpses.remove(&cid);
        }
    }

    pub(super) fn advance_priest(
        &mut self,
        mut next_unit: Unit,
        unit_speed: Fixed,
        events: &mut TickEvents,
    ) -> Unit {
        match next_unit.order.clone() {
            UnitOrder::Heal { target_id } => {
                let Some((tpos, needs_heal)) =
                    self.units.get(&target_id).map(|t| (t.pos, t.hp < t.max_hp))
                else {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                    return next_unit;
                };
                let prange = self.effective_unit_range(next_unit.owner, next_unit.kind);
                if !needs_heal {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                } else if next_unit.pos.distance(tpos) <= prange {
                    next_unit.path.clear();
                    Self::face_toward(&mut next_unit, tpos);
                    next_unit.anim_state = UnitAnimState::Heal;
                    if next_unit.action_timer == 0 {
                        let heal_amt = if self
                            .players
                            .get(&next_unit.owner)
                            .is_some_and(|p| p.has_tech(TechId::Medicine))
                        {
                            10
                        } else {
                            5
                        };
                        events.heal_events.push((
                            target_id,
                            heal_amt,
                            tpos.to_tile(),
                            next_unit.owner,
                        ));
                        next_unit.action_timer = 16;
                    }
                } else {
                    if next_unit.path.is_empty() {
                        next_unit.path =
                            self.map.find_path(next_unit.pos.to_tile(), tpos.to_tile());
                    }
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = UnitAnimState::Walk;
                }
            }
            UnitOrder::Convert {
                target_id,
                mut progress,
            } => {
                let target_info = if let Some(t) = self.units.get(&target_id) {
                    let has_mono = self
                        .players
                        .get(&next_unit.owner)
                        .is_some_and(|p| p.has_tech(TechId::Monotheism));
                    if t.kind == UnitKind::Priest && !has_mono {
                        None
                    } else {
                        let resistant = self
                            .players
                            .get(&t.owner)
                            .is_some_and(|p| p.civ == CivilizationId::Macedonian);
                        Some((
                            t.pos,
                            self.are_enemies(next_unit.owner, t.owner),
                            resistant,
                            unit_conversion_resistance(t.kind),
                        ))
                    }
                } else if let Some(b) = self.buildings.get(&target_id) {
                    let has_mono = self
                        .players
                        .get(&next_unit.owner)
                        .is_some_and(|p| p.has_tech(TechId::Monotheism));
                    if has_mono
                        && !matches!(b.kind, BuildingKind::TownCenter | BuildingKind::Wonder)
                    {
                        Some((
                            b.center(),
                            self.are_enemies(next_unit.owner, b.owner),
                            false,
                            2,
                        ))
                    } else {
                        None
                    }
                } else {
                    None
                };
                let Some((tpos, still_enemy, macedonian_resist, class_resist)) = target_info else {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                    return next_unit;
                };
                let prange = self.effective_unit_range(next_unit.owner, next_unit.kind);
                if !still_enemy {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                } else if next_unit.pos.distance(tpos) <= prange {
                    next_unit.path.clear();
                    Self::face_toward(&mut next_unit, tpos);
                    next_unit.anim_state = UnitAnimState::Convert;
                    if next_unit.faith < 1_000 {
                        // Priest must recharge Faith to 100% before completing a new conversion
                        next_unit.anim_state = UnitAnimState::Idle;
                    } else {
                        if progress == 0 || progress % 30 == 0 {
                            events.sound_events.push((
                                SoundId::PriestConvert,
                                next_unit.pos.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                        progress += 1;
                        // Authentic 1997 AoE 1 Priest Conversion: per-class resistance + min/max stochastic window (33% roll / 20 ticks)!
                        let mut min_ticks: u32 = 80;
                        if self
                            .players
                            .get(&next_unit.owner)
                            .is_some_and(|p| p.has_tech(TechId::Astrology))
                        {
                            min_ticks = (min_ticks * 70 / 100).max(20);
                        }
                        min_ticks = min_ticks.saturating_mul(u32::from(class_resist.max(1)));
                        if macedonian_resist {
                            min_ticks = min_ticks.saturating_mul(4);
                        }
                        let min_t = min_ticks.min(600) as u16;
                        let max_t = ((u32::from(min_t) * 5) / 2).min(900) as u16;
                        let converted = progress >= max_t
                            || (progress >= min_t
                                && (progress - min_t).is_multiple_of(20)
                                && (self.rng.next_u32() % 100)
                                    < unit_accuracy_pct(UnitKind::Priest));
                        if converted {
                            events.convert_events.push((
                                target_id,
                                next_unit.owner,
                                tpos.to_tile(),
                            ));
                            next_unit.faith = 0;
                            next_unit.order = UnitOrder::Idle;
                            next_unit.anim_state = UnitAnimState::Idle;
                        } else {
                            next_unit.order = UnitOrder::Convert {
                                target_id,
                                progress,
                            };
                        }
                    }
                } else {
                    if next_unit.path.is_empty() || self.tick.is_multiple_of(12) {
                        next_unit.path =
                            self.map.find_path(next_unit.pos.to_tile(), tpos.to_tile());
                    }
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = UnitAnimState::Walk;
                }
            }

            _ => unreachable!("unexpected order in advance_priest"),
        }
        next_unit
    }
    pub(super) fn advance_attack(
        &mut self,
        mut next_unit: Unit,
        unit_speed: Fixed,
        events: &mut TickEvents,
    ) -> Unit {
        let is_naval = next_unit.kind.is_naval();
        let stats = unit_stats(next_unit.kind);

        match next_unit.order.clone() {
            UnitOrder::Attack { target_id } => {
                let valid_target = if self.units.contains_key(&target_id)
                    || self.buildings.contains_key(&target_id)
                {
                    true
                } else {
                    self.resources
                        .get(&target_id)
                        .is_some_and(|r| r.is_huntable && r.alive)
                };
                let Some(target_pos) = valid_target.then(|| self.entity_pos(target_id)).flatten()
                else {
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                    next_unit.path.clear();
                    return next_unit;
                };
                let is_building_target = self.buildings.contains_key(&target_id);
                let extra_reach = self.buildings.get(&target_id).map_or(Fixed::ZERO, |b| {
                    Fixed::from_milli(i64::from(b.footprint) * 700)
                });
                let eff_range = self.effective_unit_range(next_unit.owner, next_unit.kind);
                let min_range = Self::unit_min_range(next_unit.kind);
                let dist_to_target = next_unit.pos.distance(target_pos);
                if !is_building_target && min_range > Fixed::ZERO && dist_to_target < min_range {
                    // Authentic 1997 AoE 1 Siege minimum range (2 tiles): cannot fire point-blank!
                    next_unit.path.clear();
                    next_unit.attack_windup_ticks = 0;
                    next_unit.attack_windup_total_ticks = 0;
                    Self::face_toward(&mut next_unit, target_pos);
                    next_unit.anim_state = UnitAnimState::Idle;
                } else if dist_to_target <= eff_range + extra_reach {
                    next_unit.path.clear();
                    Self::face_toward(&mut next_unit, target_pos);
                    next_unit.anim_state = UnitAnimState::Attack;
                    let full_cd = self.effective_unit_cooldown(next_unit.owner, next_unit.kind);
                    let windup_cfg = unit_attack_frame_delay_ticks(next_unit.kind)
                        .min(full_cd.saturating_sub(1));
                    let mut should_fire = false;
                    if next_unit.attack_windup_ticks > 0 {
                        next_unit.attack_windup_ticks -= 1;
                        if next_unit.attack_windup_ticks == 0 {
                            should_fire = true;
                        }
                    } else if next_unit.action_timer == 0 {
                        if windup_cfg > 0 && stats.projectile.is_some() {
                            next_unit.attack_windup_ticks = windup_cfg;
                            next_unit.attack_windup_total_ticks = windup_cfg;
                        } else {
                            next_unit.attack_windup_total_ticks = 0;
                            should_fire = true;
                        }
                    }
                    if should_fire {
                        let mut atk = self.effective_unit_attack(next_unit.owner, next_unit.kind);
                        // Authentic 1997 AoE 1 High-Ground Combat Multiplier (+50% downhill, -33% uphill!)
                        let att_elev = self.map.elevation_at(next_unit.pos.to_tile());
                        let def_elev = self.map.elevation_at(target_pos.to_tile());
                        if att_elev > def_elev {
                            atk = (atk * 3) / 2;
                        } else if att_elev < def_elev {
                            atk = ((atk * 2) / 3).max(1);
                        }
                        let upg_splash = self.players.get(&next_unit.owner).map_or(0, |p| {
                            unit_upgrade_bonuses(next_unit.kind, &p.techs).splash_milli_bonus
                        });
                        let mut splash_raw = stats.splash_radius.raw() + upg_splash;
                        if matches!(
                            next_unit.kind,
                            UnitKind::Catapult | UnitKind::CatapultTrireme
                        ) && self
                            .players
                            .get(&next_unit.owner)
                            .is_some_and(|p| p.big_bertha_active)
                        {
                            splash_raw += 2_000;
                        }
                        if let Some(pkind) = stats.projectile {
                            events.projectile_spawns.push((
                                next_unit.owner,
                                next_unit.kind,
                                pkind,
                                next_unit.pos,
                                target_id,
                                target_pos,
                                atk,
                                splash_raw,
                            ));
                            let shoot_sfx = match pkind {
                                ProjectileKind::Bolt => SoundId::BallistaShoot,
                                ProjectileKind::Boulder => SoundId::CatapultFire,
                                _ => SoundId::BowShoot,
                            };
                            events.sound_events.push((
                                shoot_sfx,
                                next_unit.pos.to_tile(),
                                Some(next_unit.owner),
                            ));
                        } else {
                            events.melee_damage_events.push((
                                target_id,
                                next_unit.owner,
                                next_unit.kind,
                                atk,
                                target_pos.to_tile(),
                                splash_raw,
                            ));
                            events.sound_events.push((
                                SoundId::AttackHit,
                                target_pos.to_tile(),
                                Some(next_unit.owner),
                            ));
                        }
                        next_unit.action_timer = full_cd
                            .saturating_sub(next_unit.attack_windup_total_ticks)
                            .max(1);
                    }
                } else if next_unit.stance == UnitStance::StandGround {
                    next_unit.attack_windup_ticks = 0;
                    next_unit.attack_windup_total_ticks = 0;
                    next_unit.order = UnitOrder::Idle;
                    next_unit.anim_state = UnitAnimState::Idle;
                } else if next_unit.stance == UnitStance::Defensive
                    && next_unit.pos.distance(next_unit.guard_pos) > Fixed::from_int(7)
                {
                    next_unit.attack_windup_ticks = 0;
                    next_unit.attack_windup_total_ticks = 0;
                    let gtile = next_unit.guard_pos.to_tile();
                    next_unit.path =
                        self.map
                            .find_path_mode(next_unit.pos.to_tile(), gtile, is_naval);
                    next_unit.order = UnitOrder::MoveTo { target: gtile };
                } else {
                    next_unit.attack_windup_ticks = 0;
                    next_unit.attack_windup_total_ticks = 0;
                    if next_unit.path.is_empty() || self.tick.is_multiple_of(12) {
                        next_unit.path = self.map.find_path_mode(
                            next_unit.pos.to_tile(),
                            target_pos.to_tile(),
                            is_naval,
                        );
                    }
                    Self::advance_along_path(&mut next_unit, unit_speed, &self.map);
                    next_unit.anim_state = UnitAnimState::Walk;
                }
            }

            _ => unreachable!("unexpected order in advance_attack"),
        }
        next_unit
    }
}
