mod ai_classic;
mod cheats_victory;
mod combat;
mod economy;
mod fog_placement;
mod research;
mod ror;
mod scenarios;
use aoe_protocol::lobby::{
    AiDifficulty, CivilizationId, GameSpeed, MapGeneratorStyle, MapSize, MapType, PlayerColor,
    RevealMap, StartingAge, StartingResources, VictoryCondition,
};
use aoe_protocol::sim_types::{
    Age, BuildingKind, DiplomaticStance, MatchInit, MatchPlayerConfig, PlayerCommand, ResourceKind,
    TechId, TileCoord, TurnCommand, UnitKind, UnitStance,
};

use crate::fixed::{Fixed, FixedVec2, isqrt_u128};
use crate::fog::{FOG_EXPLORED, FOG_UNEXPLORED, FOG_VISIBLE};
use crate::world::SimWorld;

fn sample_8_player_init(seed: u64, map_size: MapSize) -> MatchInit {
    let players = (0u8..8)
        .map(|i| MatchPlayerConfig {
            player_id: i,
            user_id: i64::from(i) + 1,
            username: format!("Player{}", i + 1),
            color: PlayerColor::ALL[usize::from(i)],
            team: i + 1,
            civ: CivilizationId::Greek,
            is_ai: false,
            ai_difficulty: AiDifficulty::Moderate,
        })
        .collect();

    MatchInit {
        match_id: "test-match-8p".to_string(),
        seed,
        map_size,
        map_type: MapType::Highland,
        pop_limit: 50,
        starting_age: StartingAge::Stone,
        starting_resources: StartingResources::Default,
        victory: VictoryCondition::Standard,
        reveal_map: RevealMap::Normal,
        game_speed: GameSpeed::Normal,
        full_tech_tree: false,
        cheats_enabled: true,
        auto_reseed_allowed: true,
        map_generator: MapGeneratorStyle::ModernNoise,
        fixed_positions: false,
        extended_techs: true,
        ror_techs: true,
        custom_techs: true,
        ticks_per_turn: 2,
        turn_delay: 2,
        players,
    }
}

fn research_world() -> SimWorld {
    let mut init = sample_8_player_init(1997, MapSize::Tiny);
    init.players.truncate(2);
    init.ticks_per_turn = 1;
    init.full_tech_tree = true;
    let mut world = SimWorld::new(&init);
    let player = world.players.get_mut(&0).unwrap();
    player.food = 5000;
    player.gold = 5000;
    player.wood = 5000;
    player.stone = 5000;
    world
}

fn add_host(w: &mut SimWorld, kind: BuildingKind, id: u32) {
    let mut host = w.buildings.values().find(|b| b.owner == 0).unwrap().clone();
    host.id = id;
    host.kind = kind;
    host.research = None;
    host.tile = TileCoord::new(8, 8);
    w.buildings.insert(id, host);
}
