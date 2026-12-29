use super::{
    BTreeMap, BTreeSet, BuildingKind, DiplomaticStance, EntityId, FOG_VISIBLE, PlayerId,
    RenderBuilding, RevealMap, SimWorld, TechId, TileCoord, building_stats, tower_stats,
};

impl SimWorld {
    pub(super) fn refresh_fog_of_war(&mut self) {
        if self.reveal_map == RevealMap::AllVisible {
            let teams: BTreeSet<u8> = self.players.values().map(|p| p.team).collect();
            for t in teams {
                self.fog.mark_all_visible(t);
            }
            return;
        }

        self.fog.begin_frame();

        // Collect teams that share vision via Writing tech with allied players (bidirectional!)
        let mut team_shares: BTreeMap<PlayerId, Vec<u8>> = BTreeMap::new();
        for p in self.players.values() {
            let mut dst_teams = vec![p.team];
            for other in self.players.values() {
                if other.player_id == p.player_id || dst_teams.contains(&other.team) {
                    continue;
                }
                let allied = p.stance_toward(other.player_id) == DiplomaticStance::Ally
                    || other.stance_toward(p.player_id) == DiplomaticStance::Ally;
                if allied && (p.has_tech(TechId::Writing) || other.has_tech(TechId::Writing)) {
                    dst_teams.push(other.team);
                }
            }
            team_shares.insert(p.player_id, dst_teams);
        }

        for b in self.buildings.values() {
            // Unfinished building foundations must NOT reveal fog of war until completed!
            if !b.is_complete() {
                continue;
            }
            if let Some(teams) = team_shares.get(&b.owner) {
                let btile = b.center().to_tile();
                let elev_bonus = u8::from(self.map.elevation_at(btile) >= 2);
                let los = if b.kind == BuildingKind::WatchTower {
                    tower_stats(&self.players[&b.owner]).1 + 3
                } else {
                    building_stats(b.kind).line_of_sight
                }
                .saturating_add(elev_bonus);
                for &team in teams {
                    self.fog.reveal_circle(team, btile, los);
                }
            }
        }
        for u in self.units.values() {
            if let Some(teams) = team_shares.get(&u.owner) {
                let utile = u.pos.to_tile();
                let elev_bonus = u8::from(self.map.elevation_at(utile) >= 2);
                let los = self
                    .effective_unit_los(u.owner, u.kind)
                    .saturating_add(elev_bonus);
                for &team in teams {
                    self.fog.reveal_circle(team, utile, los);
                }
            }
        }
        for a in self.artifacts.values() {
            if a.aboard_transport_id.is_none()
                && let Some(owner_pid) = a.owner
                && let Some(teams) = team_shares.get(&owner_pid)
            {
                for &team in teams {
                    self.fog.reveal_circle(team, a.tile, 4);
                }
            }
        }

        // Authentic AoE 1 Fog-of-War building memory:
        // Update each team's remembered building snapshots ONLY while a building's footprint
        // is inside active vision (`vis == 2`); remove destroyed buildings ONLY when scouted again!
        let active_teams: BTreeSet<u8> = self.players.values().map(|p| p.team).collect();
        for team in active_teams {
            let mut live_updates: Vec<RenderBuilding> = Vec::new();
            for b in self.buildings.values() {
                if self.players.get(&b.owner).is_some_and(|p| p.team == team) {
                    continue;
                }
                if self.building_visible_to_team(team, b.tile, b.footprint) {
                    live_updates.push(self.build_render_building(b));
                }
            }
            let to_purge: Vec<EntityId> =
                self.remembered_buildings
                    .get(&team)
                    .map_or_else(Vec::new, |mem| {
                        mem.iter()
                            .filter(|&(bid, rb)| {
                                !self.buildings.contains_key(bid)
                                    && self.building_visible_to_team(team, rb.tile, rb.footprint)
                            })
                            .map(|(&bid, _)| bid)
                            .collect()
                    });
            let mem = self.remembered_buildings.entry(team).or_default();
            for rb in live_updates {
                mem.insert(rb.id, rb);
            }
            for bid in to_purge {
                mem.remove(&bid);
            }
        }
    }

    pub(super) fn building_visible_to_team(
        &self,
        team: u8,
        tile: TileCoord,
        footprint: u8,
    ) -> bool {
        let fp = i32::from(footprint.max(1));
        for dy in 0..fp {
            for dx in 0..fp {
                if self
                    .fog
                    .visibility_at(team, TileCoord::new(tile.x + dx, tile.y + dy))
                    == FOG_VISIBLE
                {
                    return true;
                }
            }
        }
        false
    }

    #[must_use]
    pub fn fog_for_player(&self, player_id: PlayerId) -> &[u8] {
        match self.players.get(&player_id) {
            Some(p) => self.fog.team_grid(p.team),
            None => &[],
        }
    }
}
