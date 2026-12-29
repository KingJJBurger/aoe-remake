use super::{
    BuildingKind, Decision, PlayerCommand, ResourceKind, TurnCommand, UnitKind, UnitOrder,
    find_explore_tile, unit_stats,
};

pub(super) fn retreat(decision: &Decision, cmds: &mut Vec<TurnCommand>) {
    let Decision {
        world,
        ai_player,
        tc,
        personality,
        ..
    } = *decision;
    let tc_tile = tc.tile;
    let tc_center = tc.center();
    // 7. Individual wounded unit retreat (`SN 91`: `SNPercentUnitHealthRetreat`)
    if let Some(retreat_hp_pct) =
        personality.and_then(|p| p.unit_retreat_remaining_hp_pct(world.tick))
    {
        let wounded_raiders: Vec<u32> = world
            .units
            .values()
            .filter(|u| {
                u.owner == ai_player
                    && !u.kind.is_naval()
                    && u.kind != UnitKind::Villager
                    && u.max_hp > 0
                    && (u.hp * 100) <= (u.max_hp * i32::from(retreat_hp_pct))
                    && matches!(u.order, UnitOrder::Attack { .. })
                    && tc_center.distance(u.pos) > crate::fixed::Fixed::from_int(10)
            })
            .map(|u| u.id)
            .collect();
        if !wounded_raiders.is_empty() {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::MoveUnits {
                    unit_ids: wounded_raiders,
                    target: tc_tile,
                },
            });
        }
    }
}
pub(super) fn deploy_army(decision: &Decision, cmds: &mut Vec<TurnCommand>) {
    let Decision {
        world,
        ai_player,
        tc,
        personality,
        player,
        plan,
        profile,
        ..
    } = *decision;
    let tc_tile = tc.tile;
    let tc_center = tc.center();
    // 9. Defend priority sites & base, enemy-sighted response (`SN 19..22, 48..57, 72, 92`), and weighted raids (`SN 77..90`)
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
        let sentry_range = personality.map_or(14, |p| p.effective_sentry_range(world.tick));
        let defense_anchor_dist = personality.and_then(|p| p.defense_distance).unwrap_or(4) + 8;

        // Collect high-priority defended anchors (Town + optional Artifacts/Ruins/Gold/Stone/Forage from .PER SN 50..56)
        let mut defend_anchors: Vec<(u8, crate::fixed::FixedVec2, i32)> = vec![(
            personality
                .and_then(|p| p.defend_town_prio)
                .unwrap_or(5)
                .max(1),
            tc_center,
            i32::from(sentry_range),
        )];
        if let Some(p) = personality {
            if p.defend_artifact_prio.unwrap_or(0) > 0 {
                for art in world
                    .artifacts
                    .values()
                    .filter(|a| a.owner == Some(ai_player))
                {
                    defend_anchors.push((
                        p.defend_artifact_prio.unwrap_or(1),
                        art.pos,
                        i32::from(defense_anchor_dist),
                    ));
                }
            }
            if p.defend_ruins_prio.unwrap_or(0) > 0 {
                for ruin in world.ruins.values().filter(|r| r.owner == Some(ai_player)) {
                    defend_anchors.push((
                        p.defend_ruins_prio.unwrap_or(1),
                        crate::fixed::FixedVec2::tile_center(ruin.tile),
                        i32::from(defense_anchor_dist),
                    ));
                }
            }
            let res_prios = [
                (ResourceKind::Gold, p.defend_gold_prio.unwrap_or(0)),
                (ResourceKind::Stone, p.defend_stone_prio.unwrap_or(0)),
                (ResourceKind::Food, p.defend_forage_prio.unwrap_or(0)),
            ];
            for (rkind, prio) in res_prios {
                if prio > 0
                    && let Some(res) = world
                        .resources
                        .values()
                        .filter(|r| {
                            r.remaining > 0
                                && r.kind == rkind
                                && tc_center.distance(crate::fixed::FixedVec2::tile_center(r.tile))
                                    <= crate::fixed::Fixed::from_int(28)
                        })
                        .min_by_key(|r| {
                            tc_center.distance(crate::fixed::FixedVec2::tile_center(r.tile))
                        })
                {
                    defend_anchors.push((
                        prio,
                        crate::fixed::FixedVec2::tile_center(res.tile),
                        i32::from(defense_anchor_dist),
                    ));
                }
            }
        }

        let base_intruder = world
            .units
            .values()
            .filter_map(|u| {
                if !world.are_enemies(ai_player, u.owner) {
                    return None;
                }
                let best_anchor = defend_anchors
                    .iter()
                    .filter(|&&(_, apos, rad)| {
                        apos.distance(u.pos) <= crate::fixed::Fixed::from_int(rad)
                    })
                    .max_by_key(|&&(prio, apos, _)| {
                        (prio, std::cmp::Reverse(apos.distance(u.pos)))
                    })?;
                let dist_tiles = (best_anchor.1.distance(u.pos).raw() / 1000) as i32;
                let score = personality.map_or_else(
                    || i64::from(best_anchor.0) * 1000 - i64::from(dist_tiles),
                    |p| {
                        i64::from(best_anchor.0) * 200
                            + p.score_target(
                                dist_tiles,
                                u.hp,
                                u.max_hp,
                                unit_stats(u.kind).attack,
                                (unit_stats(u.kind).range.raw() / 1000) as i32,
                                0,
                                world.tick,
                                u.id,
                            )
                    },
                );
                Some((score, std::cmp::Reverse(u.id), u.id))
            })
            .max()
            .map(|(_, _, uid)| uid);

        if let Some(intruder_id) = base_intruder {
            let mut defenders = idle_soldiers;
            if let Some(p) = personality.filter(|p| p.defend_groups > 0 && p.defend_max > 0) {
                defenders.truncate(usize::from(p.defend_groups) * usize::from(p.defend_max));
            }
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::AttackTarget {
                    unit_ids: defenders,
                    target_id: intruder_id,
                },
            });
        } else if let Some(p) = personality
            && let Some((sighted_id, sighted_dist)) = world
                .units
                .values()
                .filter(|u| {
                    world.are_enemies(ai_player, u.owner)
                        && world.fog.visibility_at(player.team, u.pos.to_tile())
                            == crate::fog::FOG_VISIBLE
                })
                .map(|u| {
                    let d = (tc_center.distance(u.pos).raw() / 1000) as i32;
                    let sc = p.score_target(
                        d,
                        u.hp,
                        u.max_hp,
                        unit_stats(u.kind).attack,
                        (unit_stats(u.kind).range.raw() / 1000) as i32,
                        0,
                        world.tick,
                        u.id,
                    );
                    (sc, u.id, d)
                })
                .max_by_key(|&(sc, id, _)| (sc, std::cmp::Reverse(id)))
                .map(|(_, id, d)| (id, d))
            && p.sighted_response_count(
                idle_soldiers.len(),
                sighted_dist,
                world.tick,
                plan.and_then(|o| o.last_response),
                plan.and_then(|o| o.last_attack),
            ) > 0
        {
            let respond_n = p.sighted_response_count(
                idle_soldiers.len(),
                sighted_dist,
                world.tick,
                plan.and_then(|o| o.last_response),
                plan.and_then(|o| o.last_attack),
            );
            let mut responders = idle_soldiers;
            responders.truncate(respond_n);
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::AttackTarget {
                    unit_ids: responders,
                    target_id: sighted_id,
                },
            });
        } else if elapsed_secs >= profile.min_raid_secs {
            let mut raiders = idle_soldiers.clone();
            if let Some(order) = plan {
                let active = world.units.values().filter(|u| u.owner == ai_player &&
                    matches!(u.order, UnitOrder::Attack { target_id } if world.buildings.contains_key(&target_id))).count();
                raiders.truncate(order.raid_size(
                    raiders.len(),
                    active,
                    world.tick,
                    profile.raid_squad_size,
                ));
            } else if raiders.len() < profile.raid_squad_size {
                raiders.clear();
            }

            if !raiders.is_empty() {
                let enemy_target = world
                    .buildings
                    .values()
                    .filter(|b| {
                        world.are_enemies(ai_player, b.owner)
                            && world.players.get(&b.owner).is_some_and(|p| !p.defeated)
                    })
                    .max_by_key(|b| {
                        let dist_tiles = (tc_center.distance(b.center()).raw() / 1000) as i32;
                        let score = personality.map_or_else(
                            || -i64::from(dist_tiles),
                            |p| {
                                let b_dmg = if b.kind == BuildingKind::WatchTower {
                                    6
                                } else {
                                    0
                                };
                                let b_rng = if b.kind == BuildingKind::WatchTower {
                                    6
                                } else {
                                    0
                                };
                                p.score_target(
                                    dist_tiles, b.hp, b.max_hp, b_dmg, b_rng, 0, world.tick, b.id,
                                )
                            },
                        );
                        (score, std::cmp::Reverse(b.id))
                    })
                    .map(|b| b.id);

                if let Some(target_id) = enemy_target {
                    cmds.push(TurnCommand {
                        player_id: ai_player,
                        command: PlayerCommand::AttackTarget {
                            unit_ids: raiders,
                            target_id,
                        },
                    });
                }
            } else if personality.is_some_and(|p| p.retreat_after_target_destroyed == Some(1)) {
                // `SN 49`: Recall idle survivors that finished raiding far away back to base
                let town_lim =
                    i32::from(personality.and_then(|p| p.town_max_size).unwrap_or(20)) + 12;
                let far_idle: Vec<u32> = idle_soldiers
                    .iter()
                    .copied()
                    .filter(|id| {
                        tc_center.distance(world.units[id].pos)
                            > crate::fixed::Fixed::from_int(town_lim)
                    })
                    .collect();
                if !far_idle.is_empty() {
                    cmds.push(TurnCommand {
                        player_id: ai_player,
                        command: PlayerCommand::MoveUnits {
                            unit_ids: far_idle,
                            target: tc_tile,
                        },
                    });
                }
            } else if let Some(scout_id) = idle_soldiers.iter().copied().find(|id| {
                world.units[id].kind == UnitKind::Scout
                    || personality.is_some_and(|p| p.explore_groups.unwrap_or(0) > 0)
            }) && let Some(exp_tile) =
                find_explore_tile(world, player.team, tc_tile, false, world.turn)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::MoveUnits {
                        unit_ids: vec![scout_id],
                        target: exp_tile,
                    },
                });
            }
        }
    }
}
