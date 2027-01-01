//! Optional local inputs. Replays carry the selected map and plans, never filesystem paths.
use crate::entity::{Artifact, Ruin};
use crate::fixed::FixedVec2;
use crate::ids::{SpriteId, TileTypeId};
use crate::map::IsoMap;
use crate::world::SimWorld;
use aoe_protocol::lobby::{CivilizationId, MapType};
use aoe_protocol::sim_types::{BuildingKind, PlayerId, ResourceKind, TechId, TileCoord, UnitKind};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// One ordered step from a classic 1997 `.AI` script (`B`, `U`/`T`, `R`, `C`).
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "op")]
pub enum BuildStep {
    Build {
        phase: u8,
        building: BuildingKind,
        target: u16,
        #[serde(default)]
        batch: u8,
    },
    Train {
        phase: u8,
        building: BuildingKind,
        unit: UnitKind,
        target: u16,
        #[serde(default)]
        batch: u8,
    },
    Tech {
        phase: u8,
        tech: TechId,
    },
    Age {
        phase: u8,
        target: u8,
    },
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct BuildOrder {
    /// DEFAULT.CTY provides (building id, x, y), stored in half tiles.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub sites: Vec<(i16, i16, i16)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub personality: Option<Personality>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_attack: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_response: Option<u64>,
    pub name: String,
    pub buildings: Vec<(u8, BuildingKind, u16)>,
    pub units: Vec<(u8, BuildingKind, UnitKind, u16)>,
    pub techs: Vec<(u8, TechId)>,
    /// Exact interleaved `.AI` file sequence (preserving `B`, `U`, `T` batch limits, `R`, and `C`).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub steps: Vec<BuildStep>,
}

/// Complete Ensemble Studios `.PER` personality parameter set (SN 0..219).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Personality {
    pub name: String,
    // --- Civilian allocation & town planning (SN 0..5, 18, 35, 73..74, 84..87, 101) ---
    pub pct_civ_explorers: Option<u8>,
    pub pct_civ_builders: Option<u8>,
    pub pct_civ_gatherers: Option<u8>,
    pub cap_civ_explorers: Option<i16>,
    pub cap_civ_builders: Option<i16>,
    pub cap_civ_gatherers: Option<i16>,
    pub total_explorers: Option<u8>,
    pub min_civ_explorers: Option<u8>,
    pub town_min_size: Option<u8>,
    pub town_max_size: Option<u8>,
    pub storage_pit_max_dist: Option<u8>,
    pub granary_max_dist: Option<u8>,
    pub num_wall_gates: Option<u8>,
    pub size_wall_gates: Option<u8>,
    pub build_frequency: Option<u8>,
    // --- Attack groups, coordination, scaling & retreat (SN 16, 26, 30..31, 36, 40..41, 46..49, 71, 91, 93..99, 102..103, 143) ---
    pub attack_min: u8,
    pub attack_max: u8,
    pub attack_groups: u8,
    pub separation: u16,
    pub separation_randomness: Option<u16>,
    pub attack_size_randomness: Option<u8>,
    pub scaling_frequency: Option<u16>,
    pub scale_min_attack: Option<i16>,
    pub scale_max_attack: Option<i16>,
    pub scale_health_retreat: Option<i16>,
    pub scale_death_retreat: Option<i16>,
    pub scale_unit_health_retreat: Option<i16>,
    pub group_fill_method: Option<u8>,
    pub attack_gather_spacing: Option<u8>,
    pub attack_coordination: Option<u8>,
    pub retreat_after_target_destroyed: Option<u8>,
    pub lock_attack_and_response: Option<u8>,
    pub attack_intelligence: Option<u8>,
    pub task_ungrouped_soldiers: Option<u8>,
    pub health_retreat_pct: Option<u8>,
    pub death_retreat_pct: Option<u8>,
    pub unit_health_retreat_pct: Option<u8>,
    // --- Defense, sentry & enemy-sighted response (SN 19..20, 22, 25, 28, 34, 38, 48, 50..57, 70, 72, 92, 100) ---
    pub sentry_range: Option<u8>,
    pub sentry_variation: Option<u8>,
    pub defend_min: u8,
    pub defend_max: u8,
    pub defend_groups: u8,
    pub defense_distance: Option<u8>,
    pub defend_overlap_distance: Option<u8>,
    pub zero_priority_dist: Option<u8>,
    pub enemy_sighted_response_pct: Option<u8>,
    pub enemy_sighted_response_dist: Option<u16>,
    pub attack_response_separation: Option<u16>,
    pub max_gaia_attack_response: Option<u8>,
    pub defend_gold_prio: Option<u8>,
    pub defend_stone_prio: Option<u8>,
    pub defend_forage_prio: Option<u8>,
    pub defend_ruins_prio: Option<u8>,
    pub defend_artifact_prio: Option<u8>,
    pub defend_town_prio: Option<u8>,
    pub defend_dock_prio: Option<u8>,
    // --- Land exploration groups (SN 42..44) ---
    pub explore_groups: Option<u8>,
    pub explore_min: Option<u8>,
    pub explore_max: Option<u8>,
    // --- Naval attack, defense, exploration & escorts (SN 58..69) ---
    pub boat_attack_groups: Option<u8>,
    pub boat_attack_min: Option<u8>,
    pub boat_attack_max: Option<u8>,
    pub boat_explore_groups: Option<u8>,
    pub boat_explore_min: Option<u8>,
    pub boat_explore_max: Option<u8>,
    pub boat_defend_groups: Option<u8>,
    pub boat_defend_min: Option<u8>,
    pub boat_defend_max: Option<u8>,
    pub trade_escorts: Option<u8>,
    pub fish_escorts: Option<u8>,
    pub transport_escorts: Option<u8>,
    // --- Target evaluation weights & tactical cadence (SN 75..83, 88..90, 218..219) ---
    pub group_commander_method: Option<u8>,
    pub consecutive_idle_limit: Option<u8>,
    pub target_eval_distance: Option<i16>,
    pub target_eval_hp: Option<i16>,
    pub target_eval_damage: Option<i16>,
    pub target_eval_kills: Option<i16>,
    pub target_eval_ally_prox: Option<i16>,
    pub target_eval_rof: Option<i16>,
    pub target_eval_randomness: Option<i16>,
    pub target_eval_attempts: Option<i16>,
    pub target_eval_range: Option<i16>,
    pub tactical_update_freq: Option<u8>,
    pub easiest_reaction_pct: Option<u8>,
    pub easier_reaction_pct: Option<u8>,
    /// Verbatim SN parameter table (`SN_id -> i32`) from the `.PER` file.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub raw_params: BTreeMap<u16, i32>,
}

