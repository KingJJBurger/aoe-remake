use super::*;

#[test]
fn fog_of_war_and_reveal_map_modes_work() {
    let init = sample_8_player_init(42, MapSize::Medium);
    let world = SimWorld::new(&init);

    let snap_p0 = world.render_snapshot_for(Some(0));
    assert!(snap_p0.units.iter().all(|u| u.owner == 0));
    assert!(snap_p0.buildings.iter().all(|b| b.owner == 0));

    let tc = world
        .buildings
        .values()
        .find(|b| b.owner == 0)
        .expect("p0 tc");
    let p0_team = world.players[&0].team;
    assert_eq!(
        world.fog.visibility_at(p0_team, tc.center().to_tile()),
        FOG_VISIBLE
    );
    assert_eq!(
        world.fog.visibility_at(p0_team, TileCoord::new(0, 0)),
        FOG_UNEXPLORED
    );

    let mut init_exp = init.clone();
    init_exp.reveal_map = RevealMap::Explored;
    let world_exp = SimWorld::new(&init_exp);
    assert_eq!(
        world_exp.fog.visibility_at(p0_team, TileCoord::new(0, 0)),
        FOG_EXPLORED
    );

    let mut init_all = init;
    init_all.reveal_map = RevealMap::AllVisible;
    let world_all = SimWorld::new(&init_all);
    assert_eq!(
        world_all.fog.visibility_at(p0_team, TileCoord::new(0, 0)),
        FOG_VISIBLE
    );
}

#[test]
fn phase_p4_writing_shared_vision_under_attack_and_flares() {
    let mut init = sample_8_player_init(88_004, MapSize::Small);
    init.players.truncate(3);
    init.players[0].team = 1;
    init.players[1].team = 2;
    init.players[2].team = 3;
    init.reveal_map = RevealMap::Normal;
    let mut world = SimWorld::new(&init);

    // 1. Writing shared allied vision across different team numbers
    let p1_tc_tile = world
        .buildings
        .values()
        .find(|b| b.owner == 1 && b.kind == BuildingKind::TownCenter)
        .unwrap()
        .center()
        .to_tile();
    assert_eq!(
        world.fog.visibility_at(1, p1_tc_tile),
        0,
        "Player 0 should not see Player 1's TC before allying & Writing"
    );
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::SetDiplomacy {
                target_player: 1,
                stance: DiplomaticStance::Ally,
            },
        },
        TurnCommand {
            player_id: 1,
            command: PlayerCommand::SetDiplomacy {
                target_player: 0,
                stance: DiplomaticStance::Ally,
            },
        },
    ]);
    world
        .players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::Writing);
    world.apply_turn(&[]);
    assert_eq!(
        world.fog.visibility_at(1, p1_tc_tile),
        2,
        "Researching Writing must share allied vision live into Player 0's Fog of War!"
    );

    // 2. Signal Flare: visible to self & ally, hidden from enemy!
    let flare_tile = TileCoord::new(20, 20);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::SendFlare { tile: flare_tile },
    }]);
    let snap_p0 = world.render_snapshot_for(Some(0));
    let snap_p1 = world.render_snapshot_for(Some(1));
    let snap_p2 = world.render_snapshot_for(Some(2));
    assert_eq!(snap_p0.flares.len(), 1);
    assert_eq!(
        snap_p1.flares.len(),
        1,
        "Allied Player 1 must see Player 0's flare"
    );
    assert!(
        snap_p2.flares.is_empty(),
        "Enemy Player 2 must NOT see Player 0's flare"
    );
    assert!(
        snap_p0
            .events
            .iter()
            .any(|e| e.sound == crate::ids::SoundId::Flare),
        "Flare command must emit SoundId::Flare"
    );

    // 3. UnderAttack alarm emitted when enemy damages unit
    let v0_id = world.units.values().find(|u| u.owner == 0).unwrap().id;
    let v0_tile = world.units[&v0_id].pos.to_tile();
    let enemy_tile = world
        .map
        .nearest_walkable(TileCoord::new(v0_tile.x + 1, v0_tile.y), 4)
        .unwrap();
    let enemy_id = world.spawn_unit(2, UnitKind::Clubman, enemy_tile);
    world.apply_turn(&[TurnCommand {
        player_id: 2,
        command: PlayerCommand::AttackTarget {
            unit_ids: vec![enemy_id],
            target_id: v0_id,
        },
    }]);
    let mut saw_alarm = world
        .render_snapshot_for(Some(0))
        .events
        .iter()
        .any(|e| e.sound == crate::ids::SoundId::UnderAttack);
    for _ in 0..30 {
        if saw_alarm {
            break;
        }
        world.apply_turn(&[]);
        let s = world.render_snapshot_for(Some(0));
        if s.events
            .iter()
            .any(|e| e.sound == crate::ids::SoundId::UnderAttack)
        {
            saw_alarm = true;
            break;
        }
    }
    assert!(
        saw_alarm,
        "Enemy attack on player unit must emit SoundId::UnderAttack!"
    );
}

