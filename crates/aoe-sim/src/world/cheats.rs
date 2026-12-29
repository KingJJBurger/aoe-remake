use super::{
    BTreeSet, BuildingKind, CheatAuditEntry, DiplomaticStance, EntityId, PlayerId, ResourceKind,
    RevealMap, SIM_TICKS_PER_SECOND, SimWorld, SoundId, TileCoord, UnitKind, next_age,
};

impl SimWorld {
    pub(super) fn player_tc_or_spawn(&self, player_id: PlayerId) -> TileCoord {
        if let Some(b) = self
            .buildings
            .values()
            .find(|b| b.owner == player_id && b.kind == BuildingKind::TownCenter)
        {
            return TileCoord::new(b.tile.x, b.tile.y + i32::from(b.footprint));
        }
        if let Some(u) = self.units.values().find(|u| u.owner == player_id) {
            return u.pos.to_tile();
        }
        TileCoord::new(
            i32::from(self.map.width) / 2,
            i32::from(self.map.height) / 2,
        )
    }

    /// Executes an Original 1997 or Modern cheat code deterministically and appends an audit record.
    #[allow(clippy::too_many_lines)]
    pub(super) fn execute_cheat(&mut self, player_id: PlayerId, raw_code: &str) {
        let trimmed = raw_code.trim();
        if trimmed.is_empty() {
            return;
        }
        // Numeric 1..=25 in chat acts as classic AoE 1 voice taunt!
        if let Ok(taunt_num) = trimmed.parse::<u8>()
            && (1..=25).contains(&taunt_num)
        {
            let pname = self
                .players
                .get(&player_id)
                .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
            self.recent_taunts.push((player_id, taunt_num));
            self.push_chat(format!("[Taunt #{taunt_num}] {pname}"));
            return;
        }

        let norm = trimmed.to_uppercase();
        let pname = self
            .players
            .get(&player_id)
            .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());

        if !self.cheats_enabled {
            self.push_chat(format!(
                "[System] Cheats sind in diesem Gefecht deaktiviert ({pname}: {norm})."
            ));
            return;
        }