impl Personality {
    /// Returns the number of villagers allowed to build/repair concurrently (`SN 4`).
    #[must_use]
    pub fn builder_cap(&self) -> usize {
        match self.cap_civ_builders {
            Some(c) if c > 0 => usize::try_from(c).unwrap_or(1).clamp(1, 4),
            Some(-1) => 2,
            _ => 1,
        }
    }

    /// Returns desired civilian explorer count (`SN 3` & `SN 35`, capped conservatively).
    #[must_use]
    pub fn desired_civ_explorers(&self, total_villagers: usize) -> usize {
        let pct = usize::from(self.pct_civ_explorers.unwrap_or(0));
        let min_e = usize::from(self.min_civ_explorers.unwrap_or(0));
        let by_pct = usize::from(pct > 0 && total_villagers >= 4);
        let desired = min_e.max(by_pct);
        match self.cap_civ_explorers {
            Some(c) if c >= 0 => desired.min(usize::try_from(c).unwrap_or(0)).min(2),
            _ => desired.min(2),
        }
    }

    /// Returns the remaining HP percentage threshold below which an individual unit retreats (`SN 91` + `SN 97`).
    /// In AoE 1 `.PER` files, `SNPercentUnitHealthRetreat = 90` means retreat after losing 90% HP (<= 10% left).
    #[must_use]
    pub fn unit_retreat_remaining_hp_pct(&self, tick: u64) -> Option<u8> {
        let base_damage_pct = i32::from(self.unit_health_retreat_pct?);
        if base_damage_pct >= 99 {
            return None; // Fights to the death (e.g. SUPERA_1 / DEFENS_1)
        }
        let scale_steps = self.scaling_steps(tick);
        let delta = i32::from(self.scale_unit_health_retreat.unwrap_or(0)) * scale_steps;
        let damage_pct = (base_damage_pct + delta).clamp(20, 99);
        if damage_pct >= 99 {
            None
        } else {
            Some((100 - damage_pct).clamp(1, 80) as u8)
        }
    }

    /// Returns deterministic scaling steps elapsed since match start (`SN 99`, minutes).
    #[must_use]
    pub fn scaling_steps(&self, tick: u64) -> i32 {
        let freq_min = u64::from(self.scaling_frequency.unwrap_or(0));
        if freq_min == 0 {
            return 0;
        }
        let elapsed_mins = tick / (crate::world::SIM_TICKS_PER_SECOND * 60);
        i32::try_from((elapsed_mins / freq_min).min(12)).unwrap_or(12)
    }

