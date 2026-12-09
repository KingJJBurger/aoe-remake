//! Thin `godot-rust` (`gdext`) GDExtension bridge connecting Godot 4.4 to `aoe-sim`, `aoe-net`, and `aoe-assets`.

use aoe_assets::{AssetProvider, DummyPixelProvider, SpriteSurface};
use aoe_net::{LockstepBuffer, NetEvent, ThreadedNetClient};
use aoe_protocol::auth::{LoginRequest, RegisterRequest};
use aoe_protocol::lobby::{CivilizationId, LobbyConfig, MapSize, PlayerColor};
use aoe_protocol::messages::{ClientMessage, ServerMessage};
use aoe_protocol::sim_types::{
    BuildingKind, MatchInit, MatchPlayerConfig, PlayerCommand, PlayerId, ResourceKind, TechId,
    TileCoord, TurnCommand, UnitKind,
};
use aoe_sim::SimWorld;
use aoe_sim::ids::{SpriteId, TileTypeId};
use godot::prelude::*;

struct AoeExtension;

#[gdextension]
unsafe impl ExtensionLibrary for AoeExtension {}

#[derive(GodotClass)]
#[class(base=Node)]
pub struct AoeGameBridge {
    base: Base<Node>,
    world: Option<SimWorld>,
    local_player_id: PlayerId,
    local_user_id: Option<i64>,
    is_multiplayer: bool,
    turn_delay: u64,
    net: Option<ThreadedNetClient>,
    lockstep: LockstepBuffer,
    assets: DummyPixelProvider,
}

#[godot_api]
impl INode for AoeGameBridge {
    fn init(base: Base<Node>) -> Self {
        Self {
            base,
            world: None,
            local_player_id: 0,
            local_user_id: None,
            is_multiplayer: false,
            turn_delay: 2,
            net: None,
            lockstep: LockstepBuffer::new(),
            assets: DummyPixelProvider::new(),
        }
    }
}

#[godot_api]
impl AoeGameBridge {
    #[func]
    fn start_local_sandbox(&mut self, map_size_idx: i32, player_count: i32, seed: i64) {
        let map_size = map_size_from_index(map_size_idx);
        let count = player_count.clamp(1, 8) as u8;
        let players = (0..count)
            .map(|i| MatchPlayerConfig {
                player_id: i,
                user_id: i64::from(i) + 1,
                username: if i == 0 {
                    "Commander".to_string()
                } else {
                    format!("AI Empire {i}")
                },
                color: PlayerColor::ALL[usize::from(i)],
                team: i + 1,
                civ: CivilizationId::Greek,
            })
            .collect();

        let init = MatchInit {
            match_id: "local-skirmish".to_string(),
            seed: seed as u64,
            map_size,
            pop_limit: 50,
            ticks_per_turn: 2,
            turn_delay: 0,
            players,
        };

        let mut world = SimWorld::new(&init);
        for ai_pid in 1..count {
            world.set_player_ai(ai_pid, true);
        }

        self.world = Some(world);
        self.local_player_id = 0;
        self.is_multiplayer = false;
        self.lockstep = LockstepBuffer::new();
    }

    #[func]
    fn step_local_sandbox(&mut self) {
        if !self.is_multiplayer
            && let Some(world) = &mut self.world
        {
            world.apply_turn(&[]);
        }
    }

    #[func]
    fn connect_server(&mut self, ws_url: GString) -> bool {
        match ThreadedNetClient::connect_nonblocking(ws_url.to_string()) {
            Ok(client) => {
                self.net = Some(client);
                true
            }
            Err(_) => false,
        }
    }

    #[func]
    fn register_user(&self, username: GString, password: GString) -> bool {
        self.send_net(ClientMessage::Register(RegisterRequest {
            username: username.to_string(),
            password: password.to_string(),
        }))
    }

    #[func]
    fn login_user(&self, username: GString, password: GString) -> bool {
        self.send_net(ClientMessage::Login(LoginRequest {
            username: username.to_string(),
            password: password.to_string(),
        }))
    }

    #[func]
    fn request_lobbies(&self) -> bool {
        self.send_net(ClientMessage::ListLobbies)
    }

    #[func]
    fn request_leaderboard(&self, limit: i32) -> bool {
        self.send_net(ClientMessage::GetLeaderboard {
            limit: limit.clamp(1, 100) as u32,
        })
    }

    #[func]
    fn create_lobby(
        &self,
        name: GString,
        map_size_idx: i32,
        max_players: i32,
        pop_limit: i32,
    ) -> bool {
        self.send_net(ClientMessage::CreateLobby {
            config: LobbyConfig {
                name: name.to_string(),
                map_size: map_size_from_index(map_size_idx),
                max_players: max_players.clamp(2, 8) as u8,
                pop_limit: pop_limit.clamp(25, 200) as u16,
                map_seed: None,
            },
        })
    }