#[test]
fn dock_requires_water_footprint_and_crocodile_slower_than_villager() {
    let mut init = sample_8_player_init(55_123, MapSize::Small);
    init.map_type = MapType::Coastal;
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);

    // 1. Dock must NEVER be placeable on pure inland grass/dirt
    let tc0 = world
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .unwrap()
        .tile;
    assert!(
        !world
            .map
            .can_place_dock(TileCoord::new(tc0.x + 4, tc0.y), 2),
        "Dock must NOT be placeable on inland grass/dirt!"
    );

    // 2. Any valid Dock placement must have >= 2 navigable tiles AND hug the beach/shoreline (never floating 4/4 in open sea!)
    let mut found_dock: Option<TileCoord> = None;
    for y in 2..(i32::from(world.map.height) - 4) {
        for x in 2..(i32::from(world.map.width) - 4) {
            let cand = TileCoord::new(x, y);
            if world.map.can_place_dock(cand, 2) {
                let mut nav = 0;
                let mut sand = 0;
                for dy in 0..2 {
                    for dx in 0..2 {
                        let tt = world.map.tile_at(TileCoord::new(x + dx, y + dy)).unwrap();
                        assert!(
                            !matches!(
                                tt,
                                crate::ids::TileTypeId::Grass
                                    | crate::ids::TileTypeId::Dirt
                                    | crate::ids::TileTypeId::ForestFloor
                            ),
                            "Dock footprint must never sit on Grass/Dirt/ForestFloor!"
                        );
                        if tt.is_navigable() {
                            nav += 1;
                        } else if tt == crate::ids::TileTypeId::Sand {
                            sand += 1;
                        }
                    }
                }
                assert!(
                    nav >= 2,
                    "Dock must have at least 2 of 4 tiles in water/shallows!"
                );
                assert!(
                    sand >= 1,
                    "Dock on a sandy coast must sit flush on the beach rim (sand >= 1), not float out in open water!"
                );
                found_dock = Some(cand);
                break;
            }
        }
        if found_dock.is_some() {
            break;
        }
    }
    assert!(
        found_dock.is_some(),
        "Coastal map must still have valid shoreline Dock placements!"
    );

    // 3. Crocodile chase speed (0.50 tiles/s = 25 milli/tick) must be much slower than Villager (55 milli/tick)!
    let vil_speed = crate::data::unit_stats(UnitKind::Villager).speed_per_tick;
    assert_eq!(vil_speed.raw(), 55);
    let u0_id = world.units.values().find(|u| u.owner == 0).unwrap().id;
    let u0_tile = world.units[&u0_id].pos.to_tile();
    let croc_tile = world
        .map
        .nearest_walkable(TileCoord::new(u0_tile.x + 3, u0_tile.y), 6)
        .unwrap();
    let croc_id = world
        .spawn_resource(
            ResourceKind::Food,
            crate::ids::SpriteId::ResourceCrocodile,
            croc_tile,
            0,
            true,
            None,
        )
        .unwrap();
    let start_pos = world.resources[&croc_id].pos;
    world.apply_turn(&[]); // 2 ticks = max 50 milli movement (vs Villager 110 milli!)
    let moved = start_pos.distance(world.resources[&croc_id].pos);
    assert!(
        moved.raw() <= 60,
        "Crocodile moved {} milli in 2 ticks — must be <= 50 milli (0.50 tiles/s, slower than Villager!)",
        moved.raw()
    );
}

