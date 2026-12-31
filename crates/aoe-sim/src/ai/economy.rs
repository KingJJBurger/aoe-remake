use super::{
    Age, AiStrategy, BuildingKind, Decision, MapType, PlayerCommand, Research, ResearchStatus,
    ResourceKind, TechId, TurnCommand, UnitKind, UnitOrder, building_stats, civ_ai_strategy,
    civ_allows_tech, civ_building_cost, civ_unit_cost, find_build_spot_in_radius, find_dock_spot,
    find_dropoff_spot, find_explore_tile, next_age, tech_stats, unit_stats,
};

pub(super) fn manage_economy(decision: &Decision, cmds: &mut Vec<TurnCommand>) {
    let Decision {
        world,
        ai_player,
        tc,
        player,
        profile,
        plan,
        personality,
    } = *decision;
    let age = player.age as u8;
    let civ = player.civ;
    let tc_id = tc.id;
    let tc_tile = tc.tile;
    let tc_center = tc.center();

    let own_villagers: Vec<u32> = world
        .units
        .values()
        .filter(|u| u.owner == ai_player && u.kind == UnitKind::Villager)
        .map(|u| u.id)
        .collect();

    let idle_villagers: Vec<u32> = world
        .units
        .values()
        .filter(|u| {
            u.owner == ai_player
                && u.kind == UnitKind::Villager
                && matches!(u.order, UnitOrder::Idle)
        })
        .map(|u| u.id)
        .collect();

    // 1. Optional early civilian explorer (`SN 0, 3, 35`) + send remaining idle villagers to gather
    let mut civ_explorers_to_assign = personality.map_or(0, |p| {
        let desired = p.desired_civ_explorers(own_villagers.len());
        if desired == 0 || own_villagers.len() < 4 || world.tick > 3600 {
            return 0;
        }
        let already_exploring = world
            .units
            .values()
            .filter(|u| {
                u.owner == ai_player
                    && u.kind == UnitKind::Villager
                    && matches!(u.order, UnitOrder::MoveTo { .. })
            })
            .count();
        desired.saturating_sub(already_exploring)
    });

    for (idx, &vid) in idle_villagers.iter().enumerate() {
        if civ_explorers_to_assign > 0
            && let Some(scout_tile) = find_explore_tile(
                world,
                player.team,
                tc_tile,
                false,
                world.turn + u64::from(vid),
            )
        {
            civ_explorers_to_assign -= 1;
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::MoveUnits {
                    unit_ids: vec![vid],
                    target: scout_tile,
                },
            });
            continue;
        }
        // Single idle workers should retain their place in the distribution.
        let slot = own_villagers
            .iter()
            .position(|&id| id == vid)
            .unwrap_or(idx);
        let want_kind = match slot % 6 {
            0 | 1 => ResourceKind::Food,
            2 | 3 => ResourceKind::Wood,
            4 => ResourceKind::Gold,
            _ => {
                if player.age >= Age::Tool && profile.builds_towers {
                    ResourceKind::Stone
                } else {
                    ResourceKind::Food
                }
            }
        };
        let target_res = world
            .resources
            .values()
            .filter(|r| {
                r.remaining > 0
                    && r.sprite != crate::ids::SpriteId::ResourceWhale
                    && r.owner.is_none_or(|o| o == ai_player)
                    && (r.sprite != crate::ids::SpriteId::ResourceFish
                        || world.map.nearest_walkable(r.tile, 1).is_some())
            })
            .min_by_key(|r| {
                let dx = r.tile.x - tc_tile.x;
                let dy = r.tile.y - tc_tile.y;
                (r.kind != want_kind, dx * dx + dy * dy, r.id)
            });

        if let Some(res) = target_res {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::GatherResource {
                    unit_ids: vec![vid],
                    resource_id: res.id,
                },
            });
        }
    }

    let pop_now = world.player_population(ai_player);
    let pop_cap = world.player_pop_capacity(ai_player);
    let unfinished = world
        .buildings
        .values()
        .find(|b| b.owner == ai_player && !b.is_complete());

    // A lost builder must not block the rest of the build order; honor `SN 4` (`cap_civ_builders`).
    if let Some(site) = unfinished {
        let builder_cap = personality.map_or(1, crate::skirmish::Personality::builder_cap);
        let assigned_builders: usize = world
            .units
            .values()
            .filter(|u| {
                u.owner == ai_player
                    && matches!(u.order, UnitOrder::Build { building_id } if building_id == site.id)
            })
            .count();
        if assigned_builders < builder_cap {
            let need = builder_cap - assigned_builders;
            let mut candidates: Vec<u32> = own_villagers
                .iter()
                .copied()
                .filter(|id| {
                    !matches!(
                        world.units[id].order,
                        UnitOrder::Build { building_id } if building_id == site.id
                    )
                })
                .collect();
            candidates.sort_by_key(|id| world.units[id].pos.distance(site.center()));
            candidates.truncate(need);
            if !candidates.is_empty() {
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::RepairBuilding {
                        builder_ids: candidates,
                        building_id: site.id,
                        append: false,
                    },
                });
            }
        }
    }

    let count_b = |kind: BuildingKind| -> usize {
        world
            .buildings
            .values()
            .filter(|b| b.owner == ai_player && b.kind == kind)
            .count()
    };

    // 2. Progressive AoE 1 Build Order (Houses -> Eco -> Military -> Bronze/Iron -> Coastal Dock)
    if unfinished.is_none()
        && let Some(&builder) = own_villagers.first()
    {
        let is_water_map = matches!(
            world.map.map_type,
            MapType::Islands
                | MapType::Mediterranean
                | MapType::Coastal
                | MapType::Continental
                | MapType::Narrows
        );

        let elapsed_secs = world.tick / crate::world::SIM_TICKS_PER_SECOND;
        let planned = plan.and_then(|order| {
            order.buildings.iter().find_map(|&(phase, kind, target)| {
                (phase <= age
                    && count_b(kind) < usize::from(target)
                    && building_stats(kind).required_age <= player.age
                    && world.missing_build_requirement(ai_player, kind).is_none()
                    && (kind != BuildingKind::Barracks
                        || elapsed_secs >= profile.min_barracks_secs)
                    && (kind != BuildingKind::Dock
                        || (is_water_map
                            && find_dock_spot(world, tc_tile, building_stats(kind).footprint)
                                .is_some()))
                    && (kind != BuildingKind::Farm || count_b(kind) < profile.max_farms)
                    && (kind != BuildingKind::WatchTower || profile.builds_towers))
                    .then_some(kind)
            })
        });
        let next_build = if pop_now + 2 >= pop_cap && pop_cap < world.pop_limit {
            Some(BuildingKind::House)
        } else if count_b(BuildingKind::StoragePit) == 0 {
            Some(BuildingKind::StoragePit)
        } else if count_b(BuildingKind::Granary) == 0 {
            Some(BuildingKind::Granary)
        } else if planned.is_some() {
            planned
        } else if count_b(BuildingKind::Barracks) == 0 && elapsed_secs >= profile.min_barracks_secs
        {
            Some(BuildingKind::Barracks)
        } else if is_water_map
            && count_b(BuildingKind::Dock) == 0
            && player.wood >= 100
            && find_dock_spot(world, tc_tile, building_stats(BuildingKind::Dock).footprint)
                .is_some()
        {
            Some(BuildingKind::Dock)
        } else if player.age >= Age::Tool && count_b(BuildingKind::Market) == 0 {
            Some(BuildingKind::Market)
        } else if count_b(BuildingKind::Farm) < profile.max_farms
            && player.age >= Age::Tool
            && world
                .buildings
                .values()
                .any(|b| b.owner == ai_player && b.kind == BuildingKind::Market && b.is_complete())
            && player.wood >= 130
        {
            Some(BuildingKind::Farm)
        } else if player.age >= Age::Tool && count_b(BuildingKind::ArcheryRange) == 0 {
            Some(BuildingKind::ArcheryRange)
        } else if player.age >= Age::Tool && count_b(BuildingKind::Stable) == 0 {
            Some(BuildingKind::Stable)
        } else if profile.builds_towers
            && player.age >= Age::Tool
            && player.has_tech(TechId::WatchTower)
            && count_b(BuildingKind::WatchTower) < 2
            && player.stone >= 150
        {
            Some(BuildingKind::WatchTower)
        } else if profile.builds_advanced_military
            && player.age >= Age::Bronze
            && count_b(BuildingKind::Academy) == 0
            && world
                .missing_build_requirement(ai_player, BuildingKind::Academy)
                .is_none()
        {
            Some(BuildingKind::Academy)
        } else if profile.builds_advanced_military
            && player.age >= Age::Bronze
            && count_b(BuildingKind::SiegeWorkshop) == 0
        {
            Some(BuildingKind::SiegeWorkshop)
        } else if profile.builds_advanced_military
            && player.age >= Age::Bronze
            && count_b(BuildingKind::Temple) == 0
        {
            Some(BuildingKind::Temple)
        } else if profile.researches_full_techs
            && player.age >= Age::Bronze
            && count_b(BuildingKind::GovernmentCenter) == 0
        {
            Some(BuildingKind::GovernmentCenter)
        } else {
            None
        };

        if let Some(kind) = next_build {
            let stats = building_stats(kind);
            let cost = civ_building_cost(civ, kind);
            let spot = if stats.coastal {
                find_dock_spot(world, tc_tile, stats.footprint)
            } else {
                find_dropoff_spot(
                    world,
                    ai_player,
                    tc_tile,
                    kind,
                    stats.footprint,
                    personality,
                )
                .or_else(|| {
                    plan.and_then(|order| {
                        order.building_site(
                            world,
                            ai_player,
                            tc_center.to_tile(),
                            kind,
                            stats.footprint,
                        )
                    })
                })
                .or_else(|| {
                    let max_r = personality
                        .and_then(|p| p.town_max_size)
                        .map_or(20, i32::from)
                        .clamp(12, 28);
                    find_build_spot_in_radius(world, ai_player, tc_tile, stats.footprint, max_r)
                })
            };
            if player.age >= stats.required_age
                && player.can_afford(cost)
                && let Some(tile) = spot
                && world.can_place_building(ai_player, kind, tile)
            {
                let builder_cap = personality.map_or(1, crate::skirmish::Personality::builder_cap);
                let builders = if builder_cap <= 1 {
                    vec![builder]
                } else {
                    let mut cands: Vec<u32> = own_villagers.clone();
                    let target_center = crate::fixed::FixedVec2::tile_center(tile);
                    cands.sort_by_key(|id| world.units[id].pos.distance(target_center));
                    cands.truncate(builder_cap.min(own_villagers.len().max(1)));
                    if cands.is_empty() {
                        cands.push(builder);
                    }
                    cands
                };
                cmds.push(TurnCommand {
                    player_id: ai_player,
                    command: PlayerCommand::ConstructBuilding {
                        builder_ids: builders,
                        kind,
                        tile,
                        append: false,
                    },
                });
            }
        }
    }

    // 3. Research Technologies across Storage Pit, Market, Granary, Government Center, Temple
    let scripted_techs: Vec<_> = plan
        .into_iter()
        .flat_map(|p| &p.techs)
        .filter_map(|&(phase, tech)| (phase <= age).then_some(tech))
        .collect();
    let tech_list: &[TechId] = if plan.is_some() {
        &scripted_techs
    } else if profile.researches_full_techs {
        &[
            TechId::WatchTower,
            TechId::Axe,
            TechId::ShortSword,
            TechId::Toolworking,
            TechId::LeatherArmor,
            TechId::Woodworking,
            TechId::Domestication,
            TechId::GoldMining,
            TechId::StoneMining,
            TechId::Wheel,
            TechId::BronzeShield,
            TechId::Metalworking,
            TechId::ScaleArmor,
            TechId::Plow,
            TechId::Artisanship,
            TechId::SentryTower,
            TechId::GuardTower,
            TechId::Architecture,
            TechId::Fanaticism,
            TechId::ImprovedBowman,
            TechId::CompositeBow,
            TechId::WarGalleyUpgrade,
            TechId::TriremeUpgrade,
            TechId::CatapultTriremeUpgrade,
            TechId::Metallurgy,
            TechId::ChainMail,
            TechId::IronShield,
            TechId::Engineering,
            TechId::BallistaTower,
        ]
    } else {
        &[
            TechId::WatchTower,
            TechId::Axe,
            TechId::ShortSword,
            TechId::Toolworking,
            TechId::LeatherArmor,
        ]
    };

    for &tech in tech_list {
        let ts = tech_stats(tech);
        if player.has_tech(tech) || player.age < ts.required_age || !player.can_afford(ts.cost) {
            continue;
        }
        if let Some(b) = world.buildings.values().find(|b| {
            b.owner == ai_player
                && b.kind == ts.building
                && world.research_status(ai_player, Some(b.id), Research::Tech(tech))
                    == ResearchStatus::Ready
        }) {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::ResearchTech {
                    building_id: b.id,
                    tech,
                },
            });
            break;
        }
    }

    // 4. Advance Ages up to profile.max_age
    if player.age < profile.max_age
        && own_villagers.len() >= 5.min(profile.villager_cap)
        && let Some((target, cost)) = next_age(player.age)
        && world.research_status(ai_player, Some(tc_id), Research::Advance(target))
            == ResearchStatus::Ready
        && player.can_afford(cost)
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::AdvanceAge { building_id: tc_id },
        });
    }

    // 5. Train Villagers up to difficulty cap
    let villager_cap = plan
        .and_then(|p| {
            p.units
                .iter()
                .filter(|&&(phase, _, kind, _)| phase <= age && kind == UnitKind::Villager)
                .map(|&(_, _, _, count)| usize::from(count))
                .max()
        })
        .unwrap_or(profile.villager_cap)
        .clamp(4, profile.villager_cap);
    if own_villagers.len() < villager_cap
        && pop_now < pop_cap
        && tc.research.is_none()
        && tc.train_queue.is_empty()
        && player.can_afford(civ_unit_cost(civ, UnitKind::Villager))
    {
        cmds.push(TurnCommand {
            player_id: ai_player,
            command: PlayerCommand::TrainUnit {
                building_id: tc_id,
                unit_kind: UnitKind::Villager,
            },
        });
    }

    // 6. Train Civ-Personality-driven military army (respects authentic civ tech-tree rules!)
    let strategy = civ_ai_strategy(civ);
    let try_train = |cmds: &mut Vec<TurnCommand>, bkind: BuildingKind, ukind: UnitKind| {
        if pop_now >= pop_cap {
            return;
        }
        if !world.unit_enabled(civ, ukind) {
            return;
        }
        let ustats = unit_stats(ukind);
        if player.age < ustats.required_age {
            return;
        }
        if let Some(req_tech) = ustats.required_tech
            && !player.has_tech(req_tech)
        {
            return;
        }
        if !player.can_afford(civ_unit_cost(civ, ukind)) {
            return;
        }
        if let Some(b) = world.buildings.values().find(|b| {
            b.owner == ai_player
                && b.kind == bkind
                && b.is_complete()
                && b.research.is_none()
                && b.train_queue.is_empty()
        }) {
            cmds.push(TurnCommand {
                player_id: ai_player,
                command: PlayerCommand::TrainUnit {
                    building_id: b.id,
                    unit_kind: ukind,
                },
            });
        }
    };

    if let Some(order) = plan {
        let mut trained_buildings: Vec<u32> = Vec::new();
        let mut try_train_batch = |cmds: &mut Vec<TurnCommand>,
                                   bkind: BuildingKind,
                                   ukind: UnitKind,
                                   max_batch: usize| {
            if pop_now >= pop_cap {
                return 0usize;
            }
            if !world.unit_enabled(civ, ukind) {
                return 0;
            }
            let ustats = unit_stats(ukind);
            if player.age < ustats.required_age {
                return 0;
            }
            if let Some(req_tech) = ustats.required_tech
                && !player.has_tech(req_tech)
            {
                return 0;
            }
            if !player.can_afford(civ_unit_cost(civ, ukind)) {
                return 0;
            }
            let mut issued = 0usize;
            for b in world.buildings.values() {
                if issued >= max_batch {
                    break;
                }
                if b.owner == ai_player
                    && b.kind == bkind
                    && b.is_complete()
                    && b.research.is_none()
                    && b.train_queue.is_empty()
                    && !trained_buildings.contains(&b.id)
                {
                    trained_buildings.push(b.id);
                    cmds.push(TurnCommand {
                        player_id: ai_player,
                        command: PlayerCommand::TrainUnit {
                            building_id: b.id,
                            unit_kind: ukind,
                        },
                    });
                    issued += 1;
                }
            }
            issued
        };

        if order.steps.is_empty() {
            for &(phase, building, requested, target) in &order.units {
                if phase > age || requested == UnitKind::Villager {
                    continue;
                }
                let kind =
                    crate::data::replaced_unit(requested, &player.techs).unwrap_or(requested);
                if !crate::data::can_train(building, kind) {
                    continue;
                }
                let count = world
                    .units
                    .values()
                    .filter(|u| u.owner == ai_player && u.kind == kind)
                    .count();
                if count < usize::from(target) && try_train_batch(cmds, building, kind, 1) > 0 {
                    break;
                }
            }
        } else {
            for step in &order.steps {
                let crate::skirmish::BuildStep::Train {
                    phase,
                    building,
                    unit,
                    target,
                    batch,
                } = *step
                else {
                    continue;
                };
                if phase > age || unit == UnitKind::Villager {
                    continue;
                }
                let kind = crate::data::replaced_unit(unit, &player.techs).unwrap_or(unit);
                if !crate::data::can_train(building, kind) {
                    continue;
                }
                let count = world
                    .units
                    .values()
                    .filter(|u| u.owner == ai_player && u.kind == kind)
                    .count();
                if count < usize::from(target) {
                    let want_batch = usize::from(batch.max(1)).min(usize::from(target) - count);
                    if try_train_batch(cmds, building, kind, want_batch) > 0 {
                        break;
                    }
                }
            }
        }
    } else {
        // Civ-specific upgrade tech research (e.g. Legion, Phalanx, HeavyCavalry, Wheel, Ballistics)
        if profile.researches_full_techs {
            let strat_techs: &[TechId] = match strategy {
                AiStrategy::InfantryLegion => &[
                    TechId::BroadSwordsman,
                    TechId::LongSwordsman,
                    TechId::Legion,
                    TechId::Logistics,
                ],
                AiStrategy::HoplitePhalanx => {
                    &[TechId::Phalanx, TechId::Centurion, TechId::Aristocracy]
                }
                AiStrategy::CavalryRaid => &[
                    TechId::HeavyCavalry,
                    TechId::Cataphract,
                    TechId::Nobility,
                    TechId::ArmoredElephant,
                ],
                AiStrategy::ChariotRush => &[
                    TechId::Wheel,
                    TechId::Nobility,
                    TechId::ScytheChariot,
                    TechId::Ballistics,
                ],
                AiStrategy::ArcherNaval => &[
                    TechId::ImprovedBowman,
                    TechId::Ballistics,
                    TechId::Alchemy,
                    TechId::Juggernaut,
                ],
            };
            for &tech in strat_techs {
                if !player.has_tech(tech) && (world.full_tech_tree || civ_allows_tech(civ, tech)) {
                    let ts = tech_stats(tech);
                    if player.age >= ts.required_age
                        && player.can_afford(ts.cost)
                        && let Some(tb) = world.buildings.values().find(|b| {
                            b.owner == ai_player
                                && b.kind == ts.building
                                && world.research_status(
                                    ai_player,
                                    Some(b.id),
                                    Research::Tech(tech),
                                ) == ResearchStatus::Ready
                        })
                    {
                        cmds.push(TurnCommand {
                            player_id: ai_player,
                            command: PlayerCommand::ResearchTech {
                                building_id: tb.id,
                                tech,
                            },
                        });
                        break;
                    }
                }
            }
        }

        let infantry_kind = if player.has_tech(TechId::ShortSword) && player.gold >= 15 {
            UnitKind::Swordsman
        } else if player.has_tech(TechId::Axe) {
            UnitKind::Axeman
        } else {
            UnitKind::Clubman
        };
        try_train(cmds, BuildingKind::Barracks, infantry_kind);

        let archer_kind = if strategy == AiStrategy::ChariotRush
            && player.age >= Age::Bronze
            && player.has_tech(TechId::Wheel)
        {
            UnitKind::ChariotArcher
        } else if player.age >= Age::Iron && player.gold >= 70 {
            UnitKind::HorseArcher
        } else if player.has_tech(TechId::CompositeBow) {
            UnitKind::CompositeBowman
        } else {
            UnitKind::Bowman
        };
        try_train(cmds, BuildingKind::ArcheryRange, archer_kind);

        let stable_kind = if strategy == AiStrategy::ChariotRush
            && player.age >= Age::Bronze
            && player.has_tech(TechId::Wheel)
        {
            UnitKind::Chariot
        } else if player.age >= Age::Iron && player.food >= 170 && player.gold >= 40 {
            UnitKind::WarElephant
        } else if strategy == AiStrategy::CavalryRaid
            && player.age >= Age::Bronze
            && player.gold >= 60
            && world.turn.is_multiple_of(3)
            && world.unit_enabled(civ, UnitKind::CamelRider)
        {
            UnitKind::CamelRider
        } else if player.age >= Age::Bronze && player.gold >= 80 {
            UnitKind::Cavalry
        } else if player.age >= Age::Bronze && player.has_tech(TechId::Wheel) {
            UnitKind::Chariot
        } else {
            UnitKind::Scout
        };
        try_train(cmds, BuildingKind::Stable, stable_kind);

        if profile.builds_advanced_military {
            try_train(cmds, BuildingKind::Academy, UnitKind::Hoplite);
            let siege_kind = if world.turn.is_multiple_of(2) {
                UnitKind::Catapult
            } else {
                UnitKind::Ballista
            };
            try_train(cmds, BuildingKind::SiegeWorkshop, siege_kind);
            let priest_count = world
                .units
                .values()
                .filter(|u| u.owner == ai_player && u.kind == UnitKind::Priest)
                .count();
            if priest_count < 2 {
                try_train(cmds, BuildingKind::Temple, UnitKind::Priest);
            }
        }

        // Train fishing, warships & Catapult Triremes at Dock
        let boat_kind = if player.has_tech(TechId::CatapultTriremeUpgrade)
            && player.gold >= 75
            && world.turn.is_multiple_of(3)
        {
            UnitKind::CatapultTrireme
        } else if player.has_tech(TechId::TriremeUpgrade) {
            UnitKind::Trireme
        } else if player.age >= Age::Tool {
            UnitKind::WarGalley
        } else {
            UnitKind::FishingBoat
        };
        try_train(cmds, BuildingKind::Dock, boat_kind);
    }
}