    /// Returns `(min_size, max_size)` for offensive attack groups accounting for scaling (`SN 93..94, 98..99`).
    #[must_use]
    pub fn effective_attack_bounds(&self, tick: u64) -> (usize, usize) {
        let steps = self.scaling_steps(tick);
        let base_min =
            i32::from(self.attack_min) + i32::from(self.scale_min_attack.unwrap_or(0)) * steps;
        let base_max =
            i32::from(self.attack_max) + i32::from(self.scale_max_attack.unwrap_or(0)) * steps;
        let rand_span = i32::from(self.attack_size_randomness.unwrap_or(0));
        let jitter = if rand_span > 0 {
            let h = (tick
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add(1_442_695_040_888_963_407))
                >> 33;
            let span = (rand_span * 2 + 1) as u64;
            (h % span) as i32 - rand_span
        } else {
            0
        };
        let min_sz = usize::try_from((base_min + jitter).max(0)).unwrap_or(0);
        let max_sz = usize::try_from((base_max + jitter).max(0)).unwrap_or(0);
        (min_sz.min(max_sz), max_sz)
    }

    /// Returns effective attack separation time in seconds (`SN 46` + deterministic `SN 102` jitter).
    #[must_use]
    pub fn effective_separation_secs(&self, tick: u64) -> u64 {
        let base = i64::from(self.separation);
        let rand_span = i64::from(self.separation_randomness.unwrap_or(0));
        if rand_span <= 0 {
            return u64::from(self.separation);
        }
        let h = (tick
            .wrapping_mul(2_862_933_555_777_941_757)
            .wrapping_add(3_037_000_493))
            >> 32;
        let span = (rand_span * 2 + 1) as u64;
        let jitter = (h % span) as i64 - rand_span;
        u64::try_from((base + jitter).max(0)).unwrap_or(0)
    }

    /// Evaluates a candidate enemy target using the authentic `.PER` target evaluation weights
    /// (`SN 77` distance, `SN 78` HP, `SN 79` damage capability, `SN 81` ally proximity, `SN 82` ROF,
    /// `SN 83` randomness, `SN 90` range). Higher score = preferred target.
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn score_target(
        &self,
        dist_tiles: i32,
        hp: i32,
        max_hp: i32,
        damage: i32,
        range_tiles: i32,
        ally_prox: i32,
        tick: u64,
        target_id: u32,
    ) -> i64 {
        let w_dist = i64::from(self.target_eval_distance.unwrap_or(5));
        let w_hp = i64::from(self.target_eval_hp.unwrap_or(1));
        let w_dmg = i64::from(self.target_eval_damage.unwrap_or(1));
        let w_ally = i64::from(self.target_eval_ally_prox.unwrap_or(0));
        let w_rof = i64::from(self.target_eval_rof.unwrap_or(0));
        let w_range = i64::from(self.target_eval_range.unwrap_or(0));
        let w_jitter = i64::from(self.target_eval_randomness.unwrap_or(0));

        // Closer targets score higher; lower remaining HP % scores higher; higher attack/range scores higher
        let dist_term = (200 - i64::from(dist_tiles).clamp(0, 200)) * w_dist;
        let hp_missing_pct = if max_hp > 0 {
            100 - (i64::from(hp).clamp(0, i64::from(max_hp)) * 100) / i64::from(max_hp)
        } else {
            0
        };
        let hp_term = hp_missing_pct * w_hp;
        let dmg_term = i64::from(damage.max(0)) * 5 * w_dmg;
        let range_term = i64::from(range_tiles.max(0)) * 4 * w_range;
        let ally_term = i64::from(ally_prox.max(0)) * 6 * w_ally;
        let rof_term = i64::from(i32::from(damage > 0)) * 10 * w_rof;
        let jitter_term = if w_jitter > 0 {
            let h = (tick
                .wrapping_add(u64::from(target_id) * 2_654_435_761)
                .wrapping_mul(6_364_136_223_846_793_005))
                >> 40;
            i64::try_from(h % 32).unwrap_or(0) * w_jitter
        } else {
            0
        };

        dist_term + hp_term + dmg_term + range_term + ally_term + rof_term + jitter_term
    }

    /// Checks whether an enemy-sighted response is permitted by `SN 19`, `SN 20`, `SN 48`, and `SN 71`.
    #[must_use]
    pub fn sighted_response_count(
        &self,
        idle_count: usize,
        dist_tiles: i32,
        tick: u64,
        last_response: Option<u64>,
        last_attack: Option<u64>,
    ) -> usize {
        let pct = usize::from(self.enemy_sighted_response_pct.unwrap_or(0));
        let max_dist = i32::from(self.enemy_sighted_response_dist.unwrap_or(0));
        if pct == 0 || max_dist <= 0 || dist_tiles > max_dist || idle_count == 0 {
            return 0;
        }
        let resp_sep = u64::from(self.attack_response_separation.unwrap_or(30))
            * crate::world::SIM_TICKS_PER_SECOND;
        if last_response.is_some_and(|last| tick.saturating_sub(last) < resp_sep) {
            return 0;
        }
        if self.lock_attack_and_response.unwrap_or(0) > 0
            && last_attack.is_some_and(|last| tick.saturating_sub(last) < resp_sep)
        {
            return 0;
        }
        ((idle_count * pct).div_ceil(100)).clamp(1, idle_count)
    }

