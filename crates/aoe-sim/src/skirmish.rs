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
}

impl Scenario {
    #[must_use]
    pub fn slots(&self) -> usize {
        self.players.len()
    }

    #[must_use]
    pub fn valid(&self) -> bool {
        let n = usize::from(self.side).pow(2);
        matches!(self.side, 120 | 144 | 200)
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

    pub(crate) fn populate(&self, world: &mut SimWorld, owners: impl Iterator<Item = PlayerId>) {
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

        for (slot_idx, owner) in chosen_slots.into_iter().zip(owner_list) {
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
                match id {
                    70 | 162 => {
                        let corner = TileCoord::new(t.x - 1, t.y - 1);
                        if world.can_place_building_footprint(corner, 2) {
                            world.spawn_building(owner, BuildingKind::House, corner, true);
                        }
                    }
                    83 | 17 | 299 => {
                        let kind = match id {
                            17 => UnitKind::TransportShip,
                            299 => UnitKind::Scout,
                            _ => UnitKind::Villager,
                        };
                        world.spawn_unit(owner, kind, t);
                    }
                    _ => {}
                }
            }
        }
    }
}
