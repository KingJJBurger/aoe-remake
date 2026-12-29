use super::{
    BuildingKind, Decision, PlayerCommand, TurnCommand, UnitKind, UnitOrder, find_explore_tile,
};

pub(super) fn deploy_fleet(decision: &Decision, cmds: &mut Vec<TurnCommand>) {
    let Decision {
        world,
        ai_player,
        tc,
        personality,
        player,
        ..
    } = *decision;
    let tc_tile = tc.tile;
    let tc_center = tc.center();
    // 8. Naval Attack, Dock Defense & Water Exploration (`SN 58..70`)
    let idle_warships: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == ai_player
                && matches!(
                    u.kind,
                    UnitKind::WarGalley | UnitKind::Trireme | UnitKind::CatapultTrireme
                )
                && matches!(u.order, UnitOrder::Idle)
        })
        .map(|u| u.id)
        .collect();
    if !idle_warships.is_empty() {
        let defend_dock = personality.is_some_and(|p| p.defend_dock_prio.unwrap_or(0) > 0);
        let dock_intruder = if defend_dock {
            world
                .buildings
                .values()
                .filter(|b| b.owner == ai_player && b.kind == BuildingKind::Dock)
                .find_map(|dock| {
                    let dc = dock.center();
                    world
                        .units
                        .values()
                        .filter(|u| {
                            world.are_enemies(ai_player, u.owner)
                                && dc.distance(u.pos) <= crate::fixed::Fixed::from_int(14)
                        })
                        .min_by_key(|u| (dc.distance(u.pos), u.id))
                        .map(|u| u.id)
                })
        } else {
            None
        };
        if let Some(target_id) = dock_intruder {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::AttackTarget {
                    unit_ids: idle_warships,
                    target_id,
                },
            });
        } else {
            let boat_atk_groups = personality.and_then(|p| p.boat_attack_groups).unwrap_or(1);
            let boat_atk_min = personality.and_then(|p| p.boat_attack_min).unwrap_or(1);
            let boat_atk_max = personality.and_then(|p| p.boat_attack_max).unwrap_or(5);
            let boat_exp_groups = personality.and_then(|p| p.boat_explore_groups).unwrap_or(0);
            if boat_atk_groups > 0 && idle_warships.len() >= usize::from(boat_atk_min.max(1)) {
                let target_ship_or_dock = world
                    .units
                    .values()
                    .filter(|u| world.are_enemies(ai_player, u.owner) && u.kind.is_naval())
                    .min_by_key(|u| (tc_center.distance(u.pos), u.id))
                    .map(|u| u.id)
                    .or_else(|| {
                        world
                            .buildings
                            .values()
                            .filter(|b| {
                                world.are_enemies(ai_player, b.owner)
                                    && b.kind == BuildingKind::Dock
                            })
                            .min_by_key(|b| (tc_center.distance(b.center()), b.id))
                            .map(|b| b.id)
                    });
                if let Some(tid) = target_ship_or_dock {
                    let mut fleet = idle_warships;
                    fleet.truncate(usize::from(boat_atk_max.max(1)));
                    cmds.push(TurnCommand {
                        player_id: ai_player,
                        command: PlayerCommand::AttackTarget {
                            unit_ids: fleet,
                            target_id: tid,
                        },
                    });
                } else if boat_exp_groups > 0
                    && let Some(water_tile) =
                        find_explore_tile(world, player.team, tc_tile, true, world.turn)
                {
                    cmds.push(TurnCommand {
                        player_id: ai_player,
                        command: PlayerCommand::MoveUnits {
                            unit_ids: vec![idle_warships[0]],
                            target: water_tile,
                        },
                    });
                }
            } else if boat_exp_groups > 0
                && let Some(water_tile) =
                    find_explore_tile(world, player.team, tc_tile, true, world.turn)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::MoveUnits {
                        unit_ids: vec![idle_warships[0]],
                        target: water_tile,
                    },
                });
            }
        }
    }
}