    /// Effective sentry detection radius (`SN 22` + deterministic variation `SN 72`).
    #[must_use]
    pub fn effective_sentry_range(&self, tick: u64) -> u8 {
        let base = self.sentry_range.unwrap_or(14);
        let var = self.sentry_variation.unwrap_or(0);
        if var == 0 {
            return base;
        }
        let span = u64::from(var) * 2 + 1;
        let offset = ((tick / 40) % span) as i16 - i16::from(var);
        u8::try_from((i16::from(base) + offset).clamp(4, 32)).unwrap_or(base)
    }

    /// Effective tactical decision interval in turns (`SN 88`, scaled by `SN 218/219` on Easy/Easiest).
    #[must_use]
    pub fn effective_decision_interval(
        &self,
        base_interval: u64,
        diff: aoe_protocol::lobby::AiDifficulty,
    ) -> u64 {
        let freq = u64::from(self.tactical_update_freq.unwrap_or(0));
        let mut interval = if freq > 0 {
            // Original SNTacticalUpdateFrequency is in seconds (~2s = 20 turns at 10 turns/sec).
            // Blend gently with difficulty interval so Hardest stays snappy while respecting profile cadence.
            base_interval.max(freq * 2)
        } else {
            base_interval
        };
        let react_pct = match diff {
            aoe_protocol::lobby::AiDifficulty::Easiest => self.easiest_reaction_pct,
            aoe_protocol::lobby::AiDifficulty::Easy => self.easier_reaction_pct,
            _ => None,
        };
        if let Some(pct) = react_pct
            && pct > 0
            && pct < 100
        {
            interval = (interval * 100 / u64::from(pct).max(10)).min(120);
        }
        interval.max(1)
    }
}

impl BuildOrder {
    /// Limit a raid to the configured group, keeping the minimum garrison
    /// available. A profile with no attack groups still defends its town.
    #[must_use]
    pub fn raid_size(&self, idle: usize, active: usize, tick: u64, fallback: usize) -> usize {
        let Some(p) = &self.personality else {
            return if idle >= fallback { idle } else { 0 };
        };
        let (min_sz, maximum) = p.effective_attack_bounds(tick);
        let capacity = usize::from(p.attack_groups) * maximum;
        let reserve = usize::from(p.defend_min) * usize::from(p.defend_groups);
        let available = idle
            .saturating_sub(reserve)
            .min(maximum)
            .min(capacity.saturating_sub(active));
        let sep_secs = p.effective_separation_secs(tick);
        if available < min_sz
            || self.last_attack.is_some_and(|last| {
                tick.saturating_sub(last) < sep_secs * crate::world::SIM_TICKS_PER_SECOND
            })
        {
            return 0;
        }
        available
    }

    #[must_use]
    pub fn building_site(
        &self,
        world: &SimWorld,
        player_id: PlayerId,
        center: TileCoord,
        kind: BuildingKind,
        footprint: u8,
    ) -> Option<TileCoord> {
        let wanted = match kind {
            BuildingKind::WatchTower => 69,
            BuildingKind::StoneWall => 72,
            _ => -1,
        };
        let max_town = self
            .personality
            .as_ref()
            .and_then(|p| p.town_max_size)
            .map(i32::from);
        self.sites
            .iter()
            .filter(|&&(id, _, _)| id == wanted)
            .find_map(|&(_, x, y)| {
                let origin = |coord: i32, delta: i16| {
                    coord + (1 + i32::from(delta) - i32::from(footprint)).div_euclid(2)
                };
                let tile = TileCoord::new(origin(center.x, x), origin(center.y, y));
                let within_town = max_town.is_none_or(|lim| {
                    (tile.x - center.x).abs().max((tile.y - center.y).abs()) <= lim + 4
                });
                (within_town && world.can_place_building(player_id, kind, tile)).then_some(tile)
            })
    }
}

/// Future controllers can be selected here without changing network commands.
#[allow(clippy::large_enum_variant)]
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum AiController {
    #[default]
    BuiltIn,
    Classic(BuildOrder),
}

pub type OrderCatalog = BTreeMap<CivilizationId, Vec<BuildOrder>>;

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct LocalSetup {
    pub map: Option<Scenario>,
    pub controllers: BTreeMap<PlayerId, AiController>,
}

/// Optional extra win trigger for a locally edited skirmish.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[repr(u8)]
pub enum Goal {
    #[default]
    Standard,
    Bronze,
    Iron,
    Food,
    Gold,
    Kills,
}