#[test]
fn shallows_ford_traversable_by_land_and_naval_units() {
    use crate::ids::TileTypeId;
    use aoe_protocol::lobby::MapGeneratorStyle;

    // 1. Both Original1997 and ModernNoise generators must produce Shallows fords on Rivers & Narrows
    for style in [
        MapGeneratorStyle::Original1997,
        MapGeneratorStyle::ModernNoise,
    ] {
        for mtype in [MapType::Rivers, MapType::Narrows] {
            let mut init = sample_8_player_init(1997, MapSize::Small);
            init.map_generator = style;
            init.map_type = mtype;
            init.players.truncate(2);
            let world = SimWorld::new(&init);
            assert!(
                world.map.tiles.contains(&TileTypeId::Shallows),
                "{style:?} {mtype:?} must contain Shallows fords!"
            );
        }
    }

    // 2. Both land units (Villager) and naval vessels (WarGalley) can walk/sail onto Shallows!
    assert!(TileTypeId::Shallows.is_walkable());
    assert!(TileTypeId::Shallows.is_navigable());

    let mut init = sample_8_player_init(1997, MapSize::Small);
    init.map_generator = MapGeneratorStyle::Original1997;
    init.map_type = MapType::Rivers;
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);
    let ford_tile = (0..world.map.height)
        .flat_map(|y| (0..world.map.width).map(move |x| TileCoord::new(i32::from(x), i32::from(y))))
        .find(|&t| {
            world.map.tile_at(t) == Some(TileTypeId::Shallows)
                && world.map.tile_at(TileCoord::new(t.x + 1, t.y)) == Some(TileTypeId::Shallows)
        })
        .expect("Rivers map must have adjacent Shallows tiles");

    let vil_id = world.spawn_unit(0, UnitKind::Villager, ford_tile);
    let ship_id = world.spawn_unit(
        0,
        UnitKind::WarGalley,
        TileCoord::new(ford_tile.x + 1, ford_tile.y),
    );
    let target_v = TileCoord::new(ford_tile.x + 1, ford_tile.y);
    let target_s = ford_tile;
    let v_before = world.units[&vil_id].pos;
    let s_before = world.units[&ship_id].pos;
    world.apply_turn(&[
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::MoveUnits {
                unit_ids: vec![vil_id],
                target: target_v,
            },
        },
        TurnCommand {
            player_id: 0,
            command: PlayerCommand::MoveUnits {
                unit_ids: vec![ship_id],
                target: target_s,
            },
        },
    ]);
    for _ in 0..8 {
        world.apply_turn(&[]);
    }
    assert!(
        world.units[&vil_id].pos != v_before,
        "Land unit (Villager) must move across Shallows ford!"
    );
    assert!(
        world.units[&ship_id].pos != s_before,
        "Naval unit (WarGalley) must sail across Shallows ford!"
    );
}

