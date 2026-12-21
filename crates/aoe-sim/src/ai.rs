//! Deterministic 5-Tier Skirmish AI (`Easiest`, `Easy`, `Moderate`, `Hard`, `Hardest`):
//! Scales economy boom, Age progression (Stone -> Iron), tech tree upgrades,
//! counter-unit military production (Infantry, Archers, Cavalry, Hoplites, Elephants, Siege, Priests),
//! coastal Docks & Warships on water maps, defensive Watch Towers, and multi-wave raids.

use aoe_protocol::lobby::{AiDifficulty, CivilizationId, MapType};
use aoe_protocol::sim_types::{
    Age, BuildingKind, PlayerCommand, PlayerId, ResourceKind, TechId, TileCoord, TurnCommand,
    UnitKind,
};

use crate::data::{
    building_stats, civ_allows_tech, civ_allows_unit, civ_building_cost, civ_unit_cost, next_age,
    tech_stats, unit_stats,
};
use crate::entity::UnitOrder;
use crate::world::SimWorld;

/// Authentic AoE 1 Civilization AI personality strategies (modeled on original `*.AI` scripts!).
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum AiStrategy {
    ChariotRush,
    HoplitePhalanx,
    CavalryRaid,
    InfantryLegion,
    ArcherNaval,
}

#[must_use]
pub const fn civ_ai_strategy(civ: CivilizationId) -> AiStrategy {
    match civ {
        CivilizationId::Egyptian
        | CivilizationId::Assyrian
        | CivilizationId::Hittite
        | CivilizationId::Sumerian => AiStrategy::ChariotRush,
        CivilizationId::Greek | CivilizationId::Macedonian | CivilizationId::Carthaginian => {
            AiStrategy::HoplitePhalanx
        }
        CivilizationId::Yamato
        | CivilizationId::Persian
        | CivilizationId::Shang
        | CivilizationId::Palmyran => AiStrategy::CavalryRaid,
        CivilizationId::Roman | CivilizationId::Choson => AiStrategy::InfantryLegion,
        CivilizationId::Minoan | CivilizationId::Phoenician | CivilizationId::Babylonian => {
            AiStrategy::ArcherNaval
        }
    }
}

#[derive(Clone, Copy)]
struct AiProfile {
    decision_interval_turns: u64,
    villager_cap: usize,
    max_age: Age,
    raid_squad_size: usize,
    max_farms: usize,
    /// Minimum match seconds before AI builds its first Barracks (authentic AoE 1 grace period!).
    min_barracks_secs: u64,
    /// Minimum match seconds before AI launches offensive raids (still defends base if attacked!).
    min_raid_secs: u64,
    builds_towers: bool,
    builds_advanced_military: bool,
    researches_full_techs: bool,
}

const fn ai_profile(diff: AiDifficulty) -> AiProfile {
    match diff {
        AiDifficulty::Easiest => AiProfile {
            decision_interval_turns: 45,
            villager_cap: 4,
            max_age: Age::Tool,
            raid_squad_size: 3,
            max_farms: 1,
            min_barracks_secs: 240, // 4 min peaceful Stone Age build-up
            min_raid_secs: 480,     // 8 min before any offensive raid
            builds_towers: false,
            builds_advanced_military: false,
            researches_full_techs: false,
        },
        AiDifficulty::Easy => AiProfile {
            decision_interval_turns: 28,
            villager_cap: 7,
            max_age: Age::Bronze,
            raid_squad_size: 4,
            max_farms: 2,
            min_barracks_secs: 150, // 2.5 min
            min_raid_secs: 330,     // 5.5 min
            builds_towers: false,
            builds_advanced_military: false,
            researches_full_techs: false,
        },
        AiDifficulty::Moderate => AiProfile {
            decision_interval_turns: 12,
            villager_cap: 11,
            max_age: Age::Iron,
            raid_squad_size: 6,
            max_farms: 3,
            min_barracks_secs: 90, // 1.5 min
            min_raid_secs: 210,    // 3.5 min
            builds_towers: true,
            builds_advanced_military: true,
            researches_full_techs: true,
        },
        AiDifficulty::Hard => AiProfile {
            decision_interval_turns: 5,
            villager_cap: 16,
            max_age: Age::Iron,
            raid_squad_size: 8,
            max_farms: 5,
            min_barracks_secs: 45,
            min_raid_secs: 120,
            builds_towers: true,
            builds_advanced_military: true,
            researches_full_techs: true,
        },
        AiDifficulty::Hardest => AiProfile {
            decision_interval_turns: 2,
            villager_cap: 22,
            max_age: Age::Iron,
            raid_squad_size: 10,
            max_farms: 6,
            min_barracks_secs: 15,
            min_raid_secs: 75,
            builds_towers: true,
            builds_advanced_military: true,
            researches_full_techs: true,
        },
    }
}