impl Goal {
    #[must_use]
    pub fn winner(self, world: &SimWorld) -> Option<u8> {
        use aoe_protocol::sim_types::Age;
        if self == Self::Standard {
            return None;
        }
        world
            .players
            .values()
            .find(|p| {
                !p.defeated
                    && match self {
                        Self::Standard => false,
                        Self::Bronze => p.age >= Age::Bronze,
                        Self::Iron => p.age >= Age::Iron,
                        Self::Food => p.food_gathered >= 5000,
                        Self::Gold => p.gold_gathered >= 2000,
                        Self::Kills => p.units_killed >= 20,
                    }
            })
            .map(|p| p.team)
    }
}

/// Local scenario rules are declarative and never execute scripts from a map.
#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub enum Condition {
    Seconds,
    Food,
    Wood,
    Gold,
    Stone,
    Kills,
    Buildings,
    Razed,
    Conversions,
    Age,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub enum Effect {
    Victory,
    Food,
    Wood,
    Gold,
    Stone,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct Trigger {
    /// 0 applies once per player. 1..8 select the corresponding lobby slot.
    pub slot: u8,
    pub condition: Condition,
    pub threshold: u32,
    pub effect: Effect,
    pub amount: u32,
    #[serde(default)]
    pub fired: u8,
}

impl Trigger {
    fn valid(self, slots: usize) -> bool {
        usize::from(self.slot) <= slots
            && (1..=999_999).contains(&self.threshold)
            && (self.condition != Condition::Age || self.threshold <= 4)
            && (self.effect == Effect::Victory || (1..=99_999).contains(&self.amount))
            && self.fired == 0
    }

    pub(crate) fn apply(
        &mut self,
        player: &mut crate::entity::PlayerState,
        seconds: u64,
    ) -> Option<String> {
        let id = player.player_id;
        if player.defeated
            || id >= 8
            || (self.slot != 0 && self.slot != id + 1)
            || self.fired & (1 << id) != 0
        {
            return None;
        }
        let value = match self.condition {
            Condition::Seconds => seconds,
            Condition::Food => player.food_gathered,
            Condition::Wood => player.wood_gathered,
            Condition::Gold => player.gold_gathered,
            Condition::Stone => player.stone_gathered,
            Condition::Kills => u64::from(player.units_killed),
            Condition::Buildings => u64::from(player.buildings_constructed),
            Condition::Razed => u64::from(player.buildings_razed),
            Condition::Conversions => u64::from(player.units_converted),
            Condition::Age => u64::from(player.age as u8) + 1,
        };
        if value < u64::from(self.threshold) {
            return None;
        }
        self.fired |= 1 << id;
        let (stock, label) = match self.effect {
            Effect::Victory => return Some(format!("Spieler {} erreicht das Siegesziel.", id + 1)),
            Effect::Food => (&mut player.food, "Nahrung"),
            Effect::Wood => (&mut player.wood, "Holz"),
            Effect::Gold => (&mut player.gold, "Gold"),
            Effect::Stone => (&mut player.stone, "Stein"),
        };
        *stock = stock.saturating_add(self.amount);
        Some(format!(
            "Spieler {} erhält {} {label}.",
            id + 1,
            self.amount
        ))
    }
}

type Object = (u16, u16, u16);

fn json_num_to_u32(n: &serde_json::Number) -> u32 {
    if let Some(u) = n.as_u64() {
        return u32::try_from(u).unwrap_or(u32::MAX);
    }
    if let Some(i) = n.as_i64() {
        return u32::try_from(i.max(0)).unwrap_or(u32::MAX);
    }
    let s = n.to_string();
    let int_part = s.split('.').next().unwrap_or("0");
    int_part
        .parse::<i64>()
        .map_or(0, |v| u32::try_from(v.max(0)).unwrap_or(u32::MAX))
}

fn de_stockpiles<'de, D>(de: D) -> Result<Vec<[u32; 4]>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw: Vec<[serde_json::Number; 4]> = Vec::deserialize(de)?;
    Ok(raw
        .into_iter()
        .map(|row| row.map(|v| json_num_to_u32(&v)))
        .collect())
}

fn de_diplomacy<'de, D>(de: D) -> Result<Vec<Vec<u8>>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw: Vec<Vec<serde_json::Number>> = Vec::deserialize(de)?;
    Ok(raw
        .into_iter()
        .map(|row| {
            row.into_iter()
                .map(|v| json_num_to_u32(&v).min(255) as u8)
                .collect()
        })
        .collect())
}

