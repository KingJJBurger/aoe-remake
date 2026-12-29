use super::{Age, BuildingKind, BuildingStats, ResourceCost, ResourceKind, UnitKind};

/// Returns original AoE 1 + Rise of Rome building stats (all 17 buildings including Dock).
#[must_use]
pub const fn building_stats(kind: BuildingKind) -> BuildingStats {
    match kind {
        BuildingKind::TownCenter => BuildingStats {
            cost: ResourceCost::new(0, 200, 0, 0),
            max_hp: 600,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 4,
            build_ticks: 1200, // 60s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 7,
            dropoff_food: true,
            dropoff_wood: true,
            dropoff_gold: true,
            dropoff_stone: true,
        },
        BuildingKind::House => BuildingStats {
            cost: ResourceCost::new(0, 30, 0, 0),
            max_hp: 75,
            footprint: 2,
            walkable: false,
            coastal: false,
            pop_provided: 4,
            build_ticks: 400, // 20s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 3,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Granary => BuildingStats {
            cost: ResourceCost::new(0, 120, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 600, // 30s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: true,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::StoragePit => BuildingStats {
            cost: ResourceCost::new(0, 120, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 600, // 30s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 4,
            dropoff_food: true,
            dropoff_wood: true,
            dropoff_gold: true,
            dropoff_stone: true,
        },
        BuildingKind::Barracks => BuildingStats {
            cost: ResourceCost::new(0, 125, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 600, // 30s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Dock => BuildingStats {
            cost: ResourceCost::new(0, 100, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: true,
            pop_provided: 0,
            build_ticks: 1000, // 50s solo (authentic AoE 1)
            required_age: Age::Stone,
            line_of_sight: 5,
            dropoff_food: true,
            dropoff_wood: false,
            dropoff_gold: true,
            dropoff_stone: false,
        },
        BuildingKind::ArcheryRange | BuildingKind::Stable | BuildingKind::Market => BuildingStats {
            cost: ResourceCost::new(0, 150, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 800, // 40s solo (authentic AoE 1)
            required_age: Age::Tool,
            line_of_sight: if matches!(kind, BuildingKind::Market) {
                5
            } else {
                4
            },
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Farm => BuildingStats {
            cost: ResourceCost::new(0, 75, 0, 0),
            max_hp: 50,
            footprint: 2,
            walkable: true,
            coastal: false,
            pop_provided: 0,
            build_ticks: 30 * 20,
            required_age: Age::Tool,
            line_of_sight: 4,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::StoneWall => BuildingStats {
            cost: ResourceCost::new(0, 0, 0, 5),
            max_hp: 200,
            footprint: 1,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 140, // 7s solo (authentic AoE 1)
            required_age: Age::Tool,
            line_of_sight: 3,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::WatchTower => BuildingStats {
            cost: ResourceCost::new(0, 0, 0, 150),
            max_hp: 100,
            footprint: 2,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 80 * 20,
            required_age: Age::Tool,
            line_of_sight: 8,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Temple | BuildingKind::Academy | BuildingKind::SiegeWorkshop => {
            BuildingStats {
                cost: ResourceCost::new(0, 200, 0, 0),
                max_hp: 350,
                footprint: 3,
                walkable: false,
                coastal: false,
                pop_provided: 0,
                build_ticks: 60 * 20,
                required_age: Age::Bronze,
                line_of_sight: if matches!(kind, BuildingKind::Temple) {
                    4
                } else {
                    6
                },
                dropoff_food: false,
                dropoff_wood: false,
                dropoff_gold: false,
                dropoff_stone: false,
            }
        }
        BuildingKind::GovernmentCenter => BuildingStats {
            cost: ResourceCost::new(0, 175, 0, 0),
            max_hp: 350,
            footprint: 3,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 60 * 20,
            required_age: Age::Bronze,
            line_of_sight: 6,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
        BuildingKind::Wonder => BuildingStats {
            cost: ResourceCost::new(0, 1000, 1000, 1000),
            max_hp: 500, // EMPIRES.DAT Wonder (id=276): 500 HP, LOS 4
            footprint: 4,
            walkable: false,
            coastal: false,
            pop_provided: 0,
            build_ticks: 8_000, // EMPIRES.DAT Wonder work=8000 (~400s solo / ~105s with 8 builders)
            required_age: Age::Iron,
            line_of_sight: 4,
            dropoff_food: false,
            dropoff_wood: false,
            dropoff_gold: false,
            dropoff_stone: false,
        },
    }
}

/// Checks whether a building accepts drop-offs for the given resource kind.
#[must_use]
pub const fn accepts_dropoff(kind: BuildingKind, resource: ResourceKind) -> bool {
    let stats = building_stats(kind);
    match resource {
        ResourceKind::Food => stats.dropoff_food,
        ResourceKind::Wood => stats.dropoff_wood,
        ResourceKind::Gold => stats.dropoff_gold,
        ResourceKind::Stone => stats.dropoff_stone,
    }
}

/// Checks whether a building can train the given unit kind.
#[must_use]
pub const fn can_train(building: BuildingKind, unit: UnitKind) -> bool {
    matches!(
        (building, unit),
        (BuildingKind::TownCenter, UnitKind::Villager)
            | (
                BuildingKind::Barracks,
                UnitKind::Clubman | UnitKind::Axeman | UnitKind::Slinger | UnitKind::Swordsman
            )
            | (
                BuildingKind::ArcheryRange,
                UnitKind::Bowman
                    | UnitKind::CompositeBowman
                    | UnitKind::ChariotArcher
                    | UnitKind::HorseArcher
                    | UnitKind::ElephantArcher
            )
            | (
                BuildingKind::Stable,
                UnitKind::Scout
                    | UnitKind::Cavalry
                    | UnitKind::CamelRider
                    | UnitKind::Chariot
                    | UnitKind::WarElephant
            )
            | (BuildingKind::Academy, UnitKind::Hoplite)
            | (BuildingKind::Temple, UnitKind::Priest)
            | (
                BuildingKind::SiegeWorkshop,
                UnitKind::Catapult | UnitKind::Ballista
            )
            | (
                BuildingKind::Dock,
                UnitKind::FishingBoat
                    | UnitKind::TradeBoat
                    | UnitKind::WarGalley
                    | UnitKind::Trireme
                    | UnitKind::TransportShip
                    | UnitKind::CatapultTrireme
            )
    )
}