    #[func]
    fn join_lobby(&self, lobby_id: GString) -> bool {
        self.send_net(ClientMessage::JoinLobby {
            lobby_id: lobby_id.to_string(),
        })
    }

    #[func]
    fn set_ready(&self, ready: bool) -> bool {
        self.send_net(ClientMessage::UpdateLobbySlot {
            color: None,
            team: None,
            civ: None,
            ready: Some(ready),
        })
    }

    #[func]
    fn start_match(&self) -> bool {
        self.send_net(ClientMessage::StartMatch)
    }

    #[func]
    fn poll_network(&mut self) -> PackedStringArray {
        let mut out = PackedStringArray::new();
        let events = match &mut self.net {
            Some(client) => client.poll(),
            None => return out,
        };

        for ev in events {
            match ev {
                NetEvent::Connected => {
                    out.push(r#"{"event":"connected"}"#);
                }
                NetEvent::Disconnected(reason) => {
                    let json = serde_json::json!({ "event": "disconnected", "reason": reason });
                    out.push(&json.to_string());
                }
                NetEvent::Message(msg) => {
                    match &msg {
                        ServerMessage::AuthOk(auth) => {
                            self.local_user_id = Some(auth.profile.user_id);
                        }
                        ServerMessage::MatchStarted(init) => {
                            self.world = Some(SimWorld::new(init));
                            self.lockstep = LockstepBuffer::new();
                            self.is_multiplayer = true;
                            self.turn_delay = u64::from(init.turn_delay);
                            if let Some(uid) = self.local_user_id
                                && let Some(p) = init.players.iter().find(|p| p.user_id == uid)
                            {
                                self.local_player_id = p.player_id;
                            }
                        }
                        ServerMessage::Turn(bundle) => {
                            self.lockstep.push_bundle(bundle.clone());
                            if let Some(world) = &mut self.world {
                                let (_, desync) = self.lockstep.drain_into(world);
                                if let Some(d) = desync {
                                    let _ = self.send_net(ClientMessage::ReportDesync {
                                        turn: d.turn,
                                        client_state_hash: d.local_hash,
                                    });
                                    out.push(r#"{"event":"desync_detected"}"#);
                                }
                            }
                            continue;
                        }
                        _ => {}
                    }
                    if let Ok(json) = aoe_protocol::encode_json(&msg) {
                        out.push(&json);
                    }
                }
            }
        }

        out
    }

    #[func]
    fn issue_move_units(&mut self, unit_ids: PackedInt32Array, tile_x: i32, tile_y: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::MoveUnits {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_gather_resource(&mut self, unit_ids: PackedInt32Array, resource_id: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::GatherResource {
            unit_ids: ids,
            resource_id: resource_id as u32,
        });
    }

    #[func]
    fn issue_attack_target(&mut self, unit_ids: PackedInt32Array, target_id: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::AttackTarget {
            unit_ids: ids,
            target_id: target_id as u32,
        });
    }

    #[func]
    fn issue_heal_or_convert(&mut self, priest_ids: PackedInt32Array, target_id: i32) {
        let ids: Vec<u32> = priest_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::HealOrConvert {
            priest_ids: ids,
            target_id: target_id as u32,
        });
    }

    #[func]
    fn issue_construct_building(
        &mut self,
        builder_ids: PackedInt32Array,
        building_kind_idx: i32,
        tile_x: i32,
        tile_y: i32,
    ) {
        let ids: Vec<u32> = builder_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::ConstructBuilding {
            builder_ids: ids,
            kind: building_kind_from_index(building_kind_idx),
            tile: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_repair_building(&mut self, builder_ids: PackedInt32Array, building_id: i32) {
        let ids: Vec<u32> = builder_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::RepairBuilding {
            builder_ids: ids,
            building_id: building_id as u32,
        });
    }

    #[func]
    fn issue_train_unit(&mut self, building_id: i32, unit_kind_idx: i32) {
        self.dispatch_command(PlayerCommand::TrainUnit {
            building_id: building_id as u32,
            unit_kind: unit_kind_from_index(unit_kind_idx),
        });
    }

    #[func]
    fn issue_research_tech(&mut self, building_id: i32, tech_idx: i32) {
        self.dispatch_command(PlayerCommand::ResearchTech {
            building_id: building_id as u32,
            tech: tech_from_index(tech_idx),
        });
    }

    #[func]
    fn issue_market_trade(&mut self, sell_idx: i32, buy_idx: i32, amount: i32) {
        self.dispatch_command(PlayerCommand::MarketTrade {
            sell: resource_from_index(sell_idx),
            buy: resource_from_index(buy_idx),
            amount: amount.max(0) as u32,
        });
    }

    #[func]
    fn issue_set_rally_point(&mut self, building_id: i32, tile_x: i32, tile_y: i32) {
        self.dispatch_command(PlayerCommand::SetRallyPoint {
            building_id: building_id as u32,
            tile: TileCoord::new(tile_x, tile_y),
        });
    }

    #[func]
    fn issue_advance_age(&mut self, building_id: i32) {
        self.dispatch_command(PlayerCommand::AdvanceAge {
            building_id: building_id as u32,
        });
    }

    #[func]
    fn issue_stop_units(&mut self, unit_ids: PackedInt32Array) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::StopUnits { unit_ids: ids });
    }