fn de_cameras<'de, D>(de: D) -> Result<Vec<[u16; 2]>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw: Vec<[serde_json::Number; 2]> = Vec::deserialize(de)?;
    Ok(raw
        .into_iter()
        .map(|row| row.map(|v| json_num_to_u32(&v).min(u32::from(u16::MAX)) as u16))
        .collect())
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Scenario {
    #[serde(default)]
    pub goal: Goal,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub triggers: Vec<Trigger>,
    pub side: u16,
    terrain: Vec<u8>,
    height: Vec<u8>,
    gaia: Vec<Object>,
    players: Vec<Vec<Object>>,
    /// Authentic `.SCN` starting stockpiles per slot (`[food, wood, gold, stone]`).
    #[serde(
        default,
        skip_serializing_if = "Vec::is_empty",
        deserialize_with = "de_stockpiles"
    )]
    pub stockpiles: Vec<[u32; 4]>,
    /// Authentic `.SCN` initial diplomacy matrix (`2=Ally, 3=Enemy, 4=Neutral`).
    #[serde(
        default,
        skip_serializing_if = "Vec::is_empty",
        deserialize_with = "de_diplomacy"
    )]
    pub diplomacy: Vec<Vec<u8>>,
    /// Authentic `.SCN` initial camera focus `[x, y]` per slot (integer tile coordinates).
    #[serde(
        default,
        skip_serializing_if = "Vec::is_empty",
        deserialize_with = "de_cameras"
    )]
    pub cameras: Vec<[u16; 2]>,
}

impl Scenario {
    #[must_use]
    pub fn slots(&self) -> usize {
        self.players.len()
    }

    #[must_use]
    pub fn valid(&self) -> bool {
        let n = usize::from(self.side).pow(2);
        matches!(self.side, 48 | 72 | 96 | 120 | 144 | 200)
            && self.triggers.len() <= 24
            && self.triggers.iter().all(|t| t.valid(self.slots()))
            && self.terrain.len() == n
            && self.height.len() == n
            && self.height.iter().all(|&h| h <= 8)
            && (2..=8).contains(&self.slots())
            && self.gaia.len() <= n * 2
            && self
                .players
                .iter()
                .all(|row| row.len() <= 1000 && row.iter().any(|o| matches!(o.0, 83 | 109)))
            && self
                .gaia
                .iter()
                .chain(self.players.iter().flatten())
                .all(|&(_, x, y)| x < self.side && y < self.side)
    }

    pub(crate) fn terrain_map(&self, map_type: MapType) -> IsoMap {
        use TileTypeId::{DeepWater, Dirt, ForestFloor, Grass, Sand, Shallows, Water};
        let tiles: Vec<_> = self
            .terrain
            .iter()
            .map(|t| match t {
                1 => Water,
                2 | 6 | 7 => Sand,
                3 | 4 => Shallows,
                10 | 13 | 19 | 20 => ForestFloor,
                11 | 12 | 14 => Dirt,
                22 => DeepWater,
                _ => Grass,
            })
            .collect();
        let forest_density = tiles
            .iter()
            .map(|t| if *t == ForestFloor { 255 } else { 0 })
            .collect();
        IsoMap {
            width: self.side,
            height: self.side,
            map_type,
            blocked: vec![false; tiles.len()],
            tiles,
            forest_density,
            elevation: self.height.clone(),
            spawn_candidates: vec![],
            cliffs: vec![],
            decorations: vec![],
        }
    }