#[test]
fn explored_fog_remembers_only_scouted_buildings_and_bigdaddy_matches_cd() {
    // 1. Authentic EMPIRES.DAT BigDaddy (Winsett's_Z) stats
    let bd = crate::data::unit_stats(UnitKind::BigDaddy);
    assert_eq!(bd.max_hp, 500);
    assert_eq!(bd.attack, 300);
    assert_eq!(bd.armor, 10);
    assert_eq!(bd.attack_cooldown_ticks, 60);
    assert_eq!(bd.range.raw(), 15_000);

    // 2. Explored map: enemy buildings are NOT visible until actually scouted (`vis == 2`),
    //    and remain frozen at their last-seen state once the scout leaves!
    let mut init = sample_8_player_init(199_777, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    init.reveal_map = RevealMap::Explored;
    let mut world = SimWorld::new(&init);

    let snap0 = world.render_snapshot_for(Some(0));
    assert!(
        !snap0.buildings.iter().any(|b| b.owner == 1),
        "Explored map must NOT reveal unscouted enemy buildings!"
    );

    // Scout moves right next to enemy TC -> now P0 sees and remembers it
    let enemy_tc_id = world.buildings.values().find(|b| b.owner == 1).unwrap().id;
    let enemy_tc_tile = world.buildings[&enemy_tc_id].tile;
    let scout_tile = world
        .map
        .nearest_walkable(TileCoord::new(enemy_tc_tile.x + 3, enemy_tc_tile.y), 6)
        .unwrap();
    let scout_id = world.spawn_unit(0, UnitKind::Scout, scout_tile);
    world.apply_turn(&[]);
    let snap1 = world.render_snapshot_for(Some(0));
    assert!(
        snap1
            .buildings
            .iter()
            .any(|b| b.id == enemy_tc_id && b.hp == 600),
        "Scouted enemy building must appear in snapshot"
    );

    // Remove scout (leaves active vision) and damage enemy TC in fog -> P0 must still see frozen HP=600!
    world.units.remove(&scout_id);
    world.buildings.get_mut(&enemy_tc_id).unwrap().hp = 250;
    world.apply_turn(&[]);
    let snap2 = world.render_snapshot_for(Some(0));
    let mem_b = snap2
        .buildings
        .iter()
        .find(|b| b.id == enemy_tc_id)
        .expect("Previously scouted enemy building must stay visible in explored fog");
    assert_eq!(
        mem_b.hp, 600,
        "Unobserved damage in fog must NOT leak into remembered building"
    );

    // 3. Nomad mode (StartingAge::Nomad) scatters 3 villagers on open non-forest tiles
    let mut ninit = sample_8_player_init(199_788, MapSize::Small);
    ninit.players.truncate(2);
    ninit.starting_age = StartingAge::Nomad;
    ninit.starting_resources = StartingResources::Default;
    let nworld = SimWorld::new(&ninit);
    let p0_vils: Vec<_> = nworld.units.values().filter(|u| u.owner == 0).collect();
    assert_eq!(p0_vils.len(), 3);
    for v in &p0_vils {
        let t = v.pos.to_tile();
        assert!(
            nworld.map.is_walkable(t),
            "Nomad villager must spawn on walkable tile"
        );
        assert!(
            !nworld.resources.values().any(|r| r.tile == t),
            "Nomad villager must never spawn inside a tree/resource!"
        );
    }

    // 4. Granular RoR & Custom tech flags default to enabled, can be toggled independently, including the third shield upgrade
    let mut t_world = research_world();
    assert!(
        t_world.ror_techs && t_world.custom_techs,
        "Default ror_techs and custom_techs must be true"
    );
    t_world.players.get_mut(&0).unwrap().age = Age::Iron;
    t_world
        .players
        .get_mut(&0)
        .unwrap()
        .techs
        .extend([TechId::BronzeShield, TechId::IronShield]);
    add_host(&mut t_world, BuildingKind::Temple, 998_001);
    add_host(&mut t_world, BuildingKind::StoragePit, 998_002);
    assert_eq!(
        t_world.research_status(0, None, crate::research::Research::Tech(TechId::Medicine)),
        crate::research::ResearchStatus::Ready,
        "RoR Medicine must be Ready by default (ror_techs=true)"
    );
    assert_eq!(
        t_world.research_status(
            0,
            None,
            crate::research::Research::Tech(TechId::HuntingDogs)
        ),
        crate::research::ResearchStatus::Ready,
        "Custom HuntingDogs must be Ready by default (custom_techs=true)"
    );
    assert_eq!(
        t_world.research_status(
            0,
            None,
            crate::research::Research::Tech(TechId::TowerShield)
        ),
        crate::research::ResearchStatus::Ready,
        "Tower Shield follows Iron Shield when RoR is enabled"
    );
    // Disable RoR only -> Medicine unavailable, HuntingDogs stays Ready
    t_world.ror_techs = false;
    assert_eq!(
        t_world.research_status(0, None, crate::research::Research::Tech(TechId::Medicine)),
        crate::research::ResearchStatus::Unavailable,
        "RoR Medicine must be Unavailable when ror_techs=false"
    );
    assert_eq!(
        t_world.research_status(
            0,
            None,
            crate::research::Research::Tech(TechId::HuntingDogs)
        ),
        crate::research::ResearchStatus::Ready,
        "Custom HuntingDogs must remain Ready when only ror_techs=false"
    );
    // Disable Custom only -> HuntingDogs unavailable, Medicine Ready
    t_world.ror_techs = true;
    t_world.custom_techs = false;
    assert_eq!(
        t_world.research_status(0, None, crate::research::Research::Tech(TechId::Medicine)),
        crate::research::ResearchStatus::Ready,
        "RoR Medicine must be Ready when ror_techs=true"
    );
    assert_eq!(
        t_world.research_status(
            0,
            None,
            crate::research::Research::Tech(TechId::HuntingDogs)
        ),
        crate::research::ResearchStatus::Unavailable,
        "Custom HuntingDogs must be Unavailable when custom_techs=false"
    );
}

#[test]
fn building_placement_blocks_unexplored_and_actors_and_builders_stand_close() {
    let mut init = sample_8_player_init(202_601, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    let mut w = SimWorld::new(&init);
    w.players.get_mut(&0).unwrap().wood += 500;

    let tc = w
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .cloned()
        .expect("P0 TC");

    // 1. Unexplored black fog must reject building placement
    let unexplored_spot = (4..i32::from(w.map.width) - 4)
        .flat_map(|y| (4..i32::from(w.map.height) - 4).map(move |x| TileCoord::new(x, y)))
        .find(|&t| {
            w.can_place_building_footprint(t, 2)
                && !w.footprint_explored_by_player(0, t, 2)
                && !w.has_actor_in_footprint(t, 2)
        })
        .expect("flat unexplored 2x2 spot");
    assert!(
        !w.can_place_building(0, BuildingKind::House, unexplored_spot),
        "Must NOT allow placing a building in unexplored black fog"
    );

    // 2. Explored spot becomes temporarily blocked when a worker or wild animal stands on it
    let explored_spot = (-6..=6)
        .flat_map(|dy| (-6..=6).map(move |dx| TileCoord::new(tc.tile.x + dx, tc.tile.y + dy)))
        .find(|&t| w.can_place_building(0, BuildingKind::House, t))
        .expect("valid explored 2x2 spot near TC");

    let vil_id = w
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .map(|u| u.id)
        .expect("P0 villager");
    let saved_vil_pos = w.units[&vil_id].pos;

    // Place worker inside the planned footprint -> must block placement
    w.units.get_mut(&vil_id).unwrap().pos = FixedVec2::tile_center(explored_spot);
    assert!(
        !w.can_place_building(0, BuildingKind::House, explored_spot),
        "Worker standing on footprint must temporarily block placement"
    );
    // Move worker back out -> placement immediately allowed again
    w.units.get_mut(&vil_id).unwrap().pos = saved_vil_pos;
    assert!(
        w.can_place_building(0, BuildingKind::House, explored_spot),
        "Placement must become valid once worker leaves footprint"
    );

    // Place living wild animal (Gazelle) inside the footprint -> must block placement
    let animal_id = w
        .spawn_resource(
            ResourceKind::Food,
            crate::ids::SpriteId::ResourceGazelle,
            explored_spot,
            150,
            true,
            None,
        )
        .expect("spawn gazelle");
    assert!(
        !w.can_place_building(0, BuildingKind::House, explored_spot),
        "Wild animal on footprint must temporarily block placement"
    );
    // Move animal away -> placement valid again
    w.resources.remove(&animal_id);
    assert!(
        w.can_place_building(0, BuildingKind::House, explored_spot),
        "Placement must become valid once animal leaves footprint"
    );

    // 3. Builder must walk right up to the building's edge (<= 1.05 tiles) before hammering
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: vec![vil_id],
            kind: BuildingKind::House,
            tile: explored_spot,
            append: false,
        },
    }]);
    let mut saw_building = false;
    for _ in 0..200 {
        w.apply_turn(&[]);
        if let Some(u) = w.units.get(&vil_id)
            && u.anim_state == crate::ids::UnitAnimState::Build
        {
            let min_x = i64::from(explored_spot.x) * 1_000;
            let max_x = i64::from(explored_spot.x + 2) * 1_000;
            let min_y = i64::from(explored_spot.y) * 1_000;
            let max_y = i64::from(explored_spot.y + 2) * 1_000;
            let clamped = FixedVec2::new(
                Fixed::from_milli(u.pos.x.raw().clamp(min_x, max_x)),
                Fixed::from_milli(u.pos.y.raw().clamp(min_y, max_y)),
            );
            let edge_dist = u.pos.distance(clamped);
            assert!(
                edge_dist <= Fixed::from_milli(1_050),
                "Builder must stand close to building edge when building, got {} milli-tiles",
                edge_dist.raw()
            );
            saw_building = true;
            break;
        }
    }
    assert!(
        saw_building,
        "Builder must reach the house and start building"
    );
}

