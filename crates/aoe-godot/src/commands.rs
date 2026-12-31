use super::*;

impl AoeGameBridge {
    pub(super) fn dispatch_command(&mut self, command: PlayerCommand) {
        if self.replay_mode {
            return;
        }
        if self.is_multiplayer {
            let current_turn = self.world.as_ref().map_or(0, |w| w.turn);
            let _ = self.send_net(ClientMessage::SubmitCommand {
                target_turn: current_turn + self.turn_delay,
                command,
            });
        } else if let Some(world) = &mut self.world {
            let turn = world.turn;
            let tc = TurnCommand {
                player_id: self.local_player_id,
                command,
            };
            world.apply_turn(std::slice::from_ref(&tc));
            if self.replay_init.is_some() && self.replay_recorded.len() < 40_000 {
                self.replay_recorded.push(TurnBundle {
                    turn,
                    commands: vec![tc],
                    server_state_hash: [0u8; 32],
                });
            }
        }
    }
    pub(super) fn issue_move_units_impl(
        &mut self,
        unit_ids: PackedInt32Array,
        tile_x: i32,
        tile_y: i32,
    ) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::MoveUnits {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    pub(super) fn issue_attack_move_impl(
        &mut self,
        unit_ids: PackedInt32Array,
        tile_x: i32,
        tile_y: i32,
    ) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::AttackMove {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    pub(super) fn issue_patrol_impl(
        &mut self,
        unit_ids: PackedInt32Array,
        tile_x: i32,
        tile_y: i32,
    ) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::Patrol {
            unit_ids: ids,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    pub(super) fn issue_set_stance_impl(&mut self, unit_ids: PackedInt32Array, stance_idx: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        let stance = match stance_idx {
            1 => UnitStance::Defensive,
            2 => UnitStance::StandGround,
            3 => UnitStance::NoAttack,
            _ => UnitStance::Aggressive,
        };
        self.dispatch_command(PlayerCommand::SetUnitStance {
            unit_ids: ids,
            stance,
        });
    }

    pub(super) fn issue_gather_resource_impl(
        &mut self,
        unit_ids: PackedInt32Array,
        resource_id: i32,
    ) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::GatherResource {
            unit_ids: ids,
            resource_id: resource_id as u32,
        });
    }

    pub(super) fn issue_trade_dock_impl(&mut self, boat_ids: PackedInt32Array, dock_id: i32) {
        let ids: Vec<u32> = boat_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::TradeWithDock {
            boat_ids: ids,
            dock_id: dock_id as u32,
        });
    }

    pub(super) fn issue_set_trade_resource_impl(
        &mut self,
        boat_ids: PackedInt32Array,
        resource_idx: i32,
    ) {
        let ids: Vec<u32> = boat_ids.as_slice().iter().map(|&v| v as u32).collect();
        let resource = match resource_idx {
            0 => ResourceKind::Food,
            2 => ResourceKind::Stone,
            _ => ResourceKind::Wood,
        };
        self.dispatch_command(PlayerCommand::SetTradeResource {
            boat_ids: ids,
            resource,
        });
    }

