use super::{
    ARTIFACT_VICTORY_TICKS, BTreeSet, BuildingKind, DiplomaticStance, EntityId, Fixed, FixedVec2,
    MatchPlayerSummary, MatchSummary, PlayerId, PlayerTimelinePoint, SCORE_VICTORY_TARGET,
    SIM_TICKS_PER_SECOND, SimWorld, SoundEvent, SoundId, StatsSample, TIME_LIMIT_VICTORY_TICKS,
    TIMELINE_SAMPLE_TICKS, TileCoord, UnitKind, VictoryCondition,
};

impl SimWorld {
    #[must_use]
    pub fn are_enemies(&self, p1: PlayerId, p2: PlayerId) -> bool {
        if p1 == p2 {
            return false;
        }
        match (self.players.get(&p1), self.players.get(&p2)) {
            (Some(a), Some(b)) => !b.defeated && a.stance_toward(p2) == DiplomaticStance::Enemy,
            _ => false,
        }
    }

    pub(super) fn are_allies(&self, p1: PlayerId, p2: PlayerId) -> bool {
        if p1 == p2 {
            return true;
        }
        self.players
            .get(&p1)
            .is_some_and(|a| a.stance_toward(p2) == DiplomaticStance::Ally)
    }

    pub(super) fn record_timeline_sample(&mut self) {
        let time_secs = (self.tick / SIM_TICKS_PER_SECOND) as u32;
        if self
            .timeline
            .last()
            .is_some_and(|s| s.time_secs == time_secs)
        {
            self.timeline.pop();
        }
        let mut pts = Vec::with_capacity(self.players.len());
        for p in self.players.values() {
            let mut vils: u16 = 0;
            let mut mil: u16 = 0;
            for u in self.units.values() {
                if u.owner == p.player_id {
                    if u.kind == UnitKind::Villager {
                        vils += 1;
                    } else {
                        mil += 1;
                    }
                }
            }
            pts.push(PlayerTimelinePoint {
                player_id: p.player_id,
                score: p.score(),
                economy_score: p.economy_score(),
                military_score: p.military_score(),
                tech_score: p.tech_score(),
                population: vils + mil,
                villagers: vils,
                military_units: mil,
                resources_total: u64::from(p.food)
                    + u64::from(p.wood)
                    + u64::from(p.gold)
                    + u64::from(p.stone),
            });
        }
        self.timeline.push(StatsSample {
            time_secs,
            players: pts,
        });
        if self.timeline.len() > 240 {
            self.timeline.remove(1); // Keep t=0 and drop oldest interior sample if match runs >2h
        }
    }

    pub(super) fn check_victory(&mut self) {
        if self.players.len() <= 1 || self.finished {
            return;
        }
        let player_ids: Vec<PlayerId> = self.players.keys().copied().collect();
        for pid in player_ids {
            let has_units = self.units.values().any(|u| u.owner == pid);
            // Authentic AoE 1 defeat rule: lone leftover Farms or Stone Walls do not keep an eliminated empire alive.
            let has_buildings = self.buildings.values().any(|b| {
                b.owner == pid && !matches!(b.kind, BuildingKind::Farm | BuildingKind::StoneWall)
            });
            if !has_units
                && !has_buildings
                && let Some(p) = self.players.get_mut(&pid)
            {
                p.defeated = true;
            }
        }

        let mut surviving_teams: Vec<u8> = self
            .players
            .values()
            .filter(|p| !p.defeated)
            .map(|p| p.team)
            .collect();
        surviving_teams.sort_unstable();
        surviving_teams.dedup();

        // In singleplayer (or any match where human players participate), if ALL human players
        // have been defeated, end the match automatically instead of letting AIs fight forever!
        let has_any_human = self
            .players
            .keys()
            .any(|pid| !self.ai_players.contains(pid));
        let any_surviving_human = self
            .players
            .values()
            .any(|p| !p.defeated && !self.ai_players.contains(&p.player_id));

        if surviving_teams.len() <= 1 || (has_any_human && !any_surviving_human) {
            self.finished = true;
            self.winner_team = if surviving_teams.len() <= 1 {
                surviving_teams.first().copied()
            } else {
                // Pick the highest-scoring surviving team deterministically
                self.players
                    .values()
                    .filter(|p| !p.defeated)
                    .max_by_key(|p| (p.score(), std::cmp::Reverse(p.team)))
                    .map(|p| p.team)
            };
            self.emit_event(SoundId::Victory, TileCoord::new(0, 0), None);
        }
    }

