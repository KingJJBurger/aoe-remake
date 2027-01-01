//! Simulation entities: units, corpses, buildings, projectiles, resource nodes, artifacts, and player states.

use std::collections::{BTreeMap, BTreeSet};

use aoe_protocol::lobby::{AiDifficulty, CivilizationId, PlayerColor};
use aoe_protocol::sim_types::{
    Age, BuildingKind, DiplomaticStance, EntityId, PlayerId, ResourceKind, TechId, TileCoord,
    UnitKind, UnitStance,
};
use serde::{Deserialize, Serialize};

use crate::data::ResourceCost;
use crate::fixed::FixedVec2;
use crate::ids::{ProjectileKind, SoundId, SpriteId, UnitAnimState, VillagerRole};

/// High-level state machine for a unit's current order.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum UnitOrder {
    Idle,
    MoveTo {
        target: TileCoord,
    },
    AttackMove {
        target: TileCoord,
    },
    Patrol {
        origin: TileCoord,
        target: TileCoord,
        going_to_target: bool,
    },
    Gather {
        resource_id: EntityId,
    },
    ReturnResource {
        dropoff_building_id: EntityId,
        last_resource_id: EntityId,
    },
    TradeDock {
        home_dock_id: EntityId,
        target_dock_id: EntityId,
        carrying_gold: u32,
        #[serde(default)]
        carrying_cargo: u32,
        going_to_target: bool,
    },
    BoardTransport {
        transport_id: EntityId,
    },
    UnloadAt {
        target: TileCoord,
    },
    Build {
        building_id: EntityId,
    },
    Repair {
        building_id: EntityId,
    },
    Attack {
        target_id: EntityId,
    },
    Heal {
        target_id: EntityId,
    },
    Convert {
        target_id: EntityId,
        progress: u16,
    },
}

/// A deterministic unit inside `SimWorld`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Unit {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub pos: FixedVec2,
    pub hp: i32,
    pub max_hp: i32,
    pub order: UnitOrder,
    pub stance: UnitStance,
    pub guard_pos: FixedVec2,
    pub path: Vec<TileCoord>,
    pub carry_kind: Option<ResourceKind>,
    pub carry_amount: u16,
    pub action_timer: u16,
    /// Fractional tick credit carried across harvests and drop-offs.
    #[serde(default)]
    pub gather_remainder: u16,
    /// Remaining wind-up ticks before a ranged attack releases its projectile (`EMPIRES.DAT` `frame_delay`).
    #[serde(default)]
    pub attack_windup_ticks: u16,
    /// Total wind-up ticks of the active attack cycle (used for continuous sprite frame sync).
    #[serde(default)]
    pub attack_windup_total_ticks: u16,
    pub facing_left: bool,
    /// 8-way facing compass (`0=E, 1=SE, 2=S, 3=SW, 4=W, 5=NW, 6=N, 7=NE`).
    pub facing_dir: u8,
    pub anim_state: UnitAnimState,
    #[serde(default)]
    pub villager_role: VillagerRole,
    /// Queued follow-up orders (Shift-click builder queue / Arbeiterkette!).
    #[serde(default)]
    pub queued_orders: Vec<UnitOrder>,
    /// Land units embarked aboard a `TransportShip` (max 5, or 10 with HeavyTransport).
    pub passengers: Vec<Unit>,
    #[serde(default)]
    pub medusa_stage: u8,
    /// Priest Faith meter (`0..=1000`, 1000 = ready to convert; recharges faster with Fanaticism).
    #[serde(default = "default_priest_faith")]
    pub faith: u16,
    /// Resource type traded by a `TradeBoat` (authentic 1997 Dock trade: Wood, Food, or Stone -> Gold).
    #[serde(default = "default_trade_resource")]
    pub trade_resource: ResourceKind,
}

const fn default_priest_faith() -> u16 {
    1_000
}

const fn default_trade_resource() -> ResourceKind {
    ResourceKind::Wood
}

/// Fading fallen unit playing its 0 A.D. death animation before decaying.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Corpse {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub sprite: SpriteId,
    pub pos: FixedVec2,
    pub facing_left: bool,
    pub remaining_ticks: u16,
    pub max_ticks: u16,
}

/// Active production item in a building's training queue.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrainQueueItem {
    pub kind: UnitKind,
    pub remaining_ticks: u16,
    pub total_ticks: u16,
}

/// A deterministic building inside `SimWorld`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Building {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: BuildingKind,
    pub tile: TileCoord,
    pub footprint: u8,
    pub hp: i32,
    pub max_hp: i32,
    pub build_progress: u16,
    pub build_required: u16,
    #[serde(default)]
    pub research: Option<crate::research::ResearchOrder>,
    pub train_queue: Vec<TrainQueueItem>,
    pub attack_timer: u16,
    pub rally_point: Option<TileCoord>,
}

impl Building {
    #[must_use]
    pub const fn is_complete(&self) -> bool {
        self.build_progress >= self.build_required
    }

