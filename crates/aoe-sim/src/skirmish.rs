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

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct BuildOrder {
    /// DEFAULT.CTY provides (building id, x, y), stored in half tiles.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub sites: Vec<(i16, i16, i16)>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub personality: Option<Personality>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_attack: Option<u64>,
    pub name: String,
    pub buildings: Vec<(u8, BuildingKind, u16)>,
    pub units: Vec<(u8, BuildingKind, UnitKind, u16)>,
    pub techs: Vec<(u8, TechId)>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Personality {
    pub name: String,
    pub attack_min: u8,
    pub attack_max: u8,
    pub attack_groups: u8,
    pub separation: u16,
    pub sentry_range: Option<u8>,
    pub defend_min: u8,
    pub defend_max: u8,
    pub defend_groups: u8,
}

impl BuildOrder {
    /// Limit a raid to the configured group, keeping the minimum garrison
    /// available. A profile with no attack groups still defends its town.
    #[must_use]
    pub fn raid_size(&self, idle: usize, active: usize, tick: u64, fallback: usize) -> usize {
        let Some(p) = &self.personality else {
            return if idle >= fallback { idle } else { 0 };
        };
        let maximum = usize::from(p.attack_max);
        let capacity = usize::from(p.attack_groups) * maximum;
        let reserve = usize::from(p.defend_min) * usize::from(p.defend_groups);
        let available = idle
            .saturating_sub(reserve)
            .min(maximum)
            .min(capacity.saturating_sub(active));
        if available < usize::from(p.attack_min)
            || self.last_attack.is_some_and(|last| {
                tick.saturating_sub(last)
                    < u64::from(p.separation) * crate::world::SIM_TICKS_PER_SECOND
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
        center: TileCoord,
        kind: BuildingKind,
        footprint: u8,
    ) -> Option<TileCoord> {
        let wanted = match kind {
            BuildingKind::WatchTower => 69,
            BuildingKind::StoneWall => 72,
            _ => -1,
        };
        self.sites
            .iter()
            .filter(|&&(id, _, _)| id == wanted)
            .find_map(|&(_, x, y)| {
                let origin = |coord: i32, delta: i16| {
                    coord + (1 + i32::from(delta) - i32::from(footprint)).div_euclid(2)
                };
                let tile = TileCoord::new(origin(center.x, x), origin(center.y, y));
                world
                    .can_place_building_footprint(tile, footprint)
                    .then_some(tile)
            })
    }
}

/// Future controllers can be selected here without changing network commands.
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
        use TileTypeId::{Dirt, ForestFloor, Grass, Sand, Shallows, Water};
        let tiles: Vec<_> = self
            .terrain
            .iter()
            .map(|t| match t {
                1 => Water,
                2 | 6 | 7 => Sand,
                3 | 4 => Shallows,
                10 | 13 | 19 | 20 | 22 => ForestFloor,
                11 | 12 | 14 => Dirt,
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
        }
    }

    pub(crate) fn populate(
        &self,
        world: &mut SimWorld,
        owners: impl Iterator<Item = PlayerId>,
        apply_default_stockpiles: bool,
    ) {
        use ResourceKind::{Food, Gold, Stone, Wood};
        use SpriteId::{
            ResourceBerryBush, ResourceElephant, ResourceFish, ResourceGazelle, ResourceGoldMine,
            ResourceLion, ResourceStoneMine, ResourceTree, ResourceWhale,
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
                264..=272 => {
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
                48 => (Food, ResourceElephant, 300, true),
                65 => (Food, ResourceGazelle, 150, true),
                89 | 126 => (Food, ResourceLion, 100, true),
                52 | 53 | 260 | 263 => (Food, ResourceFish, 250, false),
                370 => (Food, ResourceWhale, 350, false),
                _ => continue,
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