    #[func]
    fn issue_resign(&mut self) {
        self.dispatch_command(PlayerCommand::Resign);
    }

    #[func]
    fn can_place_building(&self, building_kind_idx: i32, tile_x: i32, tile_y: i32) -> bool {
        self.world.as_ref().is_some_and(|w| {
            w.can_place_building(
                self.local_player_id,
                building_kind_from_index(building_kind_idx),
                TileCoord::new(tile_x, tile_y),
            )
        })
    }

    #[func]
    fn has_active_world(&self) -> bool {
        self.world.is_some()
    }

    #[func]
    fn get_local_player_id(&self) -> i32 {
        i32::from(self.local_player_id)
    }

    #[func]
    fn get_map_width(&self) -> i32 {
        self.world.as_ref().map_or(0, |w| i32::from(w.map.width))
    }

    #[func]
    fn get_map_height(&self) -> i32 {
        self.world.as_ref().map_or(0, |w| i32::from(w.map.height))
    }

    #[func]
    fn get_map_tiles(&self) -> PackedByteArray {
        match &self.world {
            Some(w) => {
                let bytes: Vec<u8> = w.map.tiles.iter().map(|t| *t as u8).collect();
                PackedByteArray::from(bytes.as_slice())
            }
            None => PackedByteArray::new(),
        }
    }

    #[func]
    fn get_fog_of_war(&self) -> PackedByteArray {
        match &self.world {
            Some(w) => PackedByteArray::from(w.fog_for_player(self.local_player_id)),
            None => PackedByteArray::new(),
        }
    }

    #[func]
    fn get_render_snapshot_json(&self) -> GString {
        match &self.world {
            Some(w) => {
                let snap = w.render_snapshot_for(Some(self.local_player_id));
                let json = serde_json::to_string(&snap).unwrap_or_default();
                GString::from(&json)
            }
            None => GString::new(),
        }
    }

    #[func]
    fn get_active_theme_name(&self) -> GString {
        self.assets.provider_name().into()
    }

    #[func]
    fn get_tile_surface(&self, tile_type_id: i32) -> VarDictionary {
        let tile = match tile_type_id {
            1 => TileTypeId::Dirt,
            2 => TileTypeId::Sand,
            3 => TileTypeId::Water,
            4 => TileTypeId::ForestFloor,
            _ => TileTypeId::Grass,
        };
        match self.assets.load_tile(tile) {
            Ok(surface) => surface_to_dict(&surface),
            Err(_) => VarDictionary::new(),
        }
    }

    #[func]
    fn get_sprite_surface(&self, sprite_id: i32, r: i32, g: i32, b: i32) -> VarDictionary {
        let sprite = match sprite_id {
            100 => SpriteId::UnitVillager,
            101 => SpriteId::UnitClubman,
            102 => SpriteId::UnitAxeman,
            103 => SpriteId::UnitBowman,
            104 => SpriteId::UnitScout,
            105 => SpriteId::UnitSwordsman,
            106 => SpriteId::UnitCavalry,
            107 => SpriteId::UnitSlinger,
            108 => SpriteId::UnitHoplite,
            109 => SpriteId::UnitPriest,
            110 => SpriteId::UnitCatapult,
            111 => SpriteId::UnitBallista,
            200 => SpriteId::BuildingTownCenter,
            201 => SpriteId::BuildingHouse,
            202 => SpriteId::BuildingGranary,
            203 => SpriteId::BuildingStoragePit,
            204 => SpriteId::BuildingBarracks,
            205 => SpriteId::BuildingArcheryRange,
            206 => SpriteId::BuildingStable,
            207 => SpriteId::BuildingWatchTower,
            208 => SpriteId::BuildingMarket,
            209 => SpriteId::BuildingFarm,
            210 => SpriteId::BuildingStoneWall,
            211 => SpriteId::BuildingTemple,
            212 => SpriteId::BuildingAcademy,
            213 => SpriteId::BuildingSiegeWorkshop,
            214 => SpriteId::BuildingGovernmentCenter,
            215 => SpriteId::BuildingWonder,
            300 => SpriteId::ResourceBerryBush,
            301 => SpriteId::ResourceTree,
            302 => SpriteId::ResourceGoldMine,
            303 => SpriteId::ResourceStoneMine,
            304 => SpriteId::ResourceGazelle,
            305 => SpriteId::ResourceElephant,
            306 => SpriteId::ResourceFish,
            307 => SpriteId::ResourceFarmPlot,
            308 => SpriteId::MapArtifact,
            _ => SpriteId::UnitVillager,
        };
        let team = Some([r as u8, g as u8, b as u8]);
        match self.assets.load_sprite(sprite, team) {
            Ok(surface) => surface_to_dict(&surface),
            Err(_) => VarDictionary::new(),
        }
    }
}

