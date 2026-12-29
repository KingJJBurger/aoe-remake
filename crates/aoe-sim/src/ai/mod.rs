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
mod military;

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
    military::retreat(&decision, &mut cmds);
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

    military::deploy_army(&decision, &mut cmds);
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
