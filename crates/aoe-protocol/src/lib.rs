//! Shared network protocol types and deterministic wire serialization for the AoE 1 remake.

pub mod auth;
pub mod lobby;
pub mod messages;
pub mod sim_types;

use serde::{Serialize, de::DeserializeOwned};
use thiserror::Error;

/// Current network wire protocol version.
pub const PROTOCOL_VERSION: u32 = 4;

/// Wire encoding/decoding errors.
#[derive(Debug, Error)]
pub enum ProtocolError {
    #[error("binary serialization failed: {0}")]
    Binary(#[from] postcard::Error),
    #[error("json serialization failed: {0}")]
    Json(#[from] serde_json::Error),
}

/// Serializes any protocol message into compact binary format (`postcard`).
pub fn encode_binary<T: Serialize>(value: &T) -> Result<Vec<u8>, ProtocolError> {
    Ok(postcard::to_allocvec(value)?)
}

/// Deserializes a protocol message from compact binary format (`postcard`).
pub fn decode_binary<T: DeserializeOwned>(bytes: &[u8]) -> Result<T, ProtocolError> {
    Ok(postcard::from_bytes(bytes)?)
}

/// Serializes any protocol message into UTF-8 JSON (useful for debugging / tooling).
pub fn encode_json<T: Serialize>(value: &T) -> Result<String, ProtocolError> {
    Ok(serde_json::to_string(value)?)
}

/// Deserializes a protocol message from UTF-8 JSON.
pub fn decode_json<T: DeserializeOwned>(json: &str) -> Result<T, ProtocolError> {
    Ok(serde_json::from_str(json)?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lobby::{LobbyConfig, MapSize};
    use crate::messages::{ClientMessage, ServerMessage};
    use crate::sim_types::{PlayerCommand, TileCoord, TurnBundle, TurnCommand};

    #[test]
    fn roundtrip_binary_and_json_messages() {
        let msg = ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: "8P LAN Battle".to_string(),
                map_size: MapSize::XlArena,
                max_players: 8,
                pop_limit: 200,
                map_seed: Some(42),
                ..LobbyConfig::default()
            },
        };

        let bin = encode_binary(&msg).expect("binary encode");
        let decoded: ClientMessage = decode_binary(&bin).expect("binary decode");
        assert_eq!(msg, decoded);

        let json = encode_json(&msg).expect("json encode");
        let decoded_json: ClientMessage = decode_json(&json).expect("json decode");
        assert_eq!(msg, decoded_json);
    }

    #[test]
    fn roundtrip_turn_bundle() {
        let bundle = ServerMessage::Turn(TurnBundle {
            turn: 17,
            commands: vec![
                TurnCommand {
                    player_id: 2,
                    command: PlayerCommand::MoveUnits {
                        unit_ids: vec![10, 11, 12],
                        target: TileCoord::new(64, 92),
                    },
                },
                TurnCommand {
                    player_id: 1,
                    command: PlayerCommand::SacrificePriest {
                        priest_id: 13,
                        target_id: 11,
                    },
                },
            ],
            server_state_hash: [0xAB; 32],
        });

        let bin = encode_binary(&bundle).expect("encode");
        let back: ServerMessage = decode_binary(&bin).expect("decode");
        assert_eq!(bundle, back);
    }

    #[test]
    fn lobby_config_sanitization_bounds() {
        let cfg = LobbyConfig {
            name: "   ".to_string(),
            map_size: MapSize::XlArena,
            max_players: 99,
            pop_limit: 500,
            map_seed: None,
            ..LobbyConfig::default()
        }
        .sanitized();

        assert_eq!(cfg.max_players, 8);
        assert_eq!(cfg.pop_limit, 200);
        assert_eq!(cfg.name, "AoE 1 Match");
        assert_eq!(MapSize::XlArena.dimensions(), (256, 256));
    }

    #[test]
    fn ror_civilizations_are_classified_and_clamped_correctly() {
        use crate::lobby::CivilizationId;

        assert_eq!(CivilizationId::CLASSIC_1997.len(), 12);
        for &c in &CivilizationId::CLASSIC_1997 {
            assert!(!c.is_ror(), "{c:?} must not be classified as RoR");
            assert_eq!(c.clamp_for_rules(false), c);
            assert_eq!(c.clamp_for_rules(true), c);
        }
        for c in [
            CivilizationId::Roman,
            CivilizationId::Carthaginian,
            CivilizationId::Palmyran,
            CivilizationId::Macedonian,
        ] {
            assert!(c.is_ror(), "{c:?} must be classified as RoR");
            assert_eq!(c.clamp_for_rules(false), CivilizationId::Greek);
            assert_eq!(c.clamp_for_rules(true), c);
        }
    }
}