    #[must_use]
    pub const fn center(&self) -> FixedVec2 {
        let half = (self.footprint as i32) / 2;
        FixedVec2::tile_center(TileCoord::new(self.tile.x + half, self.tile.y + half))
    }
}

/// Ranged projectile flying through fixed-point space (arrows, stones, boulders, ballista bolts).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Projectile {
    pub id: EntityId,
    pub owner: PlayerId,
    pub attacker_kind: UnitKind,
    pub kind: ProjectileKind,
    pub start: FixedVec2,
    pub pos: FixedVec2,
    pub target_id: EntityId,
    pub target_pos: FixedVec2,
    pub damage: i32,
    pub splash_radius: i64,
    /// True if fired with Ballistics leading aim or against a building/static target.
    #[serde(default = "default_true_bool")]
    pub ballistic_aim: bool,
    /// True if fired by a player with Alchemy (flaming arrows, bolts, and catapult boulders).
    #[serde(default)]
    pub flaming: bool,
}

const fn default_true_bool() -> bool {
    true
}

/// One-shot audio/visual event emitted during simulation ticks for the renderer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SimEvent {
    pub sound: SoundId,
    pub tile: TileCoord,
    pub owner: Option<PlayerId>,
}

/// Gatherable resource node (berries, trees, gold, stone, huntable gazelle/elephant, shore/deep fish, farms).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResourceNode {
    pub id: EntityId,
    pub kind: ResourceKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub pos: FixedVec2,
    pub remaining: u32,
    /// True for wild animals (Gazelle / Elephant).
    pub is_huntable: bool,
    /// Living wildlife HP (Gazelle=8, Elephant=45); must be hunted to 0 HP before meat can be butchered!
    pub hp: i32,
    pub max_hp: i32,
    pub alive: bool,
    pub facing_dir: u8,
    /// Wildlife anim state: 0=Idle/Graze, 1=Move/Flee, 2=Attack, 3=Dead Carcass.
    pub anim_state: u8,
    pub flee_target: Option<TileCoord>,
    pub aggro_unit_id: Option<EntityId>,
    pub action_timer: u16,
    /// Deterministic sub-unit accumulator (milli-food, 1000 = 1 food) for rotting animal carcasses.
    #[serde(default)]
    pub decay_milli_accum: u16,
    /// Optional owner for player-built Farms.
    pub owner: Option<PlayerId>,
}

/// Controllable Ancient Artifact objective on the map (AoE 1 Artifact Victory).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Artifact {
    pub id: EntityId,
    pub tile: TileCoord,
    #[serde(default)]
    pub pos: FixedVec2,
    #[serde(default)]
    pub owner: Option<PlayerId>,
    pub controller_team: Option<u8>,
    pub hold_ticks: u64,
    #[serde(default)]
    pub path: Vec<TileCoord>,
    #[serde(default)]
    pub target_tile: Option<TileCoord>,
    #[serde(default)]
    pub board_transport_id: Option<EntityId>,
    #[serde(default)]
    pub aboard_transport_id: Option<EntityId>,
    #[serde(default)]
    pub facing_dir: u8,
    #[serde(default)]
    pub moving: bool,
}

/// Capturable Ancient Ruin objective on the map (AoE 1 Ruins 2000-year Victory).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Ruin {
    pub id: EntityId,
    pub tile: TileCoord,
    #[serde(default)]
    pub owner: Option<PlayerId>,
    pub controller_team: Option<u8>,
    pub hold_ticks: u64,
}

/// Walkable debris left behind when a building is destroyed (`Rubble_1x1/2x2/3x3`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RubbleMarker {
    pub id: EntityId,
    pub tile: TileCoord,
    pub footprint: u8,
    pub remaining_ticks: u16,
}