    #[must_use]
    pub fn match_summary(&self) -> MatchSummary {
        let players = self
            .players
            .values()
            .map(|p| MatchPlayerSummary {
                player_id: p.player_id,
                user_id: p.user_id,
                username: p.username.clone(),
                team: p.team,
                civ: p.civ,
                won: self.winner_team.is_some_and(|w| w == p.team && !p.defeated),
                units_killed: p.units_killed,
                units_lost: p.units_lost,
                resources_gathered: p.resources_gathered,
                score: p.score(),
                economy_score: p.economy_score(),
                military_score: p.military_score(),
                tech_score: p.tech_score(),
                religion_score: p.religion_score(),
                units_converted: p.units_converted,
                peak_villagers: p.peak_villagers,
                peak_army: p.peak_army,
                tribute_sent: p.tribute_sent,
                tool_age_secs: p.tool_age_secs,
                bronze_age_secs: p.bronze_age_secs,
                iron_age_secs: p.iron_age_secs,
                food_gathered: p.food_gathered,
                wood_gathered: p.wood_gathered,
                gold_gathered: p.gold_gathered,
                stone_gathered: p.stone_gathered,
                buildings_constructed: p.buildings_constructed,
                buildings_razed: p.buildings_razed,
                techs_researched: p.techs.len() as u32,
                age_reached: p.age as u8,
                cheats_count: p.cheats_count,
            })
            .collect();

        MatchSummary {
            match_id: self.match_id.clone(),
            map_size: self.map_size,
            map_type: self.map_type,
            victory: self.victory,
            duration_secs: self.tick / SIM_TICKS_PER_SECOND,
            winner_team: self.winner_team,
            players,
            cheats_used: self.cheat_log.clone(),
            timeline: self.timeline.clone(),
        }
    }