#[test]
fn clicking_unexplored_fog_resource_or_target_only_moves_never_gathers() {
    let mut init = sample_8_player_init(202_602, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    let mut w = SimWorld::new(&init);

    let vil_id = w
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .map(|u| u.id)
        .expect("P0 villager");

    // Find a tree completely inside unexplored black shroud for Player 0
    let hidden_tree_id = w
        .resources
        .values()
        .find(|r| {
            r.sprite == crate::ids::SpriteId::ResourceTree
                && w.fog.visibility_at(w.players[&0].team, r.tile) == 0
        })
        .map(|r| r.id)
        .expect("tree in unexplored black fog");

    // Issuing GatherResource onto an unexplored tree must downgrade to MoveTo (never auto-gather!)
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::GatherResource {
            unit_ids: vec![vil_id],
            resource_id: hidden_tree_id,
        },
    }]);
    assert!(
        matches!(
            w.units[&vil_id].order,
            crate::entity::UnitOrder::MoveTo { .. }
        ),
        "GatherResource targeting an unexplored fog tree must only MoveTo nearest point, got {:?}",
        w.units[&vil_id].order
    );
}

#[test]
fn unfinished_building_does_not_reveal_fog_until_complete_and_render_unit_has_stats() {
    let mut init = sample_8_player_init(202_603, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    let mut w = SimWorld::new(&init);
    w.players.get_mut(&0).unwrap().age = Age::Tool;
    w.players.get_mut(&0).unwrap().stone += 500;
    w.players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::WatchTower);

    // Reveal a single edge tile far from TC/villagers so a WatchTower foundation can be placed there,
    // while keeping tiles 5 tiles further out unexplored (fog == 0).
    let team0 = w.players[&0].team;
    let mut chosen: Option<(TileCoord, TileCoord)> = None;
    for y in 8..i32::from(w.map.height) - 8 {
        for x in 8..i32::from(w.map.width) - 8 {
            let t = TileCoord::new(x, y);
            let probe = TileCoord::new(x + 5, y);
            if w.can_place_building_footprint(t, 2)
                && !w.has_actor_in_footprint(t, 2)
                && w.fog.visibility_at(team0, t) == 0
                && w.fog.visibility_at(team0, probe) == 0
            {
                // Check no P0 unit/building is within 10 tiles
                let far =
                    w.units.values().filter(|u| u.owner == 0).all(|u| {
                        u.pos.distance(FixedVec2::tile_center(probe)) > Fixed::from_int(12)
                    }) && w.buildings.values().filter(|b| b.owner == 0).all(|b| {
                        b.center().distance(FixedVec2::tile_center(probe)) > Fixed::from_int(14)
                    });
                if far {
                    chosen = Some((t, probe));
                    break;
                }
            }
        }
        if chosen.is_some() {
            break;
        }
    }
    let (tower_tile, probe_tile) = chosen.expect("far unexplored spot for watch tower");

    // Spawn an UNFINISHED Watch Tower foundation directly and run a turn to refresh fog
    let bid = w.spawn_building(0, BuildingKind::WatchTower, tower_tile, false);
    w.apply_turn(&[]);
    assert_eq!(
        w.fog.visibility_at(team0, probe_tile),
        0,
        "Unfinished Watch Tower foundation must NOT reveal fog around it"
    );

    // Complete the Watch Tower and run a turn -> full LOS must now reveal probe_tile!
    let req = w.buildings[&bid].build_required;
    w.buildings.get_mut(&bid).unwrap().build_progress = req;
    w.apply_turn(&[]);
    assert_eq!(
        w.fog.visibility_at(team0, probe_tile),
        2,
        "Completed Watch Tower must immediately reveal its LOS circle"
    );

    // Also verify RenderUnit exposes combat stats (reload_ms, range_milli, speed_milli)
    let snap = w.render_snapshot_for(Some(0));
    let any_u = snap.units.first().expect("at least one unit in snapshot");
    assert!(any_u.max_hp > 0 && any_u.reload_ms > 0 && any_u.speed_milli > 0);
}

