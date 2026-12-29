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
use crate::research::{Research, ResearchStatus};
use crate::world::SimWorld;
mod economy;

/// Immutable inputs shared by the ordered decision stages of a single AI turn.
struct Decision<'a> {
    world: &'a SimWorld,
    ai_player: PlayerId,
    tc: &'a crate::entity::Building,
    player: &'a crate::entity::PlayerState,
    profile: AiProfile,
    plan: Option<&'a crate::skirmish::BuildOrder>,
    personality: Option<&'a crate::skirmish::Personality>,
}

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
    let plan = match world.controllers.get(&ai_player) {
        Some(crate::skirmish::AiController::Classic(order)) => Some(order),
        _ => None,
    };
    let personality = plan.and_then(|p| p.personality.as_ref());
    let decision_interval = personality.map_or(profile.decision_interval_turns, |p| {
        p.effective_decision_interval(profile.decision_interval_turns, player.ai_difficulty)
    });
    // Stagger AI decision turns across player IDs so 7 AI players don't spike on the exact same tick!
    if decision_interval > 1
        && !(world.turn + u64::from(ai_player)).is_multiple_of(decision_interval)
    {
        return cmds;
    }

    let civ = player.civ;
    let Some(tc) = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && b.kind == BuildingKind::TownCenter && b.is_complete())
    else {
        // Nomad mode or rebuilt base: build/finish the first Town Center with idle villagers!
        let idle_vils: Vec<u32> = world
            .units
            .values()
            .filter(|u| {
                u.owner == ai_player
                    && u.kind == UnitKind::Villager
                    && matches!(u.order, UnitOrder::Idle)
            })
            .map(|u| u.id)
            .collect();
        if !idle_vils.is_empty() {
            if let Some(unfinished_tc) = world
                .buildings
                .values()
                .find(|b| b.owner == ai_player && b.kind == BuildingKind::TownCenter)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::RepairBuilding {
                        builder_ids: idle_vils,
                        building_id: unfinished_tc.id,
                        append: false,
                    },
                });
            } else if player.can_afford(civ_building_cost(civ, BuildingKind::TownCenter))
                && let Some(anchor) = world.units.get(&idle_vils[0]).map(|u| u.pos.to_tile())
                && let Some(spot) = find_build_spot(world, ai_player, anchor, 3)
            {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::ConstructBuilding {
                        builder_ids: idle_vils,
                        kind: BuildingKind::TownCenter,
                        tile: spot,
                        append: false,
                    },
                });
            }
        }
        return cmds;
    };
    let decision = Decision {
        world,
        ai_player,
        tc,
        player,
        profile,
        plan,
        personality,
    };
    let tc_tile = tc.tile;
    let tc_center = tc.center();
    economy::manage_economy(&decision, &mut cmds);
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

    cmds
}

/// Finds a resource-adjacent spot for `StoragePit` (`SN 86`) or `Granary` (`SN 87`) when a `.PER` profile is active.
fn find_dropoff_spot(
    world: &SimWorld,
    player_id: PlayerId,
    tc_tile: TileCoord,
    kind: BuildingKind,
    footprint: u8,
    personality: Option<&crate::skirmish::Personality>,
) -> Option<TileCoord> {
    let p = personality?;
    let (want_res, max_dist) = match kind {
        BuildingKind::StoragePit => (
            [ResourceKind::Gold, ResourceKind::Stone, ResourceKind::Wood].as_slice(),
            i32::from(p.storage_pit_max_dist?.min(50)),
        ),
        BuildingKind::Granary => (
            [ResourceKind::Food].as_slice(),
            i32::from(p.granary_max_dist?.min(50)),
        ),
        _ => return None,
    };
    let anchor_res = world
        .resources
        .values()
        .filter(|r| {
            r.remaining > 0
                && want_res.contains(&r.kind)
                && (kind != BuildingKind::Granary
                    || r.sprite == crate::ids::SpriteId::ResourceBerryBush)
                && (r.tile.x - tc_tile.x)
                    .abs()
                    .max((r.tile.y - tc_tile.y).abs())
                    <= max_dist
        })
        .min_by_key(|r| {
            let dx = r.tile.x - tc_tile.x;
            let dy = r.tile.y - tc_tile.y;
            (dx * dx + dy * dy, r.id)
        })?;
    find_build_spot_in_radius(world, player_id, anchor_res.tile, footprint, 6)
}

fn find_explore_tile(
    world: &SimWorld,
    team: u8,
    anchor: TileCoord,
    naval: bool,
    seed: u64,
) -> Option<TileCoord> {
    let dirs = [
        (14, 0),
        (0, 14),
        (-14, 0),
        (0, -14),
        (12, 12),
        (-12, 12),
        (12, -12),
        (-12, -12),
        (24, 6),
        (-24, -6),
        (6, 24),
        (-6, -24),
    ];
    let start = (seed as usize) % dirs.len();
    for i in 0..dirs.len() {
        let (dx, dy) = dirs[(start + i) % dirs.len()];
        let cand = TileCoord::new(anchor.x + dx, anchor.y + dy);
        if !world.map.in_bounds(cand) {
            continue;
        }
        let passable = if naval {
            world.map.is_navigable(cand)
        } else {
            world.map.is_walkable(cand)
        };
        if passable && world.fog.visibility_at(team, cand) == crate::fog::FOG_UNEXPLORED {
            return Some(cand);
        }
    }
    None
}

fn find_build_spot(
    world: &SimWorld,
    player_id: PlayerId,
    anchor: TileCoord,
    footprint: u8,
) -> Option<TileCoord> {
    find_build_spot_in_radius(world, player_id, anchor, footprint, 20)
}

fn find_build_spot_in_radius(
    world: &SimWorld,
    player_id: PlayerId,
    anchor: TileCoord,
    footprint: u8,
    max_radius: i32,
) -> Option<TileCoord> {
    let offsets: [(i32, i32); 20] = [
        (2, 0),
        (-3, 0),
        (0, 2),
        (0, -3),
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
        if ox.abs().max(oy.abs()) > max_radius {
            continue;
        }
        let cand = TileCoord::new(anchor.x + ox, anchor.y + oy);
        if world.can_place_building_footprint(cand, footprint)
            && world.footprint_explored_by_player(player_id, cand, footprint)
            && !world.has_actor_in_footprint(cand, footprint)
        {
            return Some(cand);
        }
    }
    // On crowded or hilly maps the preferred sites can all be occupied.
    for r in 1_i32..=max_radius {
        for offset in -r..r {
            for (dx, dy) in [(offset, -r), (r, offset), (-offset, r), (-r, -offset)] {
                let tile = TileCoord::new(anchor.x + dx, anchor.y + dy);
                if world.can_place_building_footprint(tile, footprint)
                    && world.footprint_explored_by_player(player_id, tile, footprint)
                    && !world.has_actor_in_footprint(tile, footprint)
                {
                    return Some(tile);
                }
            }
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