    pub(super) fn advance_objectives(&mut self, sound_events: &mut Vec<SoundEvent>) -> Option<u8> {
        // 10b. Tick Controllable Ancient Artifacts (Capture, Rolling Movement, Transport Embarkation!)
        let artifact_speed = Fixed::from_milli(50); // EMPIRES.DAT Artifact1: 1.00 tiles/s at 20 Hz
        let art_ids: Vec<EntityId> = self.artifacts.keys().copied().collect();
        for aid in art_ids {
            let Some(mut art) = self.artifacts.remove(&aid) else {
                continue;
            };
            // Backwards-compat sync if a test/loader mutated `art.tile` directly
            if art.aboard_transport_id.is_none()
                && ((art.pos.x == Fixed::ZERO && art.pos.y == Fixed::ZERO)
                    || (!art.moving && art.path.is_empty() && art.pos.to_tile() != art.tile))
            {
                art.pos = FixedVec2::tile_center(art.tile);
            }

            if let Some(tid) = art.aboard_transport_id {
                if let Some(ship) = self.units.get(&tid) {
                    art.pos = ship.pos;
                    art.tile = ship.pos.to_tile();
                    art.moving = false;
                } else {
                    // Ship sank/deleted -> safely wash artifact onto nearest walkable shore!
                    let drop_tile = self.map.nearest_walkable(art.tile, 20).unwrap_or(art.tile);
                    art.aboard_transport_id = None;
                    art.board_transport_id = None;
                    art.tile = drop_tile;
                    art.pos = FixedVec2::tile_center(drop_tile);
                    art.path.clear();
                    art.target_tile = None;
                    art.moving = false;
                }
                self.artifacts.insert(aid, art);
                continue;
            }

            // 1) Transport Ship boarding order
            if let Some(tid) = art.board_transport_id {
                let aboard_arts = self
                    .artifacts
                    .values()
                    .filter(|a| a.aboard_transport_id == Some(tid))
                    .count();
                let ship_info = self.units.get(&tid).and_then(|t| {
                    if t.kind == UnitKind::TransportShip && Some(t.owner) == art.owner {
                        let cap_ok = t.passengers.len() + aboard_arts
                            < self.effective_transport_capacity(t.owner, t.kind);
                        Some((t.pos, t.pos.to_tile(), cap_ok))
                    } else {
                        None
                    }
                });
                if let Some((tpos, ttile, cap_ok)) = ship_info {
                    if !cap_ok {
                        art.board_transport_id = None;
                        art.path.clear();
                        art.moving = false;
                    } else if art.pos.distance(tpos) <= Fixed::from_milli(2_800) {
                        art.aboard_transport_id = Some(tid);
                        art.board_transport_id = None;
                        art.path.clear();
                        art.target_tile = None;
                        art.moving = false;
                        art.pos = tpos;
                        art.tile = ttile;
                        self.artifacts.insert(aid, art);
                        continue;
                    } else if art.path.is_empty() {
                        let shore = if self.map.is_walkable(ttile) {
                            ttile
                        } else {
                            self.map.nearest_walkable(ttile, 8).unwrap_or(ttile)
                        };
                        art.path = self.map.find_path(art.pos.to_tile(), shore);
                    }
                } else {
                    art.board_transport_id = None;
                    art.path.clear();
                    art.moving = false;
                }
            }

            // 2) Autonomous rolling movement along path
            if let Some(&next_tile) = art.path.first() {
                let target_pos = FixedVec2::tile_center(next_tile);
                let dx = target_pos.x.raw() - art.pos.x.raw();
                let dy = target_pos.y.raw() - art.pos.y.raw();
                if (dx - dy).abs() > 5 || (dx + dy).abs() > 5 {
                    art.facing_dir = Self::iso_facing_dir(dx, dy);
                }
                let (new_pos, arrived) = art.pos.step_toward(target_pos, artifact_speed);
                art.pos = new_pos;
                art.tile = new_pos.to_tile();
                art.moving = true;
                if arrived {
                    art.path.remove(0);
                    if art.path.is_empty() {
                        art.moving = false;
                        art.target_tile = None;
                    }
                }
            } else {
                art.moving = false;
            }

            // 3) Authentic AoE 1 Artifact Capture: walk any own unit next to it to take ownership & player color!
            let mut nearby_teams: BTreeSet<u8> = BTreeSet::new();
            let mut closest_capturer: Option<(Fixed, PlayerId, u8)> = None;
            for u in self.units.values() {
                let d = u.pos.distance(art.pos);
                if d <= Fixed::from_int(3)
                    && let Some(team) = self.players.get(&u.owner).map(|p| p.team)
                {
                    nearby_teams.insert(team);
                    if closest_capturer.is_none_or(|(best_d, _, _)| d < best_d) {
                        closest_capturer = Some((d, u.owner, team));
                    }
                }
            }
            if nearby_teams.len() == 1
                && let Some((_, cap_pid, cap_team)) = closest_capturer
            {
                if art.controller_team != Some(cap_team) || art.owner.is_none() {
                    art.owner = Some(cap_pid);
                    art.controller_team = Some(cap_team);
                    art.hold_ticks = 0;
                    art.path.clear();
                    art.target_tile = None;
                    art.board_transport_id = None;
                    art.moving = false;
                    sound_events.push((SoundId::ArtifactHeld, art.tile, Some(cap_pid)));
                }
            } else if nearby_teams.len() > 1 {
                art.controller_team = None;
                art.hold_ticks = 0;
            }

            self.artifacts.insert(aid, art);
        }

        // 10c. Tick Ancient Ruins capture & decay Rubble markers
        let ruin_ids: Vec<EntityId> = self.ruins.keys().copied().collect();
        for rid in ruin_ids {
            let Some(mut ruin) = self.ruins.get(&rid).cloned() else {
                continue;
            };
            let rpos = FixedVec2::tile_center(ruin.tile);
            let mut nearby_teams: BTreeSet<u8> = BTreeSet::new();
            let mut closest: Option<(Fixed, PlayerId, u8)> = None;
            for u in self.units.values() {
                let d = u.pos.distance(rpos);
                if d <= Fixed::from_int(3)
                    && let Some(team) = self.players.get(&u.owner).map(|p| p.team)
                {
                    nearby_teams.insert(team);
                    if closest.is_none_or(|(bd, _, _)| d < bd) {
                        closest = Some((d, u.owner, team));
                    }
                }
            }
            if nearby_teams.len() == 1
                && let Some((_, cap_pid, cap_team)) = closest
            {
                if ruin.controller_team != Some(cap_team) || ruin.owner.is_none() {
                    ruin.owner = Some(cap_pid);
                    ruin.controller_team = Some(cap_team);
                    ruin.hold_ticks = 0;
                    sound_events.push((SoundId::ArtifactHeld, ruin.tile, Some(cap_pid)));
                }
            } else if nearby_teams.len() > 1 {
                ruin.controller_team = None;
                ruin.hold_ticks = 0;
            }
            self.ruins.insert(rid, ruin);
        }
        for rb in &mut self.rubble {
            rb.remaining_ticks = rb.remaining_ticks.saturating_sub(1);
        }
        self.rubble.retain(|rb| rb.remaining_ticks > 0);
        for fl in &mut self.flares {
            fl.remaining_ticks = fl.remaining_ticks.saturating_sub(1);
        }
        self.flares.retain(|fl| fl.remaining_ticks > 0);

        // 11. Tick Wonder, Artifact & Ruins Victory timers (Standard victory mode)
        let mut special_winner: Option<u8> = None;
        if self.victory == VictoryCondition::Standard {
            let w_ids: Vec<EntityId> = self.wonder_timers.keys().copied().collect();
            for wid in w_ids {
                if let Some(rem) = self.wonder_timers.get_mut(&wid) {
                    if *rem <= 1 {
                        if let Some(owner) = self.buildings.get(&wid).map(|b| b.owner)
                            && let Some(team) = self.players.get(&owner).map(|p| p.team)
                        {
                            special_winner = Some(team);
                        }
                    } else {
                        *rem -= 1;
                    }
                }
            }

            // Authentic AoE 1 Artifact Victory: ONE team must control ALL artifacts simultaneously
            // to start & maintain the 2000-year countdown!
            let total_arts = self.artifacts.len();
            if total_arts > 0 {
                let first_team = self
                    .artifacts
                    .values()
                    .next()
                    .and_then(|a| a.controller_team);
                let all_same_team = first_team.is_some()
                    && self
                        .artifacts
                        .values()
                        .all(|a| a.controller_team == first_team);
                if all_same_team {
                    if self.artifact_victory_team == first_team {
                        self.artifact_victory_ticks += 1;
                    } else {
                        self.artifact_victory_team = first_team;
                        self.artifact_victory_ticks = 1;
                    }
                    if self.artifact_victory_ticks >= ARTIFACT_VICTORY_TICKS {
                        special_winner = first_team;
                    }
                } else {
                    self.artifact_victory_team = None;
                    self.artifact_victory_ticks = 0;
                }
            }

            // Authentic AoE 1 Ruins Victory: ONE team controls ALL Ancient Ruins simultaneously!
            let total_ruins = self.ruins.len();
            if total_ruins > 0 {
                let first_rteam = self.ruins.values().next().and_then(|r| r.controller_team);
                let all_same_rteam = first_rteam.is_some()
                    && self
                        .ruins
                        .values()
                        .all(|r| r.controller_team == first_rteam);
                if all_same_rteam {
                    if self.ruins_victory_team == first_rteam {
                        self.ruins_victory_ticks += 1;
                    } else {
                        self.ruins_victory_team = first_rteam;
                        self.ruins_victory_ticks = 1;
                    }
                    if self.ruins_victory_ticks >= ARTIFACT_VICTORY_TICKS {
                        special_winner = first_rteam;
                    }
                } else {
                    self.ruins_victory_team = None;
                    self.ruins_victory_ticks = 0;
                }
            }
        } else if self.victory == VictoryCondition::Score {
            if let Some(winner) = self
                .players
                .values()
                .filter(|p| !p.defeated && p.score() >= SCORE_VICTORY_TARGET)
                .max_by_key(|p| (p.score(), p.player_id))
            {
                special_winner = Some(winner.team);
            }
        } else if self.victory == VictoryCondition::TimeLimit
            && self.tick >= TIME_LIMIT_VICTORY_TICKS
            && let Some(winner) = self
                .players
                .values()
                .filter(|p| !p.defeated)
                .max_by_key(|p| (p.score(), p.player_id))
        {
            special_winner = Some(winner.team);
        }

        special_winner
    }

    pub(super) fn sample_player_stats(&mut self) {
        // 11c. Peak villager/army tracking & periodic StatsTimeline sampling (every 30s)
        let player_ids: Vec<PlayerId> = self.players.keys().copied().collect();
        for pid in player_ids {
            let mut vils: u16 = 0;
            let mut army: u16 = 0;
            for u in self.units.values() {
                if u.owner == pid {
                    if u.kind == UnitKind::Villager {
                        vils += 1;
                    } else {
                        army += 1;
                    }
                }
            }
            if let Some(p) = self.players.get_mut(&pid) {
                p.peak_villagers = p.peak_villagers.max(vils);
                p.peak_army = p.peak_army.max(army);
            }
        }
        if self.tick.is_multiple_of(TIMELINE_SAMPLE_TICKS) {
            self.record_timeline_sample();
        }
    }
}