#[test]
fn dynamic_snapshot_opts_skip_static_entities_and_hash() {
    let mut init = sample_8_player_init(1997, MapSize::Small);
    init.players.truncate(2);
    let w = SimWorld::new(&init);

    let full = w.render_snapshot_for(Some(0));
    let dyn_only = w.render_snapshot_for_opts(Some(0), false, false);

    assert_ne!(full.state_hash, [0u8; 32]);
    assert_eq!(dyn_only.state_hash, [0u8; 32]);
    assert_eq!(dyn_only.cliffs, Vec::new());
    assert!(
        dyn_only.resources.iter().all(|r| r.is_huntable
            || matches!(
                r.sprite,
                crate::ids::SpriteId::ResourceWhale
                    | crate::ids::SpriteId::ResourceFish
                    | crate::ids::SpriteId::ResourceFarmPlot
            )),
        "Dynamic snapshot must exclude static trees/mines/berries"
    );
    assert_eq!(dyn_only.units.len(), full.units.len());
    assert_eq!(dyn_only.buildings.len(), full.buildings.len());
}

#[test]
fn dock_blocks_ships_allows_shallows_shore_and_supports_trade_and_fishing() {
    use crate::ids::TileTypeId;

    let mut init = sample_8_player_init(202_701, MapSize::Small);
    init.players.truncate(2);
    let mut w = SimWorld::new(&init);
    let width = usize::from(w.map.width);
    let height = usize::from(w.map.height);

    // Build a deterministic straight shoreline:
    // x < 12: Grass, x in 12..=13: Sand (Beach), x in 14..=17 (y < 20): Shallows,
    // x >= 14 (rest): Water. Clear all buildings/resources/units cleanly.
    w.buildings.clear();
    w.units.clear();
    w.resources.clear();
    w.map.blocked.fill(false);
    w.map.elevation.fill(0);
    for y in 0..height {
        for x in 0..width {
            w.map.tiles[y * width + x] = if x < 12 {
                TileTypeId::Grass
            } else if x <= 13 {
                TileTypeId::Sand
            } else if x <= 17 && y < 20 {
                TileTypeId::Shallows
            } else {
                TileTypeId::Water
            };
        }
    }
    // Keep both players alive
    w.spawn_building(0, BuildingKind::TownCenter, TileCoord::new(4, 10), true);
    w.spawn_building(1, BuildingKind::TownCenter, TileCoord::new(4, 30), true);

    // 1. Dock hugs the new Beach/Sand shoreline: 2x2 with x=13 (Sand) + x=14 (Water or Shallows) MUST succeed!
    let shallows_dock_tile = TileCoord::new(13, 12); // 2 Sand + 2 Shallows
    let water_dock_tile = TileCoord::new(13, 24); // 2 Sand + 2 Water
    let floating_dock_tile = TileCoord::new(14, 24); // 4 Water, 0 Sand (floating 1 tile out!)
    assert!(
        w.map.can_place_dock(shallows_dock_tile, 2),
        "Dock must be placeable on 2 Shallows + 2 Sand shoreline (like Fishing Boat bay)"
    );
    assert!(
        w.map.can_place_dock(water_dock_tile, 2),
        "Dock must be placeable on 2 Water + 2 Sand straight beach"
    );
    assert!(
        !w.map.can_place_dock(floating_dock_tile, 2),
        "Dock must NOT float 1 tile out in pure water (4/4 Water) away from sandy beach"
    );

    // 2. Spawn both Docks -> their 2x2 footprints must be blocked so ships cannot sail through them!
    let dock_a = w.spawn_building(0, BuildingKind::Dock, shallows_dock_tile, true);
    let dock_b = w.spawn_building(0, BuildingKind::Dock, water_dock_tile, true);
    for dy in 0..2 {
        for dx in 0..2 {
            assert!(
                !w.map.is_navigable(TileCoord::new(
                    water_dock_tile.x + dx,
                    water_dock_tile.y + dy
                )),
                "Dock footprint tile must block ship navigation"
            );
        }
    }

    // 3. A ship ordered from north of Dock B to south of Dock B must steer AROUND the Dock, never through it!
    let ship_id = w.spawn_unit(0, UnitKind::WarGalley, TileCoord::new(14, 22));
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::MoveUnits {
            unit_ids: vec![ship_id],
            target: TileCoord::new(14, 27),
        },
    }]);
    for _ in 0..60 {
        w.apply_turn(&[]);
        let t = w.units[&ship_id].pos.to_tile();
        let inside_dock = t.x >= water_dock_tile.x
            && t.x < water_dock_tile.x + 2
            && t.y >= water_dock_tile.y
            && t.y < water_dock_tile.y + 2;
        assert!(
            !inside_dock,
            "Ship sailed through blocked Dock footprint at {t:?}!"
        );
    }
    assert!(
        w.units[&ship_id].pos.to_tile().y >= 26,
        "Ship should successfully steer around Dock to reach south side (ended at {:?})",
        w.units[&ship_id].pos.to_tile()
    );

    // 4. Trade Boat trading between two blocked Docks delivers gold cleanly without getting stuck!
    w.players.get_mut(&0).unwrap().wood = 200;
    let gold_before = w.players[&0].gold;
    let trade_id = w.spawn_unit(0, UnitKind::TradeBoat, TileCoord::new(15, 13));
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::TradeWithDock {
            boat_ids: vec![trade_id],
            dock_id: dock_b,
        },
    }]);
    for _ in 0..220 {
        w.apply_turn(&[]);
        if w.players[&0].gold > gold_before {
            break;
        }
    }
    assert!(
        w.players[&0].gold > gold_before,
        "TradeBoat must complete round-trip between blocked Docks {dock_a} and {dock_b} and earn gold"
    );

    // 5. Demolishing a Dock unblocks its tiles again!
    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::DeleteEntities {
            entity_ids: vec![dock_b],
        },
    }]);
    assert!(
        w.map
            .is_navigable(TileCoord::new(water_dock_tile.x + 1, water_dock_tile.y)),
        "Demolished Dock water tiles must become navigable again"
    );
}