    pub(super) fn issue_load_transport_impl(
        &mut self,
        unit_ids: PackedInt32Array,
        transport_id: i32,
    ) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::LoadTransport {
            unit_ids: ids,
            transport_id: transport_id as u32,
        });
    }

    pub(super) fn issue_unload_transport_impl(
        &mut self,
        transport_id: i32,
        tile_x: i32,
        tile_y: i32,
    ) {
        self.dispatch_command(PlayerCommand::UnloadTransport {
            transport_id: transport_id as u32,
            target: TileCoord::new(tile_x, tile_y),
        });
    }

    pub(super) fn issue_attack_target_impl(&mut self, unit_ids: PackedInt32Array, target_id: i32) {
        let ids: Vec<u32> = unit_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::AttackTarget {
            unit_ids: ids,
            target_id: target_id as u32,
        });
    }

    pub(super) fn issue_sacrifice_priest_impl(
        &mut self,
        priest_ids: PackedInt32Array,
        target_id: i32,
    ) -> i32 {
        let (Some(world), Ok(target_id)) = (&self.world, u32::try_from(target_id)) else {
            return -1;
        };
        if self.replay_mode {
            return -1;
        }
        let Some(priest_id) = priest_ids
            .as_slice()
            .iter()
            .filter_map(|&id| u32::try_from(id).ok())
            .find(|&id| world.can_sacrifice(self.local_player_id, id, target_id))
        else {
            return -1;
        };
        self.dispatch_command(PlayerCommand::SacrificePriest {
            priest_id,
            target_id,
        });
        priest_id as i32
    }

    pub(super) fn issue_heal_or_convert_impl(
        &mut self,
        priest_ids: PackedInt32Array,
        target_id: i32,
    ) {
        let ids: Vec<u32> = priest_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::HealOrConvert {
            priest_ids: ids,
            target_id: target_id as u32,
        });
    }

    pub(super) fn issue_construct_building_impl(
        &mut self,
        builder_ids: PackedInt32Array,
        building_kind_idx: i32,
        tile_x: i32,
        tile_y: i32,
    ) {
        self.issue_construct_building_queued(builder_ids, building_kind_idx, tile_x, tile_y, false);
    }

    pub(super) fn issue_construct_building_queued_impl(
        &mut self,
        builder_ids: PackedInt32Array,
        building_kind_idx: i32,
        tile_x: i32,
        tile_y: i32,
        append: bool,
    ) {
        let ids: Vec<u32> = builder_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::ConstructBuilding {
            builder_ids: ids,
            kind: building_kind_from_index(building_kind_idx),
            tile: TileCoord::new(tile_x, tile_y),
            append,
        });
    }

    pub(super) fn issue_repair_building_queued_impl(
        &mut self,
        builder_ids: PackedInt32Array,
        building_id: i32,
        append: bool,
    ) {
        let ids: Vec<u32> = builder_ids.as_slice().iter().map(|&v| v as u32).collect();
        self.dispatch_command(PlayerCommand::RepairBuilding {
            builder_ids: ids,
            building_id: building_id as u32,
            append,
        });
    }

    pub(super) fn issue_train_unit_impl(&mut self, building_id: i32, unit_kind_idx: i32) {
        self.dispatch_command(PlayerCommand::TrainUnit {
            building_id: building_id as u32,
            unit_kind: unit_kind_from_index(unit_kind_idx),
        });
    }

    pub(super) fn issue_cancel_train_impl(&mut self, building_id: i32, queue_index: i32) {
        self.dispatch_command(PlayerCommand::CancelTrain {
            building_id: building_id as u32,
            queue_index: queue_index.clamp(0, 255) as u8,
        });
    }

    pub(super) fn issue_research_tech_impl(&mut self, building_id: i32, tech_idx: i32) {
        if let Some(&tech) = TechId::ALL.get(tech_idx as usize) {
            self.dispatch_command(PlayerCommand::ResearchTech {
                building_id: building_id as u32,
                tech,
            });
        }
    }

    pub(super) fn issue_market_trade_impl(&mut self, sell_idx: i32, buy_idx: i32, amount: i32) {
        self.dispatch_command(PlayerCommand::MarketTrade {
            sell: resource_from_index(sell_idx),
            buy: resource_from_index(buy_idx),
            amount: amount.max(0) as u32,
        });
    }

    pub(super) fn issue_send_tribute_impl(
        &mut self,
        target_player: i32,
        resource_idx: i32,
        amount: i32,
    ) {
        self.dispatch_command(PlayerCommand::SendTribute {
            target_player: target_player.clamp(0, 7) as u8,
            resource: resource_from_index(resource_idx),
            amount: amount.max(0) as u32,
        });
    }

    pub(super) fn issue_set_diplomacy_impl(&mut self, target_player: i32, stance_idx: i32) {
        let stance = match stance_idx {
            0 => DiplomaticStance::Ally,
            1 => DiplomaticStance::Neutral,
            _ => DiplomaticStance::Enemy,
        };
        self.dispatch_command(PlayerCommand::SetDiplomacy {
            target_player: target_player.clamp(0, 7) as u8,
            stance,
        });
    }

    pub(super) fn issue_set_rally_point_impl(
        &mut self,
        building_id: i32,
        tile_x: i32,
        tile_y: i32,
    ) {
        self.dispatch_command(PlayerCommand::SetRallyPoint {
            building_id: building_id as u32,
            tile: TileCoord::new(tile_x, tile_y),
        });
    }

    pub(super) fn issue_send_taunt_impl(&mut self, taunt_id: i32) {
        if (1..=25).contains(&taunt_id) {
            self.dispatch_command(PlayerCommand::SendTaunt {
                taunt_id: taunt_id as u8,
            });
        }
    }
}