#[must_use]
pub fn compute_ai_commands(world: &SimWorld, ai_player: PlayerId) -> Vec<TurnCommand> {
    let mut cmds = Vec::new();
    let Some(player) = world.players.get(&ai_player) else {
        return cmds;
    };
    if player.defeated {
        return cmds;
    }

    let profile = ai_profile(player.ai_difficulty);
    if profile.decision_interval_turns > 1
        && !world.turn.is_multiple_of(profile.decision_interval_turns)
    {
        return cmds;
    }

    let civ = player.civ;
    let Some(tc) = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && b.kind == BuildingKind::TownCenter && b.is_complete())
    else {
        return cmds;
    };
    let tc_id = tc.id;
    let tc_tile = tc.tile;
    let tc_center = tc.center();

    let own_villagers: Vec<u32> = world
        .units
        .values()
        .filter(|u| u.owner == ai_player && u.kind == UnitKind::Villager)
        .map(|u| u.id)
        .collect();

    let idle_villagers: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == ai_player
                && u.kind == UnitKind::Villager
                && matches!(u.order, UnitOrder::Idle)
        })
        .map(|u| u.id)
        .collect();

    // 1. Send idle villagers to gather Food, Wood, Gold, Stone balanced by age
    for (idx, &vid) in idle_villagers.iter().enumerate() {
        let want_kind = match idx % 6 {
            0 | 1 => ResourceKind::Food,
            2 | 3 => ResourceKind::Wood,
            4 => ResourceKind::Gold,
            _ => {
                if player.age >= Age::Tool && profile.builds_towers {
                    ResourceKind::Stone
                } else {
                    ResourceKind::Food
                }
            }
        };
        let target_res = world
            .resources
            .values()
            .filter(|r| r.kind == want_kind && r.owner.is_none_or(|o| o == ai_player))
            .min_by_key(|r| {
                let dx = r.tile.x - tc_tile.x;
                let dy = r.tile.y - tc_tile.y;
                (dx * dx + dy * dy, r.id)
            })
            .or_else(|| {
                world.resources.values().min_by_key(|r| {
                    let dx = r.tile.x - tc_tile.x;
                    let dy = r.tile.y - tc_tile.y;
                    (dx * dx + dy * dy, r.id)
                })
            });

        if let Some(res) = target_res {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::GatherResource {
                    unit_ids: vec![vid],
                    resource_id: res.id,
                },
            });
        }
    }

    let pop_now = world.player_population(ai_player);
    let pop_cap = world.player_pop_capacity(ai_player);
    let has_incomplete = world
        .buildings
        .values()
        .any(|b| b.owner == ai_player && !b.is_complete());

    let count_b = |kind: BuildingKind| -> usize {
        world
            .buildings
            .values()
            .filter(|b| b.owner == ai_player && b.kind == kind)
            .count()
    };

    // 2. Progressive AoE 1 Build Order (Houses -> Eco -> Military -> Bronze/Iron -> Coastal Dock)
    if !has_incomplete && let Some(&builder) = own_villagers.first() {
        let is_water_map = matches!(
            world.map.map_type,
            MapType::Islands
                | MapType::Mediterranean
                | MapType::Coastal
                | MapType::Continental
                | MapType::Narrows
        );

        let elapsed_secs = world.tick / crate::world::SIM_TICKS_PER_SECOND;
        let next_build = if pop_now + 2 >= pop_cap && pop_cap < world.pop_limit {
            Some(BuildingKind::House)
        } else if count_b(BuildingKind::StoragePit) == 0 {
            Some(BuildingKind::StoragePit)
        } else if count_b(BuildingKind::Granary) == 0 {
            Some(BuildingKind::Granary)
        } else if count_b(BuildingKind::Barracks) == 0 && elapsed_secs >= profile.min_barracks_secs
        {
            Some(BuildingKind::Barracks)
        } else if is_water_map && count_b(BuildingKind::Dock) == 0 && player.wood >= 100 {
            Some(BuildingKind::Dock)
        } else if player.age >= Age::Tool && count_b(BuildingKind::Market) == 0 {
            Some(BuildingKind::Market)
        } else if count_b(BuildingKind::Farm) < profile.max_farms
            && player.age >= Age::Tool
            && world
                .buildings
                .values()
                .any(|b| b.owner == ai_player && b.kind == BuildingKind::Market && b.is_complete())
            && player.wood >= 130
        {
            Some(BuildingKind::Farm)
        } else if player.age >= Age::Tool && count_b(BuildingKind::ArcheryRange) == 0 {
            Some(BuildingKind::ArcheryRange)
        } else if player.age >= Age::Tool && count_b(BuildingKind::Stable) == 0 {
            Some(BuildingKind::Stable)
        } else if profile.builds_towers
            && player.age >= Age::Tool
            && count_b(BuildingKind::WatchTower) < 2
            && player.stone >= 150
        {
            Some(BuildingKind::WatchTower)
        } else if profile.builds_advanced_military
            && player.age >= Age::Bronze
            && count_b(BuildingKind::Academy) == 0
        {
            Some(BuildingKind::Academy)
        } else if profile.builds_advanced_military
            && player.age >= Age::Bronze
            && count_b(BuildingKind::SiegeWorkshop) == 0
        {
            Some(BuildingKind::SiegeWorkshop)
        } else if profile.builds_advanced_military
            && player.age >= Age::Bronze
            && count_b(BuildingKind::Temple) == 0
        {
            Some(BuildingKind::Temple)
        } else if profile.researches_full_techs
            && player.age >= Age::Bronze
            && count_b(BuildingKind::GovernmentCenter) == 0
        {
            Some(BuildingKind::GovernmentCenter)
        } else {
            None
        };

        if let Some(kind) = next_build {
            let stats = building_stats(kind);
            let cost = civ_building_cost(civ, kind);
            let spot = if stats.coastal {
                find_dock_spot(world, tc_tile, stats.footprint)
            } else {
                find_build_spot(world, tc_tile, stats.footprint)
            };
            if player.age >= stats.required_age
                && player.can_afford(cost)
                && let Some(tile) = spot
                && world.can_place_building(ai_player, kind, tile)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::ConstructBuilding {
                        builder_ids: vec![builder],
                        kind,
                        tile,
                        append: false,
                    },
                });
            }
        }
    }

    // 3. Research Technologies across Storage Pit, Market, Granary, Government Center, Temple
    let tech_list: &[TechId] = if profile.researches_full_techs {
        &[
            TechId::HuntingDogs,
            TechId::Toolworking,
            TechId::LeatherArmor,
            TechId::Woodworking,
            TechId::Domestication,
            TechId::GoldMining,
            TechId::StoneMining,
            TechId::Wheel,
            TechId::BronzeShield,
            TechId::Metalworking,
            TechId::ScaleArmor,
            TechId::Plow,
            TechId::Artisanship,
            TechId::GuardTower,
            TechId::Architecture,
            TechId::Medicine,
            TechId::Metallurgy,
            TechId::ChainMail,
            TechId::IronShield,
            TechId::Engineering,
            TechId::BallistaTower,
        ]
    } else {
        &[
            TechId::HuntingDogs,
            TechId::Toolworking,
            TechId::LeatherArmor,
        ]
    };

    for &tech in tech_list {
        let ts = tech_stats(tech);
        if player.has_tech(tech) || player.age < ts.required_age || !player.can_afford(ts.cost) {
            continue;
        }
        if let Some(b) = world
            .buildings
            .values()
            .find(|b| b.owner == ai_player && b.kind == ts.building && b.is_complete())
        {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::ResearchTech {
                    building_id: b.id,
                    tech,
                },
            });
            break;
        }
    }

    // 4. Advance Ages up to profile.max_age
    if player.age < profile.max_age
        && own_villagers.len() >= 5
        && let Some((_, cost)) = next_age(player.age)
        && player.can_afford(cost)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::AdvanceAge { building_id: tc_id },
        });
    }

    // 5. Train Villagers up to difficulty cap
    if own_villagers.len() < profile.villager_cap
        && pop_now < pop_cap
        && tc.train_queue.is_empty()
        && player.can_afford(civ_unit_cost(civ, UnitKind::Villager))
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::TrainUnit {
                building_id: tc_id,
                unit_kind: UnitKind::Villager,
            },
        });
    }

    // 6. Train Civ-Personality-driven military army (respects authentic civ tech-tree rules!)
    let strategy = civ_ai_strategy(civ);
    let try_train = |cmds: &mut Vec<TurnCommand>, bkind: BuildingKind, ukind: UnitKind| {
        if pop_now >= pop_cap {
            return;
        }
        if !world.full_tech_tree && !civ_allows_unit(civ, ukind) {
            return;
        }
        let ustats = unit_stats(ukind);
        if player.age < ustats.required_age {
            return;
        }
        if let Some(req_tech) = ustats.required_tech
            && !player.has_tech(req_tech)
        {
            return;
        }
        if !player.can_afford(civ_unit_cost(civ, ukind)) {
            return;
        }
        if let Some(b) = world.buildings.values().find(|b| {
            b.owner == ai_player && b.kind == bkind && b.is_complete() && b.train_queue.is_empty()
        }) {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::TrainUnit {
                    building_id: b.id,
                    unit_kind: ukind,
                },
            });
        }
    };

    // Civ-specific upgrade tech research (e.g. Legion, Phalanx, HeavyCavalry, Wheel, Ballistics)
    if profile.researches_full_techs {
        let strat_techs: &[TechId] = match strategy {
            AiStrategy::InfantryLegion => &[
                TechId::BroadSwordsman,
                TechId::LongSwordsman,
                TechId::Legion,
                TechId::Logistics,
            ],
            AiStrategy::HoplitePhalanx => &[
                TechId::Phalanx,
                TechId::Centurion,
                TechId::Aristocracy,
            ],
            AiStrategy::CavalryRaid => &[
                TechId::HeavyCavalry,
                TechId::Cataphract,
                TechId::Nobility,
                TechId::ArmoredElephant,
            ],
            AiStrategy::ChariotRush => &[
                TechId::Wheel,
                TechId::ScytheChariot,
                TechId::Nobility,
                TechId::Ballistics,
            ],
            AiStrategy::ArcherNaval => &[
                TechId::ImprovedBowman,
                TechId::Ballistics,
                TechId::Alchemy,
                TechId::Juggernaut,
            ],
        };
        for &tech in strat_techs {
            if !player.has_tech(tech) && (world.full_tech_tree || civ_allows_tech(civ, tech)) {
                let ts = tech_stats(tech);
                if player.age >= ts.required_age && player.can_afford(ts.cost)
                    && let Some(tb) = world.buildings.values().find(|b| {
                        b.owner == ai_player && b.kind == ts.building && b.is_complete()
                    })
                {
                    cmds.push(TurnCommand {
                        player_id: ai_player,
                        command: PlayerCommand::ResearchTech {
                            building_id: tb.id,
                            tech,
                        },
                    });
                    break;
                }
            }
        }
    }

    let infantry_kind = if player.age >= Age::Bronze && player.gold >= 15 {
        UnitKind::Swordsman
    } else if player.age >= Age::Tool {
        UnitKind::Axeman
    } else {
        UnitKind::Clubman
    };
    try_train(&mut cmds, BuildingKind::Barracks, infantry_kind);

    let archer_kind = if strategy == AiStrategy::ChariotRush
        && player.age >= Age::Bronze
        && player.has_tech(TechId::Wheel)
    {
        UnitKind::ChariotArcher
    } else if player.age >= Age::Iron && player.gold >= 70 {
        UnitKind::HorseArcher
    } else if player.age >= Age::Bronze && player.gold >= 15 {
        UnitKind::CompositeBowman
    } else {
        UnitKind::Bowman
    };
    try_train(&mut cmds, BuildingKind::ArcheryRange, archer_kind);

    let stable_kind = if strategy == AiStrategy::ChariotRush
        && player.age >= Age::Bronze
        && player.has_tech(TechId::Wheel)
    {
        UnitKind::Chariot
    } else if player.age >= Age::Iron && player.food >= 170 && player.gold >= 40 {
        UnitKind::WarElephant
    } else if strategy == AiStrategy::CavalryRaid
        && player.age >= Age::Bronze
        && player.gold >= 60
        && world.turn.is_multiple_of(3)
    {
        UnitKind::CamelRider
    } else if player.age >= Age::Bronze && player.gold >= 80 {
        UnitKind::Cavalry
    } else if player.age >= Age::Bronze && player.has_tech(TechId::Wheel) {
        UnitKind::Chariot
    } else {
        UnitKind::Scout
    };
    try_train(&mut cmds, BuildingKind::Stable, stable_kind);

    if profile.builds_advanced_military {
        try_train(&mut cmds, BuildingKind::Academy, UnitKind::Hoplite);
        let siege_kind = if world.turn.is_multiple_of(2) {
            UnitKind::Catapult
        } else {
            UnitKind::Ballista
        };
        try_train(&mut cmds, BuildingKind::SiegeWorkshop, siege_kind);
        let priest_count = world
            .units
            .values()
            .filter(|u| u.owner == ai_player && u.kind == UnitKind::Priest)
            .count();
        if priest_count < 2 {
            try_train(&mut cmds, BuildingKind::Temple, UnitKind::Priest);
        }
    }

    // Train fishing, warships & Catapult Triremes at Dock
    let boat_kind = if player.age >= Age::Iron && player.gold >= 75 && world.turn.is_multiple_of(3)
    {
        UnitKind::CatapultTrireme
    } else if player.age >= Age::Bronze && player.gold >= 50 {
        UnitKind::Trireme
    } else if player.age >= Age::Tool {
        UnitKind::WarGalley
    } else {
        UnitKind::FishingBoat
    };
    try_train(&mut cmds, BuildingKind::Dock, boat_kind);

    // 7. Defend base immediately if an enemy intrudes; launch offensive raids only after difficulty grace period!
    let elapsed_secs = world.tick / crate::world::SIM_TICKS_PER_SECOND;
    let idle_soldiers: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == ai_player
                && !u.kind.is_naval()
                && u.kind != UnitKind::Villager
                && u.kind != UnitKind::Priest
                && matches!(u.order, UnitOrder::Idle)
        })
        .map(|u| u.id)
        .collect();

    if !idle_soldiers.is_empty() {
        let base_intruder = world
            .units
            .values()
            .filter(|u| {
                world.are_enemies(ai_player, u.owner)
                    && tc_center.distance(u.pos) <= crate::fixed::Fixed::from_milli(14_000)
            })
            .min_by_key(|u| (tc_center.distance(u.pos), u.id))
            .map(|u| u.id);

        if let Some(intruder_id) = base_intruder {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::AttackTarget {
                    unit_ids: idle_soldiers,
                    target_id: intruder_id,
                },
            });
        } else if elapsed_secs >= profile.min_raid_secs
            && idle_soldiers.len() >= profile.raid_squad_size
        {
            let enemy_target = world
                .buildings
                .values()
                .filter(|b| {
                    world.are_enemies(ai_player, b.owner)
                        && world.players.get(&b.owner).is_some_and(|p| !p.defeated)
                })
                .min_by_key(|b| (tc_center.distance(b.center()), b.id))
                .map(|b| b.id);

            if let Some(target_id) = enemy_target {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::AttackTarget {
                        unit_ids: idle_soldiers,
                        target_id,
                    },
                });
            }
        }
    }

    cmds
}

fn find_build_spot(world: &SimWorld, anchor: TileCoord, footprint: u8) -> Option<TileCoord> {
    let offsets = [
        (4, 2),
        (-4, 2),
        (2, 5),
        (-2, 5),
        (5, -2),
        (-5, -2),
        (0, -6),
        (6, 5),
        (-6, 5),
        (3, -5),
        (-7, -3),
        (7, 0),
        (8, 3),
        (-8, 3),
        (4, 8),
        (-4, -7),
    ];
    for (ox, oy) in offsets {
        let cand = TileCoord::new(anchor.x + ox, anchor.y + oy);
        if world.can_place_building_footprint(cand, footprint) {
            return Some(cand);
        }
    }
    None
}

fn find_dock_spot(world: &SimWorld, anchor: TileCoord, footprint: u8) -> Option<TileCoord> {
    for r in 4_i32..=24 {
        for dy in -r..=r {
            for dx in -r..=r {
                if dx.abs() != r && dy.abs() != r {
                    continue;
                }
                let cand = TileCoord::new(anchor.x + dx, anchor.y + dy);
                if world.map.can_place_dock(cand, footprint) {
                    return Some(cand);
                }
            }
        }
    }
    None
}