        let tc_spot = self.player_tc_or_spawn(player_id);
        let outcome: Option<(&'static str, String)> = match norm.as_str() {
            // --- ORIGINAL 1997 AGE OF EMPIRES CHEATS ---
            "PEPPERONI PIZZA" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Food, 1000);
                }
                Some(("Original 1997", "+1000 Nahrung".to_string()))
            }
            "WOODSTOCK" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Wood, 1000);
                }
                Some(("Original 1997", "+1000 Holz".to_string()))
            }
            "COINAGE" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Gold, 1000);
                }
                Some(("Original 1997", "+1000 Gold".to_string()))
            }
            "QUARRY" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Stone, 1000);
                }
                Some(("Original 1997", "+1000 Stein".to_string()))
            }
            "REVEAL MAP" => {
                if let Some(team) = self.players.get(&player_id).map(|p| p.team) {
                    self.fog.mark_all_explored(team);
                }
                Some(("Original 1997", "Gesamte Karte erkundet".to_string()))
            }
            "NO FOG" => {
                self.reveal_map = RevealMap::AllVisible;
                let teams: BTreeSet<u8> = self.players.values().map(|p| p.team).collect();
                for t in teams {
                    self.fog.mark_all_visible(t);
                }
                Some(("Original 1997", "Nebel des Krieges entfernt".to_string()))
            }
            "STEROIDS" => {
                let active = if let Some(p) = self.players.get_mut(&player_id) {
                    p.steroids_mode = !p.steroids_mode;
                    p.steroids_mode
                } else {
                    false
                };
                Some((
                    "Original 1997",
                    if active {
                        "Sofort-Bau & Sofort-Ausbildung AN".to_string()
                    } else {
                        "Sofort-Bau & Sofort-Ausbildung AUS".to_string()
                    },
                ))
            }
            "BIGDADDY" => {
                self.spawn_unit(player_id, UnitKind::BigDaddy, tc_spot);
                Some((
                    "Original 1997",
                    "Raketen-Sportwagen (Winsett's Z) gespawnt!".to_string(),
                ))
            }
            "BIG MOMMA" | "BIGMOMMA" => {
                self.spawn_unit(player_id, UnitKind::BigMomma, tc_spot);
                Some((
                    "Original 1997",
                    "Weißer Raketen-Sportwagen (Big Momma) gespawnt!".to_string(),
                ))
            }
            "PHOTON MAN" => {
                self.spawn_unit(player_id, UnitKind::PhotonMan, tc_spot);
                Some((
                    "Original 1997",
                    "Laser-Raumfahrer (Photon Man) gespawnt!".to_string(),
                ))
            }
            "E=MC2 TROOPER" => {
                self.spawn_unit(player_id, UnitKind::NukeTrooper, tc_spot);
                Some((
                    "Original 1997",
                    "Nuklear-Trooper (E=MC2) gespawnt!".to_string(),
                ))
            }
            "STORM BILLY" | "STORMBILLY" => {
                self.spawn_unit(player_id, UnitKind::Stormbilly, tc_spot);
                Some((
                    "Rise of Rome",
                    "Laser-Roboter (Stormbilly) gespawnt!".to_string(),
                ))
            }
            "POW" => {
                self.spawn_unit(player_id, UnitKind::Pow, tc_spot);
                Some((
                    "Rise of Rome",
                    "Baby-Dreirad (POW) mit Schrotflinte gespawnt!".to_string(),
                ))
            }
            "CONVERT THIS!" | "CONVERT THIS" => {
                self.spawn_unit(player_id, UnitKind::SaintFrancis, tc_spot);
                Some((
                    "Rise of Rome",
                    "Saint Francis (Blitz-Priester) gespawnt!".to_string(),
                ))
            }
            "KING ARTHUR" => {
                self.spawn_unit(player_id, UnitKind::DragonBird, tc_spot);
                self.spawn_unit(player_id, UnitKind::DragonBird, tc_spot);
                Some((
                    "Rise of Rome",
                    "2x Fliegender Feuer-Drachenvogel (King Arthur) gespawnt!".to_string(),
                ))
            }
            "GRANTLINKSPENCE" => {
                self.spawn_unit(player_id, UnitKind::LaserBear, tc_spot);
                self.spawn_unit(player_id, UnitKind::LaserBear, tc_spot);
                Some((
                    "Rise of Rome",
                    "2x Tierkönig (Grantlinkspence) gespawnt!".to_string(),
                ))
            }
            "GAIA" => {
                let mut tamed = 0usize;
                let near_animals: Vec<(EntityId, TileCoord)> = self
                    .resources
                    .values()
                    .filter(|r| r.is_huntable && r.alive)
                    .take(6)
                    .map(|r| (r.id, r.tile))
                    .collect();
                for (rid, rtile) in near_animals {
                    self.resources.remove(&rid);
                    self.spawn_unit(player_id, UnitKind::LaserBear, rtile);
                    tamed += 1;
                }
                if tamed == 0 {
                    self.spawn_unit(player_id, UnitKind::LaserBear, tc_spot);
                    tamed = 1;
                }
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.gaia_active = true;
                }
                Some((
                    "Original 1997",
                    format!("Gaia! {tamed} Wildtiere gezähmt und übernommen!"),
                ))
            }
            "MEDUSA" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.medusa_active = true;
                }
                Some((
                    "Original 1997",
                    "Medusa aktiv: Dorfbewohner werden beim Tod zu Reiter -> Katapult!".to_string(),
                ))
            }
            "DARK RAIN" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.dark_rain_active = true;
                }
                Some((
                    "Original 1997",
                    "Dark Rain: Kompositbogenschützen +50% Schaden & +3 Reichweite!".to_string(),
                ))
            }
            "UPSIDFLINTMOBILE" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.upsidflintmobile_active = true;
                }
                Some((
                    "Original 1997",
                    "Upsidflintmobile: Streitwagen-Bogenschützen 2.5x Tempo & 2x Feuerrate!"
                        .to_string(),
                ))
            }
            "BLACK RIDER" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.black_rider_active = true;
                }
                for u in self.units.values_mut() {
                    if u.owner == player_id && u.kind == UnitKind::HorseArcher {
                        u.max_hp = u.max_hp.saturating_mul(2);
                        u.hp = u.max_hp;
                    }
                }
                Some((
                    "Original 1997",
                    "Black Rider: Ber. Bogenschützen 2x HP & werden beim Tod zum Katapult!"
                        .to_string(),
                ))
            }
            "JACK BE NIMBLE" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.jack_be_nimble_active = true;
                }
                Some((
                    "Original 1997",
                    "Jack Be Nimble: Katapulte schleudern Extra-Flächenschaden (+30%)!".to_string(),
                ))
            }
            "HOYOHOYO" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.hoyohoyo_active = true;
                }
                for u in self.units.values_mut() {
                    if u.owner == player_id && u.kind == UnitKind::Priest {
                        u.max_hp = u.max_hp.max(600);
                        u.hp = u.max_hp;
                    }
                }
                Some((
                    "Original 1997",
                    "Turbo-Priester (600 HP + 3x Tempo)".to_string(),
                ))
            }
            "BIG BERTHA" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.big_bertha_active = true;
                }
                Some((
                    "Original 1997",
                    "Super-Katapulte (+80% Schaden, +6 Reichweite)".to_string(),
                ))
            }
            "ICBM" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.icbm_active = true;
                }
                Some((
                    "Original 1997",
                    "Langstrecken-Ballisten (+40 Reichweite)".to_string(),
                ))
            }
            "FLYING DUTCHMAN" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.flying_dutchman_active = true;
                }
                Some((
                    "Original 1997",
                    "Kriegsschiffe können an Land fahren!".to_string(),
                ))
            }
            "DIEDIEDIE" | "HOME RUN" | "HOMERUN" => {
                let my_team = self.players.get(&player_id).map(|p| p.team);
                for p in self.players.values_mut() {
                    if Some(p.team) != my_team {
                        p.defeated = true;
                    }
                }
                Some(("Original 1997", "Sofortsieg ausgelöst!".to_string()))
            }
            "HARI KARI" | "RESIGN" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.defeated = true;
                }
                Some(("Original 1997", "Selbstaufgabe".to_string()))
            }
            "KILL1" | "KILL2" | "KILL3" | "KILL4" | "KILL5" | "KILL6" | "KILL7" | "KILL8" => {
                let slot = norm.as_bytes()[4] - b'1';
                if let Some(target) = self.players.get_mut(&slot) {
                    target.defeated = true;
                    let tname = target.username.clone();
                    Some(("Original 1997", format!("Spieler {tname} besiegt")))
                } else {
                    None
                }
            }
            // --- MODERN CHEATS ---
            "AGEUP" | "FASTAGE" => {
                let new_age = if let Some(p) = self.players.get_mut(&player_id)
                    && let Some((next, _)) = next_age(p.age)
                {
                    p.age = next;
                    Some(next)
                } else {
                    None
                };
                new_age.map(|a| ("Modern", format!("Sofort-Aufstieg in Zeitalter {a:?}")))
            }
            "GIFTALL" => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.grant_cheat_resource(ResourceKind::Food, 2500);
                    p.grant_cheat_resource(ResourceKind::Wood, 2500);
                    p.grant_cheat_resource(ResourceKind::Gold, 2500);
                    p.grant_cheat_resource(ResourceKind::Stone, 2500);
                }
                Some(("Modern", "+2500 von allen 4 Rohstoffen".to_string()))
            }
            "MAXPOP" => {
                self.pop_limit = 200;
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.pop_bonus = p.pop_bonus.saturating_add(50);
                }
                Some(("Modern", "Bev.-Limit auf 200 & +50 Wohnraum".to_string()))
            }
            "GODMODE" => {
                let active = if let Some(p) = self.players.get_mut(&player_id) {
                    p.god_mode = !p.god_mode;
                    p.god_mode
                } else {
                    false
                };
                Some((
                    "Modern",
                    if active {
                        "Unverwundbarkeit AN".to_string()
                    } else {
                        "Unverwundbarkeit AUS".to_string()
                    },
                ))
            }
            "SPAWNARMY" => {
                for kind in [
                    UnitKind::Hoplite,
                    UnitKind::Hoplite,
                    UnitKind::Hoplite,
                    UnitKind::Hoplite,
                    UnitKind::CompositeBowman,
                    UnitKind::CompositeBowman,
                    UnitKind::CompositeBowman,
                    UnitKind::CompositeBowman,
                    UnitKind::WarElephant,
                    UnitKind::WarElephant,
                    UnitKind::Catapult,
                    UnitKind::Catapult,
                    UnitKind::Priest,
                    UnitKind::Priest,
                ] {
                    self.spawn_unit(player_id, kind, tc_spot);
                }
                Some(("Modern", "Elite-Armee (14 Einheiten) gespawnt".to_string()))
            }
            "SPEEDX4" => {
                self.speed_cheat_mult = if self.speed_cheat_mult > 1 { 1 } else { 4 };
                Some((
                    "Modern",
                    if self.speed_cheat_mult > 1 {
                        "4x Turbo-Simulation AN".to_string()
                    } else {
                        "4x Turbo-Simulation AUS".to_string()
                    },
                ))
            }
            "PEACE" => {
                let all_ids: Vec<PlayerId> = self.players.keys().copied().collect();
                for other in all_ids {
                    if other != player_id {
                        if let Some(p) = self.players.get_mut(&player_id) {
                            p.diplomacy.insert(other, DiplomaticStance::Ally);
                        }
                        if let Some(o) = self.players.get_mut(&other) {
                            o.diplomacy.insert(player_id, DiplomaticStance::Ally);
                        }
                    }
                }
                Some(("Modern", "Weltfrieden (alle auf Verbündet)".to_string()))
            }
            _ => None,
        };

        if let Some((category, effect)) = outcome {
            let match_seconds = (self.tick / SIM_TICKS_PER_SECOND) as u32;
            if let Some(p) = self.players.get_mut(&player_id) {
                p.cheats_count = p.cheats_count.saturating_add(1);
            }
            self.cheat_log.push(CheatAuditEntry {
                tick: self.tick,
                match_seconds,
                player_id,
                player_name: pname.clone(),
                code: norm.clone(),
                category: category.to_string(),
                effect: effect.clone(),
            });
            let mins = match_seconds / 60;
            let secs = match_seconds % 60;
            self.push_chat(format!(
                "[{mins:02}:{secs:02}] CHEAT ({category}) {pname}: {norm} -> {effect}"
            ));
            self.emit_event(SoundId::CheatActivated, tc_spot, Some(player_id));
            self.check_victory();
        } else {
            // Treat unknown non-cheat string as normal chat message
            self.push_chat(format!("{pname}: {trimmed}"));
        }
    }
}
