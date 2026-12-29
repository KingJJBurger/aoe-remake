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
mod naval;
mod placement;
use placement::{
    find_build_spot, find_build_spot_in_radius, find_dock_spot, find_dropoff_spot,
    find_explore_tile,
};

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
    economy::manage_economy(&decision, &mut cmds);
    military::retreat(&decision, &mut cmds);
    naval::deploy_fleet(&decision, &mut cmds);
    military::deploy_army(&decision, &mut cmds);
    cmds
}
