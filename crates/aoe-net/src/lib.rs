//! Reusable client-side networking stack for the AoE 1 remake.
//!
//! Decoupled from Godot so any frontend (`aoe-godot`, CLI bots, future SDL3/macroquad client)
//! shares the exact same WebSocket transport and Lockstep turn buffer.

pub mod client;
pub mod lockstep;

pub use client::{AsyncNetClient, NetError, NetEvent, ThreadedNetClient};
pub use lockstep::{DesyncDetected, LockstepBuffer};

#[cfg(test)]
mod tests {
    use aoe_protocol::lobby::{
        AiDifficulty, CivilizationId, GameSpeed, MapGeneratorStyle, MapSize, MapType, PlayerColor,
        RevealMap, StartingAge, StartingResources, VictoryCondition,
    };
    use aoe_protocol::sim_types::{MatchInit, MatchPlayerConfig, TurnBundle};
    use aoe_sim::SimWorld;

    use super::LockstepBuffer;

    #[test]
    fn lockstep_buffer_orders_out_of_order_turns_and_detects_desync() {
        let init = MatchInit {
            match_id: "net-test".to_string(),
            seed: 99,
            map_size: MapSize::Tiny,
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
            players: vec![MatchPlayerConfig {
                player_id: 0,
                user_id: 1,
                username: "Tester".to_string(),
                color: PlayerColor::Blue,
                team: 1,
                civ: CivilizationId::Greek,
                is_ai: false,
                ai_difficulty: AiDifficulty::Moderate,
            }],
        };

        let mut server_sim = SimWorld::new(&init);
        let mut client_sim = SimWorld::new(&init);
        let mut buffer = LockstepBuffer::new();

        // Generate 3 server turns
        let mut bundles = Vec::new();
        for turn in 0..3 {
            server_sim.apply_turn(&[]);
            bundles.push(TurnBundle {
                turn,
                commands: vec![],
                server_state_hash: server_sim.state_hash(),
            });
        }

        // Push turn 1 before turn 0 -> must wait for turn 0
        buffer.push_bundle(bundles[1].clone());
        assert_eq!(buffer.drain_into(&mut client_sim), (0, None));

        // Push turn 0 -> drains both turn 0 and turn 1 cleanly
        buffer.push_bundle(bundles[0].clone());
        assert_eq!(buffer.drain_into(&mut client_sim), (2, None));
        assert_eq!(buffer.next_expected_turn(), 2);

        // Push corrupted turn 2 -> desync immediately flagged
        let mut bad = bundles[2].clone();
        bad.server_state_hash[0] ^= 0xFF;
        buffer.push_bundle(bad);
        let (applied, desync) = buffer.drain_into(&mut client_sim);
        assert_eq!(applied, 1);
        assert!(desync.is_some());
    }
}