    pub(crate) fn populate(
        &self,
        world: &mut SimWorld,
        owners: impl Iterator<Item = PlayerId>,
        apply_default_stockpiles: bool,
    ) {
        use crate::map::{DecorKind, MapDecoration};
        use ResourceKind::{Food, Gold, Stone, Wood};
        use SpriteId::{
            ResourceBerryBush, ResourceCrocodile, ResourceElephant, ResourceFish, ResourceGazelle,
            ResourceGoldMine, ResourceLion, ResourceStoneMine, ResourceTree, ResourceWhale,
        };
        let owner_list: Vec<PlayerId> = owners.collect();
        let num_players = owner_list.len().min(self.players.len());

        // Spawn gaia resources FIRST so Nomad scattered villagers never land inside forests!
        for &(kind, x, y) in &self.gaia {
            let tile = TileCoord::new(x.into(), y.into());
            let (resource, sprite, amount, huntable) = match kind {
                80 => {
                    if world.map.is_walkable(tile) || world.map.is_navigable(tile) {
                        let i = world.map.index(tile).unwrap();
                        world.map.tiles[i] = TileTypeId::Shallows;
                    }
                    continue;
                }
                264..=273 => {
                    if world.map.is_walkable(tile) {
                        world.map.cliffs.push(tile);
                        world.map.set_blocked(tile, true);
                    }
                    continue;
                }
                158 => {
                    let id = world.alloc_id();
                    world.ruins.insert(
                        id,
                        Ruin {
                            id,
                            tile,
                            owner: None,
                            controller_team: None,
                            hold_ticks: 0,
                        },
                    );
                    continue;
                }
                159 => {
                    let id = world.alloc_id();
                    world.artifacts.insert(
                        id,
                        Artifact {
                            id,
                            tile,
                            pos: FixedVec2::tile_center(tile),
                            owner: None,
                            controller_team: None,
                            hold_ticks: 0,
                            path: vec![],
                            target_tile: None,
                            board_transport_id: None,
                            aboard_transport_id: None,
                            facing_dir: 1,
                            moving: false,
                        },
                    );
                    continue;
                }
                56
                | 113
                | 114
                | 121
                | 129
                | 134..=153
                | 161
                | 192..=195
                | 197
                | 198
                | 203
                | 226
                | 365..=367 => (Wood, ResourceTree, 75, false),
                59 => (Food, ResourceBerryBush, 150, false),
                66 => (Gold, ResourceGoldMine, 400, false),
                102 => (Stone, ResourceStoneMine, 250, false),
                1 => (Food, ResourceCrocodile, 100, true),
                48 => (Food, ResourceElephant, 300, true),
                65 => (Food, ResourceGazelle, 150, true),
                89 | 126 => (Food, ResourceLion, 100, true),
                52 | 53 | 260 | 263 => (Food, ResourceFish, 250, false),
                370 => (Food, ResourceWhale, 350, false),
                _ => {
                    if let Some(decor) = DecorKind::from_classic_oid(kind)
                        && world.map.is_walkable(tile)
                    {
                        world
                            .map
                            .decorations
                            .push(MapDecoration { tile, kind: decor });
                    }
                    continue;
                }
            };
            world.spawn_resource(resource, sprite, tile, amount, huntable, None);
        }

        if world.is_nomad() {
            for &owner in &owner_list {
                world.spawn_nomad_villagers(owner);
            }
            return;
        }

        // Compute each scenario slot's anchor point so when fewer players play on an 8-player map
        // (e.g. 4 players on "Am Scheideweg 8"), Farthest-Point Sampling spreads players maximally
        // around the map instead of clumping slots 0..3 next to each other!
        let anchors: Vec<(i64, i64)> = self
            .players
            .iter()
            .map(|objs| {
                let (_, x, y) = objs
                    .iter()
                    .find(|o| o.0 == 109)
                    .or_else(|| objs.iter().find(|o| o.0 == 83))
                    .unwrap();
                (i64::from(*x), i64::from(*y))
            })
            .collect();

        let mut chosen_slots: Vec<usize> = if num_players < self.players.len() && num_players > 0 {
            let mut picked = vec![0usize];
            while picked.len() < num_players {
                let mut best_idx = None;
                let mut best_min_d2 = -1i64;
                for i in 0..self.players.len() {
                    if picked.contains(&i) {
                        continue;
                    }
                    let (ax, ay) = anchors[i];
                    let min_d2 = picked
                        .iter()
                        .map(|&j| {
                            let (bx, by) = anchors[j];
                            (ax - bx).pow(2) + (ay - by).pow(2)
                        })
                        .min()
                        .unwrap_or(0);
                    if min_d2 > best_min_d2 {
                        best_min_d2 = min_d2;
                        best_idx = Some(i);
                    }
                }
                if let Some(bi) = best_idx {
                    picked.push(bi);
                } else {
                    break;
                }
            }
            picked.sort_unstable();
            picked
        } else {
            (0..num_players).collect()
        };

        // Original AoE 1 "Feste Positionen": when disabled (default), shuffle spawn slots by seed!
        if !world.fixed_positions && chosen_slots.len() > 1 {
            world.shuffle_indices(&mut chosen_slots);
        }

        let slot_to_owner: Vec<(usize, PlayerId)> =
            chosen_slots.into_iter().zip(owner_list).collect();

        // Apply authentic `.SCN` diplomacy matrix when present (2=Ally, 3=Enemy, 4=Neutral)
        if !self.diplomacy.is_empty() {
            use aoe_protocol::sim_types::DiplomaticStance;
            for &(s_a, pid_a) in &slot_to_owner {
                if let Some(row) = self.diplomacy.get(s_a) {
                    for &(s_b, pid_b) in &slot_to_owner {
                        if pid_a == pid_b {
                            continue;
                        }
                        if let Some(&rel) = row.get(s_b) {
                            let stance = match rel {
                                2 => Some(DiplomaticStance::Ally),
                                4 => Some(DiplomaticStance::Neutral),
                                3 => Some(DiplomaticStance::Enemy),
                                _ => None,
                            };
                            if let Some(st) = stance
                                && let Some(p) = world.players.get_mut(&pid_a)
                            {
                                p.diplomacy.insert(pid_b, st);
                            }
                        }
                    }
                }
            }
        }

        for (slot_idx, owner) in slot_to_owner {
            // Apply authentic `.SCN` starting stockpiles when using Default starting resources
            if apply_default_stockpiles
                && let Some(&[f, w, g, s]) = self.stockpiles.get(slot_idx)
                && (f > 0 || w > 0 || g > 0 || s > 0)
                && let Some(p) = world.players.get_mut(&owner)
            {
                p.food = f;
                p.wood = w;
                p.gold = g;
                p.stone = s;
            }
            let objects = &self.players[slot_idx];
            // Free skirmishes need a town center even on nomad scenario maps.
            let (_, x, y) = objects
                .iter()
                .find(|o| o.0 == 109)
                .or_else(|| objects.iter().find(|o| o.0 == 83))
                .unwrap();
            let origin = TileCoord::new(i32::from(*x) - 1, i32::from(*y) - 1);
            let mut spot = origin;
            'search: for radius in 0i32..=24 {
                for dy in -radius..=radius {
                    for dx in -radius..=radius {
                        if dx.abs().max(dy.abs()) != radius {
                            continue;
                        }
                        let t = TileCoord::new(origin.x + dx, origin.y + dy);
                        if world.can_place_building_footprint(t, 3) {
                            spot = t;
                            break 'search;
                        }
                    }
                }
            }
            world
                .map
                .spawn_candidates
                .push(TileCoord::new(spot.x + 1, spot.y + 1));
            world.spawn_building(owner, BuildingKind::TownCenter, spot, true);
            for &(id, x, y) in objects {
                let t = TileCoord::new(x.into(), y.into());
                if let Some(bkind) = Self::scn_building_kind(id) {
                    let fp = i32::from(crate::data::building_stats(bkind).footprint);
                    let corner = TileCoord::new(t.x - fp / 2, t.y - fp / 2);
                    if world.can_place_building_footprint(corner, fp as u8) {
                        world.spawn_building(owner, bkind, corner, true);
                    }
                } else if let Some(ukind) = Self::scn_unit_kind(id) {
                    world.spawn_unit(owner, ukind, t);
                }
            }
        }
    }

    /// Maps authentic `EMPIRES.DAT VER 3.7` building IDs from `.SCN` player object lists.
    const fn scn_building_kind(id: u16) -> Option<BuildingKind> {
        match id {
            70 | 154 | 162 => Some(BuildingKind::House),
            12 | 132 => Some(BuildingKind::Barracks),
            87 => Some(BuildingKind::ArcheryRange),
            86 | 101 => Some(BuildingKind::Stable),
            45 | 133 => Some(BuildingKind::Dock),
            68 => Some(BuildingKind::Granary),
            103 | 105 => Some(BuildingKind::StoragePit),
            84 | 116 => Some(BuildingKind::Market),
            104 => Some(BuildingKind::Temple),
            0 => Some(BuildingKind::Academy),
            49 => Some(BuildingKind::SiegeWorkshop),
            82 => Some(BuildingKind::GovernmentCenter),
            79 | 199 | 69 | 278 => Some(BuildingKind::WatchTower),
            72 | 117 | 155 => Some(BuildingKind::StoneWall),
            50 => Some(BuildingKind::Farm),
            276 => Some(BuildingKind::Wonder),
            _ => None,
        }
    }

    /// Maps authentic `EMPIRES.DAT VER 3.7` unit IDs from `.SCN` player object lists.
    const fn scn_unit_kind(id: u16) -> Option<UnitKind> {
        match id {
            83 | 119 | 120 | 122 | 123 | 124 | 251 => Some(UnitKind::Villager),
            73 => Some(UnitKind::Clubman),
            74 => Some(UnitKind::Axeman),
            75..=77 | 282 => Some(UnitKind::Swordsman),
            4 | 5 => Some(UnitKind::Bowman),
            6 => Some(UnitKind::CompositeBowman),
            299 => Some(UnitKind::Scout),
            37 | 38 | 283 => Some(UnitKind::Cavalry),
            40 => Some(UnitKind::Chariot),
            41 => Some(UnitKind::ChariotArcher),
            39 | 281 => Some(UnitKind::HorseArcher),
            46 => Some(UnitKind::WarElephant),
            25 => Some(UnitKind::ElephantArcher),
            93 | 94 => Some(UnitKind::Hoplite),
            125 => Some(UnitKind::Priest),
            35 | 36 | 280 => Some(UnitKind::Catapult),
            11 | 279 => Some(UnitKind::Ballista),
            13 | 14 => Some(UnitKind::FishingBoat),
            15 | 16 => Some(UnitKind::TradeBoat),
            17 | 18 => Some(UnitKind::TransportShip),
            19 | 20 => Some(UnitKind::WarGalley),
            21 => Some(UnitKind::Trireme),
            250 | 277 => Some(UnitKind::CatapultTrireme),
            _ => None,
        }
    }
}