/// Per-player economy, age, researched techs, diplomacy, AI config, stats, and match status.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[allow(clippy::struct_excessive_bools)]
pub struct PlayerState {
    pub player_id: PlayerId,
    pub user_id: i64,
    pub username: String,
    pub color: PlayerColor,
    pub team: u8,
    pub civ: CivilizationId,
    pub is_ai: bool,
    pub ai_difficulty: AiDifficulty,
    pub age: Age,
    pub food: u32,
    pub wood: u32,
    pub gold: u32,
    pub stone: u32,
    pub techs: BTreeSet<TechId>,
    pub diplomacy: BTreeMap<PlayerId, DiplomaticStance>,
    pub defeated: bool,
    pub units_killed: u32,
    pub units_lost: u32,
    pub resources_gathered: u64,
    #[serde(default)]
    pub food_gathered: u64,
    #[serde(default)]
    pub wood_gathered: u64,
    #[serde(default)]
    pub gold_gathered: u64,
    #[serde(default)]
    pub stone_gathered: u64,
    #[serde(default)]
    pub buildings_constructed: u32,
    #[serde(default)]
    pub buildings_razed: u32,
    #[serde(default)]
    pub units_converted: u32,
    #[serde(default)]
    pub peak_villagers: u16,
    #[serde(default)]
    pub peak_army: u16,
    #[serde(default)]
    pub tribute_sent: u64,
    #[serde(default)]
    pub tool_age_secs: Option<u32>,
    #[serde(default)]
    pub bronze_age_secs: Option<u32>,
    #[serde(default)]
    pub iron_age_secs: Option<u32>,
    #[serde(default)]
    pub cheats_count: u32,
    #[serde(default)]
    pub auto_reseed_farms: bool,
    #[serde(default)]
    pub pop_bonus: u16,
    #[serde(default)]
    pub god_mode: bool,
    #[serde(default)]
    pub steroids_mode: bool,
    #[serde(default)]
    pub hoyohoyo_active: bool,
    #[serde(default)]
    pub big_bertha_active: bool,
    #[serde(default)]
    pub icbm_active: bool,
    #[serde(default)]
    pub flying_dutchman_active: bool,
    #[serde(default)]
    pub jack_be_nimble_active: bool,
    #[serde(default)]
    pub dark_rain_active: bool,
    #[serde(default)]
    pub upsidflintmobile_active: bool,
    #[serde(default)]
    pub black_rider_active: bool,
    #[serde(default)]
    pub medusa_active: bool,
    #[serde(default)]
    pub gaia_active: bool,
}

impl PlayerState {
    #[must_use]
    pub fn has_tech(&self, tech: TechId) -> bool {
        self.techs.contains(&tech)
    }

    #[must_use]
    pub fn tribute_fee_pct(&self, full_tech_tree: bool) -> u32 {
        if self.has_tech(TechId::Coinage)
            || (self.civ == CivilizationId::Palmyran && !full_tech_tree)
        {
            0
        } else {
            25
        }
    }

    #[must_use]
    pub fn stance_toward(&self, other: PlayerId) -> DiplomaticStance {
        if other == self.player_id {
            return DiplomaticStance::Ally;
        }
        self.diplomacy
            .get(&other)
            .copied()
            .unwrap_or(DiplomaticStance::Enemy)
    }

    #[must_use]
    pub const fn can_afford(&self, cost: ResourceCost) -> bool {
        self.food >= cost.food
            && self.wood >= cost.wood
            && self.gold >= cost.gold
            && self.stone >= cost.stone
    }

    pub fn deduct(&mut self, cost: ResourceCost) -> bool {
        if !self.can_afford(cost) {
            return false;
        }
        self.food -= cost.food;
        self.wood -= cost.wood;
        self.gold -= cost.gold;
        self.stone -= cost.stone;
        true
    }

    pub fn add_resource(&mut self, kind: ResourceKind, amount: u32) {
        let amt64 = u64::from(amount);
        match kind {
            ResourceKind::Food => {
                self.food = self.food.saturating_add(amount);
                self.food_gathered = self.food_gathered.saturating_add(amt64);
            }
            ResourceKind::Wood => {
                self.wood = self.wood.saturating_add(amount);
                self.wood_gathered = self.wood_gathered.saturating_add(amt64);
            }
            ResourceKind::Gold => {
                self.gold = self.gold.saturating_add(amount);
                self.gold_gathered = self.gold_gathered.saturating_add(amt64);
            }
            ResourceKind::Stone => {
                self.stone = self.stone.saturating_add(amount);
                self.stone_gathered = self.stone_gathered.saturating_add(amt64);
            }
        }
        self.resources_gathered = self.resources_gathered.saturating_add(amt64);
    }

    /// Grants cheat resources without inflating normal economy gathered totals.
    pub fn grant_cheat_resource(&mut self, kind: ResourceKind, amount: u32) {
        match kind {
            ResourceKind::Food => self.food = self.food.saturating_add(amount),
            ResourceKind::Wood => self.wood = self.wood.saturating_add(amount),
            ResourceKind::Gold => self.gold = self.gold.saturating_add(amount),
            ResourceKind::Stone => self.stone = self.stone.saturating_add(amount),
        }
    }

    #[must_use]
    pub fn economy_score(&self) -> u64 {
        (self.resources_gathered / 10)
            + (self.tribute_sent / 10)
            + (u64::from(self.buildings_constructed) * 25)
    }

    #[must_use]
    pub fn military_score(&self) -> u64 {
        (u64::from(self.units_killed) * 50) + (u64::from(self.buildings_razed) * 75)
    }

    #[must_use]
    pub fn tech_score(&self) -> u64 {
        ((self.age as u64) * 200) + (self.techs.len() as u64 * 100)
    }

    #[must_use]
    pub fn religion_score(&self) -> u64 {
        u64::from(self.units_converted) * 80
    }

    #[must_use]
    pub fn score(&self) -> u64 {
        self.economy_score() + self.military_score() + self.tech_score() + self.religion_score()
    }
}
