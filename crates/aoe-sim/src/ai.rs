//! Deterministic Singleplayer Skirmish AI v2:
//! Gathers food/wood/gold, builds Houses, Farms, Market, Barracks, Archery Range, researches techs,
//! trains mixed infantry & archers, and launches raids.

use aoe_protocol::sim_types::{
    Age, BuildingKind, PlayerCommand, PlayerId, ResourceKind, TechId, TileCoord, TurnCommand,
    UnitKind,
};

use crate::data::{building_stats, tech_stats, unit_stats};
use crate::entity::UnitOrder;
use crate::world::SimWorld;

#[must_use]
pub fn compute_ai_commands(world: &SimWorld, ai_player: PlayerId) -> Vec<TurnCommand> {
    let mut cmds = Vec::new();
    let Some(player) = world.players.get(&ai_player) else {
        return cmds;
    };
    if player.defeated {
        return cmds;
    }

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

    // 1. Send idle villagers to gather Food, Wood, Gold
    for (idx, &vid) in idle_villagers.iter().enumerate() {
        let want_kind = match idx % 4 {
            0 | 1 => ResourceKind::Food,
            2 => ResourceKind::Wood,
            _ => ResourceKind::Gold,
        };
        let target_res = world
            .resources
            .values()
            .filter(|r| r.kind == want_kind)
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

    // 2. Build Houses, Barracks, Farms, Storage Pit, Archery Range
    if !has_incomplete && let Some(&builder) = own_villagers.first() {
        let has_barracks = world
            .buildings
            .values()
            .any(|b| b.owner == ai_player && b.kind == BuildingKind::Barracks);
        let has_storage = world
            .buildings
            .values()
            .any(|b| b.owner == ai_player && b.kind == BuildingKind::StoragePit);
        let has_archery = world
            .buildings
            .values()
            .any(|b| b.owner == ai_player && b.kind == BuildingKind::ArcheryRange);
        let farm_count = world
            .buildings
            .values()
            .filter(|b| b.owner == ai_player && b.kind == BuildingKind::Farm)
            .count();

        let next_build = if pop_now + 1 >= pop_cap && pop_cap < world.pop_limit {
            Some(BuildingKind::House)
        } else if !has_barracks {
            Some(BuildingKind::Barracks)
        } else if farm_count < 2 && player.wood >= 120 {
            Some(BuildingKind::Farm)
        } else if !has_storage {
            Some(BuildingKind::StoragePit)
        } else if player.age >= Age::Tool && !has_archery {
            Some(BuildingKind::ArcheryRange)
        } else {
            None
        };

        if let Some(kind) = next_build {
            let stats = building_stats(kind);
            if player.age >= stats.required_age
                && player.can_afford(stats.cost)
                && let Some(spot) = find_build_spot(world, tc_tile, stats.footprint)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::ConstructBuilding {
                        builder_ids: vec![builder],
                        kind,
                        tile: spot,
                    },
                });
            }
        }
    }

    // 3. Research HuntingDogs / Toolworking at Storage Pit
    if let Some(sp) = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && b.kind == BuildingKind::StoragePit && b.is_complete())
    {
        for tech in [
            TechId::HuntingDogs,
            TechId::Toolworking,
            TechId::LeatherArmor,
        ] {
            let ts = tech_stats(tech);
            if !player.has_tech(tech) && player.age >= ts.required_age && player.can_afford(ts.cost)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::ResearchTech {
                        building_id: sp.id,
                        tech,
                    },
                });
                break;
            }
        }
    }

    // 4. Advance Ages
    if (player.age == Age::Stone && player.food >= 500 && own_villagers.len() >= 5)
        || (player.age == Age::Tool && player.food >= 800)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::AdvanceAge { building_id: tc_id },
        });
    }

    // 5. Train Villagers up to 7
    if own_villagers.len() < 7
        && pop_now < pop_cap
        && tc.train_queue.is_empty()
        && player.can_afford(unit_stats(UnitKind::Villager).cost)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::TrainUnit {
                building_id: tc_id,
                unit_kind: UnitKind::Villager,
            },
        });
    }

    // 6. Train infantry & archers
    if let Some(b) = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && b.kind == BuildingKind::Barracks && b.is_complete())
        && b.train_queue.is_empty()
        && pop_now < pop_cap
    {
        let train_kind = if player.age >= Age::Bronze && player.gold >= 15 {
            UnitKind::Swordsman
        } else if player.age >= Age::Tool {
            UnitKind::Axeman
        } else {
            UnitKind::Clubman
        };
        if player.can_afford(unit_stats(train_kind).cost) {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::TrainUnit {
                    building_id: b.id,
                    unit_kind: train_kind,
                },
            });
        }
    }

    if let Some(ar) = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && b.kind == BuildingKind::ArcheryRange && b.is_complete())
        && ar.train_queue.is_empty()
        && pop_now < pop_cap
        && player.can_afford(unit_stats(UnitKind::Bowman).cost)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::TrainUnit {
                building_id: ar.id,
                unit_kind: UnitKind::Bowman,
            },
        });
    }

    // 7. Launch raid squad once >= 4 idle soldiers ready
    let idle_soldiers: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == ai_player
                && u.kind != UnitKind::Villager
                && u.kind != UnitKind::Priest
                && matches!(u.order, UnitOrder::Idle)
        })
        .map(|u| u.id)
        .collect();

    if idle_soldiers.len() >= 4 {
        let my_team = player.team;
        let enemy_target = world
            .buildings
            .values()
            .filter(|b| {
                world
                    .players
                    .get(&b.owner)
                    .is_some_and(|p| p.team != my_team && !p.defeated)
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
    ];
    for (ox, oy) in offsets {
        let cand = TileCoord::new(anchor.x + ox, anchor.y + oy);
        if world.can_place_building_footprint(cand, footprint) {
            return Some(cand);
        }
    }
    None
}
