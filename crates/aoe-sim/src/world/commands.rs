use super::{
    Building, BuildingKind, FOG_EXPLORED, FOG_VISIBLE, Fixed, FixedVec2, PlayerCommand, PlayerId,
    RenderFlare, Research, ResourceKind, RubbleMarker, SimWorld, SoundId, SpriteId, TAUNT_TEXTS,
    TechId, TileCoord, TrainQueueItem, TrainingStatus, UnitAnimState, UnitKind, UnitOrder,
    VillagerRole, civ_building_cost, civ_unit_cost, next_age, unit_stats,
};

impl SimWorld {
    #[allow(clippy::too_many_lines)]
    pub(super) fn execute_command(&mut self, player_id: PlayerId, cmd: &PlayerCommand) {
        if self.players.get(&player_id).is_none_or(|p| p.defeated) {
            return;
        }

        match cmd {
            PlayerCommand::MoveUnits { unit_ids, target } => {
                let clamped = self.map.clamp_tile(*target);
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        let naval = u.kind.is_naval();
                        let dest = if self.map.is_traversable(clamped, naval) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, naval)
                                .unwrap_or(clamped)
                        };
                        let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::MoveTo { target: dest };
                            u_mut.guard_pos = FixedVec2::tile_center(dest);
                            u_mut.path = path;
                            if u_mut.kind == UnitKind::Villager && u_mut.carry_amount == 0 {
                                u_mut.villager_role = VillagerRole::Default;
                            }
                            moved = true;
                        }
                    } else if let Some(art) = self.artifacts.get(&uid)
                        && art.owner == Some(player_id)
                        && art.aboard_transport_id.is_none()
                    {
                        let dest = if self.map.is_traversable(clamped, false) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, false)
                                .unwrap_or(clamped)
                        };
                        let path = self.map.find_path_mode(art.pos.to_tile(), dest, false);
                        if let Some(art_mut) = self.artifacts.get_mut(&uid) {
                            art_mut.target_tile = Some(dest);
                            art_mut.path = path;
                            art_mut.board_transport_id = None;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, clamped, Some(player_id));
                }
            }
            PlayerCommand::AttackMove { unit_ids, target } => {
                let clamped = self.map.clamp_tile(*target);
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                    {
                        let naval = u.kind.is_naval();
                        let dest = if self.map.is_traversable(clamped, naval) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, naval)
                                .unwrap_or(clamped)
                        };
                        let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::AttackMove { target: dest };
                            u_mut.guard_pos = FixedVec2::tile_center(dest);
                            u_mut.path = path;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, clamped, Some(player_id));
                }
            }
            PlayerCommand::Patrol { unit_ids, target } => {
                let clamped = self.map.clamp_tile(*target);
                let mut moved = false;
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                    {
                        let naval = u.kind.is_naval();
                        let dest = if self.map.is_traversable(clamped, naval) {
                            clamped
                        } else {
                            self.map
                                .nearest_traversable(clamped, 12, naval)
                                .unwrap_or(clamped)
                        };
                        let origin = u.pos.to_tile();
                        let path = self.map.find_path_mode(origin, dest, naval);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Patrol {
                                origin,
                                target: dest,
                                going_to_target: true,
                            };
                            u_mut.path = path;
                            moved = true;
                        }
                    }
                }
                if moved {
                    self.emit_event(SoundId::UnitMove, clamped, Some(player_id));
                }
            }
            PlayerCommand::SetUnitStance { unit_ids, stance } => {
                for &uid in unit_ids {
                    if let Some(u) = self.units.get_mut(&uid)
                        && u.owner == player_id
                    {
                        u.stance = *stance;
                        u.guard_pos = u.pos;
                    }
                }
            }
            PlayerCommand::GatherResource {
                unit_ids,
                resource_id,
            } => {
                let Some((res_tile, res_sprite, res_remaining, res_alive, res_huntable)) = self
                    .resources
                    .get(resource_id)
                    .map(|r| (r.tile, r.sprite, r.remaining, r.alive, r.is_huntable))
                else {
                    return;
                };
                // Dead carcasses with 0 remaining meat cannot be harvested.
                if !res_alive && res_remaining == 0 {
                    return;
                }
                // Fog-of-war anti-leak: never allow auto-gathering a hidden resource in unexplored
                // black shroud (or an invisible wild animal in fog) — simply walk to the nearest
                // reachable tile instead!
                let is_ai = self.players.get(&player_id).is_some_and(|p| p.is_ai);
                let revealed = is_ai
                    || self.players.get(&player_id).is_some_and(|p| {
                        let vis = self.fog.visibility_at(p.team, res_tile);
                        if res_huntable && res_alive {
                            vis == FOG_VISIBLE
                                || unit_ids.iter().any(|uid| {
                                    self.units.get(uid).is_some_and(|u| {
                                        u.owner == player_id
                                            && u.pos.distance(FixedVec2::tile_center(res_tile))
                                                <= Fixed::from_int(4)
                                    })
                                })
                        } else {
                            vis >= FOG_EXPLORED
                        }
                    });
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        if !revealed {
                            let naval = u.kind.is_naval();
                            let dest = self
                                .map
                                .nearest_traversable(res_tile, 12, naval)
                                .unwrap_or(res_tile);
                            let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.order = UnitOrder::MoveTo { target: dest };
                                u_mut.guard_pos = FixedVec2::tile_center(dest);
                                u_mut.path = path;
                            }
                            continue;
                        }
                        let valid_gatherer = (u.kind == UnitKind::Villager
                            && res_sprite != SpriteId::ResourceWhale)
                            || (u.kind == UnitKind::FishingBoat
                                && matches!(
                                    res_sprite,
                                    SpriteId::ResourceFish | SpriteId::ResourceWhale
                                ));
                        if !valid_gatherer {
                            continue;
                        }
                        let path =
                            self.map
                                .find_path_mode(u.pos.to_tile(), res_tile, u.kind.is_naval());
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Gather {
                                resource_id: *resource_id,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::TradeWithDock { boat_ids, dock_id } => {
                let Some((dock_tile, dock_owner)) = self
                    .buildings
                    .get(dock_id)
                    .filter(|b| b.kind == BuildingKind::Dock && b.is_complete())
                    .map(|b| (b.center().to_tile(), b.owner))
                else {
                    return;
                };
                // Must trade with another player's dock or a second friendly dock; pick the nearest own dock as home.
                let ref_pos = self
                    .buildings
                    .get(dock_id)
                    .map_or(FixedVec2::tile_center(dock_tile), Building::center);
                let home_dock = self
                    .buildings
                    .values()
                    .filter(|b| {
                        b.owner == player_id
                            && b.kind == BuildingKind::Dock
                            && b.is_complete()
                            && b.id != *dock_id
                    })
                    .min_by_key(|b| (b.center().distance(ref_pos), b.id))
                    .map(|b| b.id);
                let Some(home_id) = home_dock else {
                    if dock_owner == player_id {
                        return;
                    }
                    return;
                };
                for &bid in boat_ids {
                    if let Some(u) = self.units.get(&bid)
                        && u.owner == player_id
                        && u.kind == UnitKind::TradeBoat
                    {
                        let trade_res = u.trade_resource;
                        let mut loaded_cargo = 0u32;
                        if let Some(p) = self.players.get_mut(&player_id) {
                            let stock = match trade_res {
                                ResourceKind::Food => &mut p.food,
                                ResourceKind::Stone => &mut p.stone,
                                ResourceKind::Wood | ResourceKind::Gold => &mut p.wood,
                            };
                            if *stock >= 20 {
                                *stock -= 20;
                                loaded_cargo = 20;
                            }
                        }
                        let dock_approach = self
                            .dock_water_target_from(*dock_id, u.pos.to_tile())
                            .unwrap_or(dock_tile);
                        let path = self
                            .map
                            .find_path_mode(u.pos.to_tile(), dock_approach, true);
                        if let Some(u_mut) = self.units.get_mut(&bid) {
                            u_mut.order = UnitOrder::TradeDock {
                                home_dock_id: home_id,
                                target_dock_id: *dock_id,
                                carrying_gold: 0,
                                carrying_cargo: loaded_cargo,
                                going_to_target: true,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::SetTradeResource { boat_ids, resource } => {
                if *resource == ResourceKind::Gold {
                    return;
                }
                for &bid in boat_ids {
                    if let Some(u) = self.units.get_mut(&bid)
                        && u.owner == player_id
                        && u.kind == UnitKind::TradeBoat
                    {
                        u.trade_resource = *resource;
                    }
                }
            }
            PlayerCommand::LoadTransport {
                unit_ids,
                transport_id,
            } => {
                let Some(t_tile) = self
                    .units
                    .get(transport_id)
                    .filter(|t| t.owner == player_id && t.kind == UnitKind::TransportShip)
                    .map(|t| t.pos.to_tile())
                else {
                    return;
                };
                for &uid in unit_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                        && !u.kind.is_naval()
                    {
                        let shore = if self.map.is_walkable(t_tile) {
                            t_tile
                        } else {
                            self.map.nearest_walkable(t_tile, 8).unwrap_or(t_tile)
                        };
                        let path = self.map.find_path(u.pos.to_tile(), shore);
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::BoardTransport {
                                transport_id: *transport_id,
                            };
                            u_mut.path = path;
                        }
                    } else if let Some(art) = self.artifacts.get(&uid)
                        && art.owner == Some(player_id)
                        && art.aboard_transport_id.is_none()
                    {
                        let shore = if self.map.is_walkable(t_tile) {
                            t_tile
                        } else {
                            self.map.nearest_walkable(t_tile, 8).unwrap_or(t_tile)
                        };
                        let path = self.map.find_path(art.pos.to_tile(), shore);
                        if let Some(art_mut) = self.artifacts.get_mut(&uid) {
                            art_mut.board_transport_id = Some(*transport_id);
                            art_mut.target_tile = Some(shore);
                            art_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::UnloadTransport {
                transport_id,
                target,
            } => {
                let clamped = self.map.clamp_tile(*target);
                if let Some(t) = self.units.get(transport_id)
                    && t.owner == player_id
                    && t.kind == UnitKind::TransportShip
                {
                    let ship_tile = t.pos.to_tile();
                    let cheb_to_target = (ship_tile.x - clamped.x)
                        .abs()
                        .max((ship_tile.y - clamped.y).abs());
                    if self.map.is_walkable(clamped) && cheb_to_target <= 2 {
                        // Already adjacent to the chosen shore tile -> disembark immediately.
                        if let Some(t_mut) = self.units.get_mut(transport_id) {
                            t_mut.order = UnitOrder::UnloadAt { target: clamped };
                            t_mut.path.clear();
                        }
                    } else if let Some(coast_water) = self.map.nearest_coastal_water(clamped, 40) {
                        let path = self.map.find_path_mode(ship_tile, coast_water, true);
                        let already_at_coast = (ship_tile.x - coast_water.x)
                            .abs()
                            .max((ship_tile.y - coast_water.y).abs())
                            <= 1;
                        // Only accept the unload order if the ship can actually sail to a coastal
                        // landing tile (or is already docked there) — never teleport across land!
                        if (!path.is_empty() || already_at_coast)
                            && let Some(t_mut) = self.units.get_mut(transport_id)
                        {
                            t_mut.order = UnitOrder::UnloadAt { target: clamped };
                            t_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::AttackTarget {
                unit_ids,
                target_id,
            } => {
                let Some(target_tile) = self.entity_tile(*target_id) else {
                    return;
                };
                let is_ai = self.players.get(&player_id).is_some_and(|p| p.is_ai);
                let revealed = is_ai
                    || self.players.get(&player_id).is_some_and(|p| {
                        let vis = self.fog.visibility_at(p.team, target_tile);
                        if self.buildings.contains_key(target_id) {
                            vis >= FOG_EXPLORED
                        } else {
                            vis == FOG_VISIBLE
                        }
                    });
                for &uid in unit_ids {
                    if uid == *target_id {
                        continue;
                    }
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id {
                            continue;
                        }
                        if !revealed {
                            let naval = u.kind.is_naval();
                            let dest = self
                                .map
                                .nearest_traversable(target_tile, 12, naval)
                                .unwrap_or(target_tile);
                            let path = self.map.find_path_mode(u.pos.to_tile(), dest, naval);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.order = UnitOrder::MoveTo { target: dest };
                                u_mut.guard_pos = FixedVec2::tile_center(dest);
                                u_mut.path = path;
                            }
                            continue;
                        }
                        if u.kind == UnitKind::Priest {
                            let path = self.map.find_path(u.pos.to_tile(), target_tile);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.order = UnitOrder::Convert {
                                    target_id: *target_id,
                                    progress: 0,
                                };
                                u_mut.path = path;
                            }
                            continue;
                        }
                        let path = self.map.find_path_mode(
                            u.pos.to_tile(),
                            target_tile,
                            u.kind.is_naval(),
                        );
                        if let Some(u_mut) = self.units.get_mut(&uid) {
                            u_mut.order = UnitOrder::Attack {
                                target_id: *target_id,
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::SacrificePriest {
                priest_id,
                target_id,
            } => {
                self.sacrifice_priest(player_id, *priest_id, *target_id);
            }
            PlayerCommand::HealOrConvert {
                priest_ids,
                target_id,
            } => {
                let (is_enemy, target_tile) = if let Some(tu) = self.units.get(target_id) {
                    let enemy = self.are_enemies(player_id, tu.owner);
                    if enemy && tu.kind == UnitKind::Priest {
                        let has_mono = self
                            .players
                            .get(&player_id)
                            .is_some_and(|p| p.has_tech(TechId::Monotheism));
                        if !has_mono {
                            return;
                        }
                    }
                    (enemy, tu.pos.to_tile())
                } else if let Some(tb) = self.buildings.get(target_id) {
                    let has_mono = self
                        .players
                        .get(&player_id)
                        .is_some_and(|p| p.has_tech(TechId::Monotheism));
                    if !has_mono
                        || matches!(tb.kind, BuildingKind::TownCenter | BuildingKind::Wonder)
                    {
                        return;
                    }
                    (self.are_enemies(player_id, tb.owner), tb.center().to_tile())
                } else {
                    return;
                };
                for &pid in priest_ids {
                    if let Some(u) = self.units.get(&pid)
                        && u.owner == player_id
                        && u.kind == UnitKind::Priest
                    {
                        let path = self.map.find_path(u.pos.to_tile(), target_tile);
                        if let Some(u_mut) = self.units.get_mut(&pid) {
                            u_mut.order = if is_enemy {
                                UnitOrder::Convert {
                                    target_id: *target_id,
                                    progress: 0,
                                }
                            } else {
                                UnitOrder::Heal {
                                    target_id: *target_id,
                                }
                            };
                            u_mut.path = path;
                        }
                    }
                }
            }
            PlayerCommand::TrainUnit {
                building_id,
                unit_kind,
            } => {
                if self.training_status(player_id, *building_id, *unit_kind)
                    != TrainingStatus::Ready
                {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                let cost = civ_unit_cost(player.civ, *unit_kind);
                if !player.deduct(cost) {
                    return;
                }
                let t_ticks = if player.steroids_mode {
                    1
                } else {
                    unit_stats(*unit_kind).train_ticks
                };
                if let Some(b_mut) = self.buildings.get_mut(building_id) {
                    b_mut.train_queue.push(TrainQueueItem {
                        kind: *unit_kind,
                        remaining_ticks: t_ticks,
                        total_ticks: t_ticks,
                    });
                }
            }
            PlayerCommand::CancelTrain {
                building_id,
                queue_index,
            } => {
                let idx = usize::from(*queue_index);
                let removed = self.buildings.get_mut(building_id).and_then(|b| {
                    if b.owner == player_id && idx < b.train_queue.len() {
                        Some(b.train_queue.remove(idx).kind)
                    } else {
                        None
                    }
                });
                if let Some(kind) = removed
                    && let Some(p) = self.players.get_mut(&player_id)
                {
                    let refund = civ_unit_cost(p.civ, kind);
                    p.food = p.food.saturating_add(refund.food);
                    p.wood = p.wood.saturating_add(refund.wood);
                    p.gold = p.gold.saturating_add(refund.gold);
                    p.stone = p.stone.saturating_add(refund.stone);
                }
            }
            PlayerCommand::ConstructBuilding {
                builder_ids,
                kind,
                tile,
                append,
            } => {
                if !self.can_place_building(player_id, *kind, *tile) {
                    return;
                }
                let Some(player) = self.players.get_mut(&player_id) else {
                    return;
                };
                let cost = civ_building_cost(player.civ, *kind);
                if !player.deduct(cost) {
                    return;
                }
                let bid = self.spawn_building(player_id, *kind, *tile, false);
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid) {
                        if u.owner != player_id || u.kind != UnitKind::Villager {
                            continue;
                        }
                        let busy = !matches!(u.order, UnitOrder::Idle);
                        if *append && busy {
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut
                                    .queued_orders
                                    .push(UnitOrder::Build { building_id: bid });
                            }
                        } else {
                            let from = u.pos.to_tile();
                            let btarget =
                                self.building_walk_target_from(bid, from).unwrap_or(*tile);
                            let path = self.map.find_path(from, btarget);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.queued_orders.clear();
                                u_mut.order = UnitOrder::Build { building_id: bid };
                                u_mut.path = path;
                            }
                        }
                    }
                }
            }
            PlayerCommand::RepairBuilding {
                builder_ids,
                building_id,
                append,
            } => {
                let Some((b_owner, is_complete, hp, max_hp)) = self
                    .buildings
                    .get(building_id)
                    .map(|b| (b.owner, b.is_complete(), b.hp, b.max_hp))
                else {
                    return;
                };
                if b_owner != player_id || (is_complete && hp >= max_hp) {
                    return;
                }
                let target_order = if is_complete {
                    UnitOrder::Repair {
                        building_id: *building_id,
                    }
                } else {
                    UnitOrder::Build {
                        building_id: *building_id,
                    }
                };
                for &uid in builder_ids {
                    if let Some(u) = self.units.get(&uid)
                        && u.owner == player_id
                        && u.kind == UnitKind::Villager
                    {
                        let busy = !matches!(u.order, UnitOrder::Idle);
                        if *append && busy {
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.queued_orders.push(target_order.clone());
                            }
                        } else {
                            let from = u.pos.to_tile();
                            let btarget = self
                                .building_walk_target_from(*building_id, from)
                                .unwrap_or(TileCoord::new(0, 0));
                            let path = self.map.find_path(from, btarget);
                            if let Some(u_mut) = self.units.get_mut(&uid) {
                                u_mut.queued_orders.clear();
                                u_mut.order = target_order.clone();
                                u_mut.path = path;
                            }
                        }
                    }
                }
            }
            PlayerCommand::ResearchTech { building_id, tech } => {
                self.begin_research(player_id, *building_id, Research::Tech(*tech));
            }
            PlayerCommand::CancelResearch { building_id } => {
                self.cancel_research(player_id, *building_id);
            }
            PlayerCommand::MarketTrade { sell, buy, amount } => {
                if sell == buy || *amount == 0 {
                    return;
                }
                let has_market = self.buildings.values().any(|b| {
                    b.owner == player_id && b.kind == BuildingKind::Market && b.is_complete()
                });
                if !has_market {
                    return;
                }
                let qty = (*amount).clamp(50, 500);
                let traded = if let Some(p) = self.players.get_mut(&player_id) {
                    let has_coinage = p.has_tech(TechId::Coinage);
                    let buy_pct = if has_coinage { 115 } else { 125 };
                    let sell_pct = if has_coinage { 85 } else { 75 };
                    let cost_needed = if *sell == ResourceKind::Gold {
                        (qty * buy_pct) / 100
                    } else {
                        qty
                    };
                    let gain = if *buy == ResourceKind::Gold {
                        (qty * sell_pct) / 100
                    } else {
                        qty
                    };
                    let avail = match sell {
                        ResourceKind::Food => &mut p.food,
                        ResourceKind::Wood => &mut p.wood,
                        ResourceKind::Gold => &mut p.gold,
                        ResourceKind::Stone => &mut p.stone,
                    };
                    if *avail >= cost_needed {
                        *avail -= cost_needed;
                        match buy {
                            ResourceKind::Food => p.food = p.food.saturating_add(gain),
                            ResourceKind::Wood => p.wood = p.wood.saturating_add(gain),
                            ResourceKind::Gold => p.gold = p.gold.saturating_add(gain),
                            ResourceKind::Stone => p.stone = p.stone.saturating_add(gain),
                        }
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };
                if traded {
                    self.emit_event(SoundId::MarketTrade, TileCoord::new(0, 0), Some(player_id));
                }
            }
            PlayerCommand::SendTribute {
                target_player,
                resource,
                amount,
            } => {
                if *target_player == player_id
                    || *amount == 0
                    || !self.completed(player_id, BuildingKind::Market)
                {
                    return;
                }
                if self.players.get(target_player).is_none_or(|p| p.defeated) {
                    return;
                }
                let qty = (*amount).clamp(50, 2000);
                let paid = if let Some(sender) = self.players.get_mut(&player_id) {
                    let fee = sender.tribute_fee_pct(self.full_tech_tree);
                    let total_cost = qty + (qty * fee) / 100;
                    let avail = match resource {
                        ResourceKind::Food => &mut sender.food,
                        ResourceKind::Wood => &mut sender.wood,
                        ResourceKind::Gold => &mut sender.gold,
                        ResourceKind::Stone => &mut sender.stone,
                    };
                    if *avail >= total_cost {
                        *avail -= total_cost;
                        sender.tribute_sent = sender.tribute_sent.saturating_add(u64::from(qty));
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };
                if paid && let Some(recv) = self.players.get_mut(target_player) {
                    match resource {
                        ResourceKind::Food => recv.food = recv.food.saturating_add(qty),
                        ResourceKind::Wood => recv.wood = recv.wood.saturating_add(qty),
                        ResourceKind::Gold => recv.gold = recv.gold.saturating_add(qty),
                        ResourceKind::Stone => recv.stone = recv.stone.saturating_add(qty),
                    }
                    self.emit_event(SoundId::Tribute, TileCoord::new(0, 0), Some(*target_player));
                }
            }
            PlayerCommand::SetDiplomacy {
                target_player,
                stance,
            } => {
                if *target_player == player_id || !self.players.contains_key(target_player) {
                    return;
                }
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.diplomacy.insert(*target_player, *stance);
                }
            }
            PlayerCommand::SetRallyPoint { building_id, tile } => {
                let clamped = self.map.clamp_tile(*tile);
                if let Some(b) = self.buildings.get_mut(building_id)
                    && b.owner == player_id
                {
                    b.rally_point = Some(clamped);
                }
            }
            PlayerCommand::AdvanceAge { building_id } => {
                if let Some((age, _)) = self.players.get(&player_id).and_then(|p| next_age(p.age)) {
                    self.begin_research(player_id, *building_id, Research::Advance(age));
                }
            }
            PlayerCommand::StopUnits { unit_ids } => {
                for &uid in unit_ids {
                    if let Some(u) = self.units.get_mut(&uid)
                        && u.owner == player_id
                    {
                        u.order = UnitOrder::Idle;
                        u.anim_state = UnitAnimState::Idle;
                        u.path.clear();
                    } else if let Some(art) = self.artifacts.get_mut(&uid)
                        && art.owner == Some(player_id)
                    {
                        art.path.clear();
                        art.target_tile = None;
                        art.board_transport_id = None;
                        art.moving = false;
                    }
                }
            }
            PlayerCommand::DeleteEntities { entity_ids } => {
                for &eid in entity_ids {
                    if let Some(u) = self.units.get(&eid)
                        && u.owner == player_id
                    {
                        if let Some(removed) = self.units.remove(&eid) {
                            let tile = removed.pos.to_tile();
                            let die_sfx = SoundId::death_for_unit(removed.kind);
                            self.spawn_corpse(&removed);
                            self.emit_event(die_sfx, tile, Some(player_id));
                        }
                    } else if let Some(b) = self.buildings.get(&eid)
                        && b.owner == player_id
                    {
                        // Refund active research & queued unit training at 100% (AoE 1 rules).
                        self.cancel_research(player_id, eid);
                        self.wonder_timers.remove(&eid);
                        if let Some(removed) = self.buildings.remove(&eid) {
                            if let Some(p) = self.players.get_mut(&player_id) {
                                for item in &removed.train_queue {
                                    let u_refund = civ_unit_cost(p.civ, item.kind);
                                    p.food = p.food.saturating_add(u_refund.food);
                                    p.wood = p.wood.saturating_add(u_refund.wood);
                                    p.gold = p.gold.saturating_add(u_refund.gold);
                                    p.stone = p.stone.saturating_add(u_refund.stone);
                                }
                                // Authentic AoE 1 (1997): completed buildings refund 0%;
                                // unfinished foundations refund proportional unbuilt work.
                                if removed.build_required > 0
                                    && removed.build_progress < removed.build_required
                                {
                                    let unbuilt =
                                        u32::from(removed.build_required - removed.build_progress);
                                    let req = u32::from(removed.build_required);
                                    let b_cost = civ_building_cost(p.civ, removed.kind);
                                    p.food = p.food.saturating_add((b_cost.food * unbuilt) / req);
                                    p.wood = p.wood.saturating_add((b_cost.wood * unbuilt) / req);
                                    p.gold = p.gold.saturating_add((b_cost.gold * unbuilt) / req);
                                    p.stone =
                                        p.stone.saturating_add((b_cost.stone * unbuilt) / req);
                                }
                            }
                            self.unblock_building(&removed);
                            let center_tile = removed.center().to_tile();
                            if removed.kind == BuildingKind::Farm {
                                let plot_id = self
                                    .resources
                                    .values()
                                    .find(|r| {
                                        r.sprite == SpriteId::ResourceFarmPlot
                                            && r.tile == center_tile
                                    })
                                    .map(|r| r.id);
                                if let Some(pid) = plot_id {
                                    self.resources.remove(&pid);
                                }
                            } else {
                                let rid = self.alloc_id();
                                self.rubble.push(RubbleMarker {
                                    id: rid,
                                    tile: removed.tile,
                                    footprint: removed.footprint,
                                    remaining_ticks: 1_800,
                                });
                            }
                            let destroy_sfx = if removed.kind == BuildingKind::Wonder {
                                SoundId::WonderKilled
                            } else {
                                SoundId::BuildingDestroyed
                            };
                            self.emit_event(destroy_sfx, center_tile, Some(player_id));
                        }
                    }
                }
                self.check_victory();
            }
            PlayerCommand::TriggerCheat { code } => {
                self.execute_cheat(player_id, code);
            }
            PlayerCommand::SetAutoReseedFarms { enabled } => {
                if self.auto_reseed_allowed
                    && let Some(p) = self.players.get_mut(&player_id)
                {
                    p.auto_reseed_farms = *enabled;
                }
            }
            PlayerCommand::ChatMessage { text } => {
                let clean: String = text.trim().chars().take(180).collect();
                if !clean.is_empty() {
                    let pname = self
                        .players
                        .get(&player_id)
                        .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
                    self.push_chat(format!("{pname}: {clean}"));
                }
            }
            PlayerCommand::SendTaunt { taunt_id } => {
                if (1..=25).contains(taunt_id) {
                    let pname = self
                        .players
                        .get(&player_id)
                        .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
                    let phrase = TAUNT_TEXTS[usize::from(*taunt_id - 1)];
                    self.recent_taunts.push((player_id, *taunt_id));
                    self.push_chat(format!("{pname}: ({taunt_id}) {phrase}"));
                }
            }
            PlayerCommand::SendFlare { tile } => {
                let clamped = self.map.clamp_tile(*tile);
                self.flares.push(RenderFlare {
                    player_id,
                    tile: clamped,
                    remaining_ticks: 160,
                });
                if self.flares.len() > 16 {
                    self.flares.remove(0);
                }
                let pname = self
                    .players
                    .get(&player_id)
                    .map_or_else(|| format!("Spieler {player_id}"), |p| p.username.clone());
                self.push_chat(format!(
                    "[Signal] {pname} markiert Position ({}, {})",
                    clamped.x, clamped.y
                ));
                self.emit_event(SoundId::Flare, clamped, Some(player_id));
            }
            PlayerCommand::Resign => {
                if let Some(p) = self.players.get_mut(&player_id) {
                    p.defeated = true;
                }
                self.check_victory();
            }
        }
    }

    pub(super) fn push_chat(&mut self, msg: String) {
        self.chat_feed.push(msg);
        self.chat_seq = self.chat_seq.saturating_add(1);
        if self.chat_feed.len() > 24 {
            let excess = self.chat_feed.len() - 24;
            self.chat_feed.drain(0..excess);
        }
    }
}
