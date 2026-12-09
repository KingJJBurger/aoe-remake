//! Deterministic Singleplayer Skirmish AI for engaging offline testing & battles.
//!
//! Produces standard `TurnCommand`s fed through the exact same `SimWorld::execute_command` pipeline.

use aoe_protocol::sim_types::{
    Age, BuildingKind, PlayerCommand, PlayerId, ResourceKind, TileCoord, TurnCommand, UnitKind,
};

use crate::data::{building_stats, unit_stats};
use crate::entity::UnitOrder;
use crate::world::SimWorld;

/// Computes deterministic AI commands for `ai_player` once per second (every 20 ticks).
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

    // 1. Send idle villagers to alternate between Food and Wood near Town Center
    for (idx, &vid) in idle_villagers.iter().enumerate() {
        let want_kind = if idx % 2 == 0 {
            ResourceKind::Food
        } else {
            ResourceKind::Wood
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

    // 2. Build a House if near pop capacity
    let pop_now = world.player_population(ai_player);
    let pop_cap = world.player_pop_capacity(ai_player);
    let has_incomplete_building = world
        .buildings
        .values()
        .any(|b| b.owner == ai_player && !b.is_complete());

    if !has_incomplete_building
        && pop_now + 1 >= pop_cap
        && pop_cap < world.pop_limit
        && player.can_afford(building_stats(BuildingKind::House).cost)
        && let Some(&builder) = own_villagers.first()
        && let Some(spot) = find_build_spot(world, tc_tile, 2)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![builder],
                kind: BuildingKind::House,
                tile: spot,
            },
        });
    }

    // 3. Build a Barracks if none exists
    let barracks_id = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && b.kind == BuildingKind::Barracks)
        .map(|b| b.id);

    if barracks_id.is_none()
        && !has_incomplete_building
        && player.can_afford(building_stats(BuildingKind::Barracks).cost)
        && let Some(&builder) = own_villagers.first()
        && let Some(spot) = find_build_spot(world, tc_tile, 3)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::ConstructBuilding {
                builder_ids: vec![builder],
                kind: BuildingKind::Barracks,
                tile: spot,
            },
        });
    }

    // 4. Advance to Tool Age when food allows
    if player.age == Age::Stone && player.food >= 500 && own_villagers.len() >= 5 {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::AdvanceAge { building_id: tc_id },
        });
    }

    // 5. Train Villagers up to 6
    if own_villagers.len() < 6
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

    // 6. Train military at Barracks
    if let Some(bid) = barracks_id
        && let Some(b) = world.buildings.get(&bid)
        && b.is_complete()
        && b.train_queue.is_empty()
        && pop_now < pop_cap
    {
        let train_kind = if player.age >= Age::Tool {
            UnitKind::Axeman
        } else {
            UnitKind::Clubman
        };
        if player.can_afford(unit_stats(train_kind).cost) {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::TrainUnit {
                    building_id: bid,
                    unit_kind: train_kind,
                },
            });
        }
    }

    // 7. Send military squad to scout / raid nearest enemy base once >= 3 idle soldiers ready
    let idle_soldiers: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == ai_player
                && u.kind != UnitKind::Villager
                && matches!(u.order, UnitOrder::Idle)
        })
        .map(|u| u.id)
        .collect();

    if idle_soldiers.len() >= 3 {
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
    ];
    for (ox, oy) in offsets {
        let cand = TileCoord::new(anchor.x + ox, anchor.y + oy);
        if world.can_place_building_footprint(cand, footprint) {
            return Some(cand);
        }
    }
    None
}
