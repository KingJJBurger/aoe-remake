//! Simulation entities: units, buildings, projectiles, resource nodes, artifacts, and player states.

use std::collections::BTreeSet;

use aoe_protocol::lobby::{CivilizationId, PlayerColor};
use aoe_protocol::sim_types::{
    Age, BuildingKind, EntityId, PlayerId, ResourceKind, TechId, TileCoord, UnitKind,
};
use serde::{Deserialize, Serialize};

use crate::data::ResourceCost;
use crate::fixed::FixedVec2;
use crate::ids::{ProjectileKind, SoundId, SpriteId, UnitAnimState};

/// High-level state machine for a unit's current order.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum UnitOrder {
    Idle,
    MoveTo {
        target: TileCoord,
    },
    Gather {
        resource_id: EntityId,
    },
    ReturnResource {
        dropoff_building_id: EntityId,
        last_resource_id: EntityId,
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
    pub path: Vec<TileCoord>,
    pub carry_kind: Option<ResourceKind>,
    pub carry_amount: u16,
    pub action_timer: u16,
    pub facing_left: bool,
    pub anim_state: UnitAnimState,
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
}

/// One-shot audio/visual event emitted during simulation ticks for the renderer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SimEvent {
    pub sound: SoundId,
    pub tile: TileCoord,
    pub owner: Option<PlayerId>,
}

/// Gatherable resource node (berries, trees, gold, stone, huntable gazelle/elephant, shore fish, farms).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResourceNode {
    pub id: EntityId,
    pub kind: ResourceKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub remaining: u32,
    /// True for roamable wild animals (Gazelle / Elephant).
    pub is_huntable: bool,
    /// Optional owner for player-built Farms.
    pub owner: Option<PlayerId>,
}

/// Controllable Ancient Artifact objective on the map (AoE 1 Artifact Victory).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Artifact {
    pub id: EntityId,
    pub tile: TileCoord,
    pub controller_team: Option<u8>,
    pub hold_ticks: u64,
}

/// Per-player economy, age, researched techs, stats, and match status.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerState {
    pub player_id: PlayerId,
    pub user_id: i64,
    pub username: String,
    pub color: PlayerColor,
    pub team: u8,
    pub civ: CivilizationId,
    pub age: Age,
    pub food: u32,
    pub wood: u32,
    pub gold: u32,
    pub stone: u32,
    pub techs: BTreeSet<TechId>,
    pub defeated: bool,
    pub units_killed: u32,
    pub units_lost: u32,
    pub resources_gathered: u64,
}

impl PlayerState {
    #[must_use]
    pub fn has_tech(&self, tech: TechId) -> bool {
        self.techs.contains(&tech)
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
        match kind {
            ResourceKind::Food => self.food = self.food.saturating_add(amount),
            ResourceKind::Wood => self.wood = self.wood.saturating_add(amount),
            ResourceKind::Gold => self.gold = self.gold.saturating_add(amount),
            ResourceKind::Stone => self.stone = self.stone.saturating_add(amount),
        }
        self.resources_gathered = self.resources_gathered.saturating_add(u64::from(amount));
    }

    #[must_use]
    pub fn score(&self) -> u64 {
        (self.resources_gathered / 10)
            + (u64::from(self.units_killed) * 50)
            + ((self.age as u64) * 200)
            + (self.techs.len() as u64 * 100)
    }
}