impl AoeGameBridge {
    fn send_net(&self, msg: ClientMessage) -> bool {
        self.net.as_ref().is_some_and(|c| c.send(msg).is_ok())
    }

    fn dispatch_command(&mut self, command: PlayerCommand) {
        if self.is_multiplayer {
            let current_turn = self.world.as_ref().map_or(0, |w| w.turn);
            let _ = self.send_net(ClientMessage::SubmitCommand {
                target_turn: current_turn + self.turn_delay,
                command,
            });
        } else if let Some(world) = &mut self.world {
            world.apply_turn(&[TurnCommand {
                player_id: self.local_player_id,
                command,
            }]);
        }
    }
}

fn map_size_from_index(idx: i32) -> MapSize {
    match idx {
        0 => MapSize::Tiny,
        1 => MapSize::Small,
        2 => MapSize::Medium,
        3 => MapSize::Large,
        4 => MapSize::Huge,
        5 => MapSize::Gigantic,
        _ => MapSize::XlArena,
    }
}

fn unit_kind_from_index(idx: i32) -> UnitKind {
    match idx {
        1 => UnitKind::Clubman,
        2 => UnitKind::Axeman,
        3 => UnitKind::Bowman,
        4 => UnitKind::Scout,
        5 => UnitKind::Swordsman,
        6 => UnitKind::Cavalry,
        7 => UnitKind::Slinger,
        8 => UnitKind::Hoplite,
        9 => UnitKind::Priest,
        10 => UnitKind::Catapult,
        11 => UnitKind::Ballista,
        _ => UnitKind::Villager,
    }
}

fn building_kind_from_index(idx: i32) -> BuildingKind {
    match idx {
        0 => BuildingKind::TownCenter,
        1 => BuildingKind::House,
        2 => BuildingKind::Granary,
        3 => BuildingKind::StoragePit,
        4 => BuildingKind::Barracks,
        5 => BuildingKind::ArcheryRange,
        6 => BuildingKind::Stable,
        7 => BuildingKind::WatchTower,
        8 => BuildingKind::Market,
        9 => BuildingKind::Farm,
        10 => BuildingKind::StoneWall,
        11 => BuildingKind::Temple,
        12 => BuildingKind::Academy,
        13 => BuildingKind::SiegeWorkshop,
        14 => BuildingKind::GovernmentCenter,
        15 => BuildingKind::Wonder,
        _ => BuildingKind::House,
    }
}

fn tech_from_index(idx: i32) -> TechId {
    match idx {
        0 => TechId::Toolworking,
        1 => TechId::LeatherArmor,
        2 => TechId::BronzeShield,
        3 => TechId::HuntingDogs,
        4 => TechId::Woodworking,
        5 => TechId::Domestication,
        6 => TechId::GoldMining,
        7 => TechId::StoneMining,
        8 => TechId::GuardTower,
        9 => TechId::MediumWall,
        10 => TechId::Architecture,
        _ => TechId::Medicine,
    }
}

fn resource_from_index(idx: i32) -> ResourceKind {
    match idx {
        1 => ResourceKind::Wood,
        2 => ResourceKind::Gold,
        3 => ResourceKind::Stone,
        _ => ResourceKind::Food,
    }
}

fn surface_to_dict(s: &SpriteSurface) -> VarDictionary {
    let mut dict = VarDictionary::new();
    dict.set("width", s.width as i32);
    dict.set("height", s.height as i32);
    dict.set("pivot_x", s.pivot_x);
    dict.set("pivot_y", s.pivot_y);
    dict.set("rgba", PackedByteArray::from(s.rgba.as_slice()));
    dict
}
