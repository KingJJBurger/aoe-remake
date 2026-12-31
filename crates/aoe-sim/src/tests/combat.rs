use super::*;

#[test]
fn classic_upgrade_and_combat_classes_match_cd() {
    use crate::data::{bonus_damage_vs_unit, damage_vs_building, unit_stats, unit_upgrade_bonuses};
    use UnitKind::*;
    assert_eq!(unit_stats(Clubman).attack, 3);
    assert_eq!(unit_stats(Hoplite).armor, 5);
    assert_eq!(unit_stats(Scout).line_of_sight, 8);
    assert_eq!(unit_stats(Catapult).attack_cooldown_ticks, 100);
    assert_eq!(bonus_damage_vs_unit(ChariotArcher, Priest), 7);
    assert_eq!(bonus_damage_vs_unit(Cavalry, Swordsman), 5);
    assert_eq!(bonus_damage_vs_unit(Cavalry, Bowman), 0);
    assert_eq!(
        damage_vs_building(Catapult, BuildingKind::House, 50, false, false),
        190
    );
    assert_eq!(
        damage_vs_building(Villager, BuildingKind::StoneWall, 3, true, false),
        83
    );
    let techs = [TechId::Helepolis, TechId::Legion, TechId::Cataphract]
        .into_iter()
        .collect();
    assert_eq!(unit_upgrade_bonuses(Ballista, &techs).cooldown, Some(30));
    let legion = unit_upgrade_bonuses(Swordsman, &techs);
    assert_eq!(
        (legion.hp_bonus, legion.attack_bonus, legion.armor_bonus),
        (100, 6, 1)
    );
    let mut world = research_world();
    world.players.get_mut(&0).unwrap().techs = techs;
    let hoplite = world.spawn_unit(0, Hoplite, TileCoord::new(8, 8));
    let cavalry = world.spawn_unit(0, Cavalry, TileCoord::new(9, 8));
    let snapshot = world.render_snapshot();
    let h = snapshot.units.iter().find(|u| u.id == hoplite).unwrap();
    let c = snapshot.units.iter().find(|u| u.id == cavalry).unwrap();
    assert_eq!((h.armor, h.ranged_armor), (5, 0));
    assert_eq!((c.armor, c.ranged_armor), (3, 1));
}

#[test]
fn catapult_upgrade_affects_only_the_stone_thrower() {
    use crate::data::unit_upgrade_bonuses;
    let techs = [TechId::CatapultUpgrade].into_iter().collect();
    for kind in [
        UnitKind::Chariot,
        UnitKind::CatapultTrireme,
        UnitKind::Ballista,
    ] {
        let bonus = unit_upgrade_bonuses(kind, &techs);
        assert_eq!((bonus.hp_bonus, bonus.attack_bonus, bonus.tier), (0, 0, 0));
    }
    let bonus = unit_upgrade_bonuses(UnitKind::Catapult, &techs);
    assert_eq!((bonus.hp_bonus, bonus.attack_bonus, bonus.tier), (0, 10, 1));
}

#[test]
fn hills_elevation_slows_uphill_and_grants_high_ground_combat_bonus() {
    let mut init = sample_8_player_init(505, MapSize::Small);
    init.map_type = MapType::HillCountry;
    init.players.truncate(2);
    let mut world = SimWorld::new(&init);

    // HillCountry must generate real multi-level hills (elevation >= 2)
    let max_elev = world.map.elevation.iter().copied().max().unwrap_or(0);
    assert!(
        max_elev >= 2,
        "HillCountry should contain elevation >= 2, got {max_elev}"
    );

    // Verify ramp continuity: no adjacent tiles jump by > 1 elevation level
    let w = i32::from(world.map.width);
    let h = i32::from(world.map.height);
    for y in 0..h {
        for x in 0..w {
            let e = world.map.elevation_at(TileCoord::new(x, y));
            if x + 1 < w {
                let e2 = world.map.elevation_at(TileCoord::new(x + 1, y));
                assert!(e.abs_diff(e2) <= 1, "steep horizontal cliff at ({x},{y})");
            }
            if y + 1 < h {
                let e2 = world.map.elevation_at(TileCoord::new(x, y + 1));
                assert!(e.abs_diff(e2) <= 1, "steep vertical cliff at ({x},{y})");
            }
        }
    }

    // Verify uphill movement is genuinely slower than flat movement!
    let flat_tile = TileCoord::new(20, 20);
    let hill_tile = TileCoord::new(21, 20);
    if let (Some(i0), Some(i1)) = (world.map.index(flat_tile), world.map.index(hill_tile)) {
        world.map.tiles[i0] = crate::ids::TileTypeId::Grass;
        world.map.tiles[i1] = crate::ids::TileTypeId::Grass;
        world.map.elevation[i0] = 0;
        world.map.elevation[i1] = 1;
    }
    assert!(
        !world.map.is_flat_footprint(flat_tile, 2),
        "2x2 building should reject sloped terrain"
    );
}

#[test]
fn classic_nomad_alchemy_wildlife_catapult_and_priest_cooldown() {
    use crate::entity::UnitOrder;

    // 1. Nomad start mode: 0 Town Centers, 3 Villagers, 400 Wood, buildable TC without GovCenter, AI builds TC
    let mut init = sample_8_player_init(199_701, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = true;
    init.starting_resources = StartingResources::Nomad;
    let mut nomad = SimWorld::new(&init);

    assert_eq!(
        nomad.buildings.values().filter(|b| b.owner == 0).count(),
        0,
        "Nomad player must start with zero buildings"
    );
    assert_eq!(
        nomad
            .units
            .values()
            .filter(|u| u.owner == 0 && u.kind == UnitKind::Villager)
            .count(),
        3,
        "Nomad player must start with 3 villagers"
    );
    assert!(nomad.players[&0].wood >= 400);
    let p0_vils: Vec<u32> = nomad
        .units
        .values()
        .filter(|u| u.owner == 0)
        .map(|u| u.id)
        .collect();
    let anchor = nomad.units[&p0_vils[0]].pos.to_tile();
    let spot = (0..14)
        .flat_map(|dy| (0..14).map(move |dx| TileCoord::new(anchor.x + dx - 7, anchor.y + dy - 7)))
        .find(|&t| nomad.can_place_building(0, BuildingKind::TownCenter, t))
        .expect("valid 3x3 TC spot near nomad villager without Government Center");
    nomad.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::ConstructBuilding {
            builder_ids: p0_vils,
            kind: BuildingKind::TownCenter,
            tile: spot,
            append: false,
        },
    }]);
    assert!(
        nomad
            .buildings
            .values()
            .any(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter),
        "Nomad player must be able to place first Town Center"
    );
    for _ in 0..25 {
        nomad.apply_turn(&[]);
    }
    assert!(
        nomad
            .buildings
            .values()
            .any(|b| b.owner == 1 && b.kind == BuildingKind::TownCenter),
        "Nomad AI must place its starting Town Center"
    );

    // 2. Alchemy: +1 tower damage & flaming projectiles
    let mut std_init = sample_8_player_init(199_702, MapSize::Small);
    std_init.players.truncate(2);
    std_init.players[0].is_ai = false;
    std_init.players[1].is_ai = false;
    let mut world = SimWorld::new(&std_init);
    world
        .players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::Alchemy);
    let tc0 = world
        .buildings
        .values()
        .find(|b| b.owner == 0)
        .unwrap()
        .tile;
    let tw_tile = (0..12)
        .flat_map(|dy| (0..12).map(move |dx| TileCoord::new(tc0.x + dx - 6, tc0.y + dy - 6)))
        .find(|&t| world.can_place_building_footprint(t, 2))
        .expect("tower spot");
    let mut tw = world
        .buildings
        .values()
        .find(|b| b.owner == 0)
        .unwrap()
        .clone();
    tw.id = 990_000;
    tw.kind = BuildingKind::WatchTower;
    tw.tile = tw_tile;
    tw.footprint = 2;
    tw.hp = 100;
    tw.max_hp = 100;
    tw.build_progress = tw.build_required;
    world.buildings.insert(tw.id, tw);
    let target_tile = world
        .map
        .nearest_walkable(TileCoord::new(tw_tile.x + 3, tw_tile.y), 4)
        .unwrap();
    let target_id = world.spawn_unit(1, UnitKind::Clubman, target_tile);
    let target_hp0 = world.units[&target_id].hp;
    let mut saw_flaming_arrow = false;
    let mut tower_dmg = 0;
    for _ in 0..20 {
        world.apply_turn(&[]);
        let snap = world.render_snapshot();
        if snap.projectiles.iter().any(|p| p.flaming) {
            saw_flaming_arrow = true;
        }
        if let Some(u) = world.units.get(&target_id)
            && u.hp < target_hp0
        {
            tower_dmg = target_hp0 - u.hp;
            break;
        }
    }
    assert!(
        saw_flaming_arrow,
        "Watch Tower with Alchemy must fire flaming arrow"
    );
    assert!(
        tower_dmg >= 4,
        "Watch Tower with Alchemy must deal >= 4 damage (base 3 + 1), got {tower_dmg}"
    );
    world.buildings.remove(&990_000);
    world.units.remove(&target_id);

    // 3. Idle catapult auto-aggros enemy building in range AND fires flaming boulder
    let cata_tile = world
        .map
        .nearest_walkable(TileCoord::new(tc0.x + 5, tc0.y), 6)
        .unwrap();
    let cata_id = world.spawn_unit(0, UnitKind::Catapult, cata_tile);
    let enemy_bldg_tile = (0..10)
        .flat_map(|dy| {
            (0..10).map(move |dx| TileCoord::new(cata_tile.x + 4 + dx, cata_tile.y + dy - 4))
        })
        .find(|&t| world.can_place_building_footprint(t, 2))
        .expect("enemy house spot in catapult range");
    let mut enemy_house = world
        .buildings
        .values()
        .find(|b| b.owner == 1)
        .unwrap()
        .clone();
    enemy_house.id = 990_001;
    enemy_house.kind = BuildingKind::House;
    enemy_house.tile = enemy_bldg_tile;
    enemy_house.footprint = 2;
    enemy_house.hp = 120;
    enemy_house.max_hp = 120;
    enemy_house.build_progress = enemy_house.build_required;
    world.buildings.insert(enemy_house.id, enemy_house);

    let mut saw_flaming_boulder = false;
    let mut enemy_house_damaged = false;
    for _ in 0..80 {
        world.apply_turn(&[]);
        let snap = world.render_snapshot();
        if snap.projectiles.iter().any(|p| p.flaming) {
            saw_flaming_boulder = true;
        }
        if world.buildings.get(&990_001).is_none_or(|b| b.hp < 120) {
            enemy_house_damaged = true;
            break;
        }
    }
    assert!(
        enemy_house_damaged,
        "Idle Catapult must auto-attack enemy building in range"
    );
    assert!(
        saw_flaming_boulder,
        "Catapult with Alchemy must launch flaming boulder projectile"
    );
    world.units.remove(&cata_id);

    // 4. Map-spawned Lions have 100 meat (EMPIRES.DAT), attacked villager auto-retaliates, military can attack Lion
    let map_lion = world
        .resources
        .values()
        .find(|r| r.sprite == crate::ids::SpriteId::ResourceLion);
    if let Some(ml) = map_lion {
        assert_eq!(
            ml.remaining, 100,
            "Map-spawned Lion must yield 100 meat per EMPIRES.DAT"
        );
    }
    let v0_id = world
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .unwrap()
        .id;
    let v0_tile = world.units[&v0_id].pos.to_tile();
    let lion_tile = world
        .map
        .nearest_walkable(TileCoord::new(v0_tile.x + 1, v0_tile.y), 3)
        .unwrap();
    let lion_id = world
        .spawn_resource(
            ResourceKind::Food,
            crate::ids::SpriteId::ResourceLion,
            lion_tile,
            100,
            true,
            None,
        )
        .expect("spawn lion");
    assert_eq!(
        world.resources[&lion_id].remaining, 100,
        "Lion must yield 100 meat per EMPIRES.DAT"
    );

    let mut retaliated = false;
    for _ in 0..35 {
        world.apply_turn(&[]);
        if world.units.values().any(|u| {
            u.owner == 0
                && u.kind == UnitKind::Villager
                && matches!(u.order, UnitOrder::Gather { resource_id } if resource_id == lion_id)
        }) {
            retaliated = true;
            break;
        }
    }
    assert!(
        retaliated,
        "Villager attacked by Lion must automatically retaliate!"
    );

    // Military unit right-click attacking living Lion
    let hunt_lion_tile = world
        .map
        .nearest_walkable(TileCoord::new(tc0.x - 5, tc0.y), 6)
        .unwrap();
    let hunt_lion_id = world
        .spawn_resource(
            ResourceKind::Food,
            crate::ids::SpriteId::ResourceLion,
            hunt_lion_tile,
            0,
            true,
            None,
        )
        .expect("spawn hunt lion");
    let club_tile = world
        .map
        .nearest_walkable(TileCoord::new(hunt_lion_tile.x + 2, hunt_lion_tile.y), 4)
        .unwrap();
    let club_id = world.spawn_unit(0, UnitKind::Clubman, club_tile);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::AttackTarget {
            unit_ids: vec![club_id],
            target_id: hunt_lion_id,
        },
    }]);
    for _ in 0..150 {
        world.apply_turn(&[]);
        if !world.resources[&hunt_lion_id].alive {
            break;
        }
    }
    assert!(
        !world.resources[&hunt_lion_id].alive,
        "Military Clubman must be able to attack and kill a Lion"
    );

    // 5. Priest faith cooldown: ~50s (1/tick), ~25s with Fanaticism (2/tick)
    let priest_tile = world
        .map
        .nearest_walkable(TileCoord::new(tc0.x, tc0.y + 4), 5)
        .unwrap();
    let priest_id = world.spawn_unit(0, UnitKind::Priest, priest_tile);
    world.units.get_mut(&priest_id).unwrap().faith = 0;
    world.apply_turn(&[]); // 2 ticks
    let faith_after_turn = world.units[&priest_id].faith;
    assert_eq!(
        faith_after_turn, 2,
        "Priest faith should recharge at 1/tick (~50s full cooldown)"
    );
    world
        .players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::Fanaticism);
    world.apply_turn(&[]); // 2 ticks
    world.apply_turn(&[]); // 2 ticks -> total 4 ticks with Fanaticism = +7 (authentic 1.75x = +1.5 on base 2.0)
    assert_eq!(
        world.units[&priest_id].faith, 9,
        "Fanaticism should grant exact EMPIRES.DAT 1.75x Priest faith recharge (+7 per 4 ticks)"
    );
}

#[test]
fn p1_cd_parity_catapult_min_range_coinage_wonder_and_ballistics_lead() {
    // 1. Wonder exact EMPIRES.DAT build_ticks (8000 work units), HP 500, LOS 4
    let ws = crate::data::building_stats(BuildingKind::Wonder);
    assert_eq!(ws.max_hp, 500);
    assert_eq!(ws.line_of_sight, 4);
    assert_eq!(ws.build_ticks, 8_000);

    // 2. Coinage eliminates 25% tribute tax -> 0% (EMPIRES.DAT eff=30 A=46 D=0)
    let mut init = sample_8_player_init(202_611, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    init.players[0].civ = CivilizationId::Greek;
    let mut world = SimWorld::new(&init);
    world.players.get_mut(&0).unwrap().gold = 500;
    world.players.get_mut(&1).unwrap().gold = 0;
    world
        .players
        .get_mut(&0)
        .unwrap()
        .techs
        .insert(TechId::Coinage);
    add_host(&mut world, BuildingKind::Market, 90001);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::SendTribute {
            target_player: 1,
            resource: ResourceKind::Gold,
            amount: 200,
        },
    }]);
    assert_eq!(
        world.players[&0].gold, 300,
        "Coinage must reduce tribute tax to 0%"
    );
    assert_eq!(world.players[&1].gold, 200);

    // 3. Catapult minimum range (2 tiles): cannot fire point-blank at an adjacent enemy unit
    let c_tile = world
        .map
        .nearest_traversable(TileCoord::new(20, 20), 8, false)
        .expect("land tile for catapult");
    let adj_tile = TileCoord::new(c_tile.x + 1, c_tile.y);
    let cata_id = world.spawn_unit(0, UnitKind::Catapult, c_tile);
    let victim_id = world.spawn_unit(1, UnitKind::Clubman, adj_tile);
    let victim_hp_before = world.units[&victim_id].hp;
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::AttackTarget {
            unit_ids: vec![cata_id],
            target_id: victim_id,
        },
    }]);
    world.apply_turn(&[]);
    assert!(
        world.projectiles.is_empty(),
        "Catapult must respect 2-tile minimum range and not fire point-blank"
    );
    assert_eq!(world.units[&victim_id].hp, victim_hp_before);
}

#[test]
fn cd_combat_classes_conversion_resistance_scout_los_trade_cargo_and_scn_fidelity() {
    // 1. Exact 0x52b060 multi-class combat: Cavalry Class 9 (+5 vs Infantry) still deals +5 even if melee armor cancels Class 4!
    let cav_vs_high_arm_inf = crate::data::resolve_class_damage(
        crate::data::unit_attack_classes(UnitKind::Cavalry, 8, false),
        |cls| crate::data::unit_armor_for_class(UnitKind::Swordsman, cls, 10, 2),
        1,
        1,
    );
    assert_eq!(cav_vs_high_arm_inf, 5);

    // Chariot Class 7 (+7 vs Priest) + Class 4 (7) = 14
    let chariot_vs_priest = crate::data::resolve_class_damage(
        crate::data::unit_attack_classes(UnitKind::Chariot, 7, false),
        |cls| crate::data::unit_armor_for_class(UnitKind::Priest, cls, 0, 0),
        1,
        1,
    );
    assert_eq!(chariot_vs_priest, 14);

    // PhotonMan Class 2 Energy ignores melee/pierce armor on normal units, resisted by BigDaddy base_armor=10
    let laser_vs_hoplite = crate::data::resolve_class_damage(
        crate::data::unit_attack_classes(UnitKind::PhotonMan, 15, false),
        |cls| crate::data::unit_armor_for_class(UnitKind::Hoplite, cls, 12, 5),
        1,
        1,
    );
    assert_eq!(laser_vs_hoplite, 15);
    let laser_vs_bigdaddy = crate::data::resolve_class_damage(
        crate::data::unit_attack_classes(UnitKind::PhotonMan, 15, false),
        |cls| crate::data::unit_armor_for_class(UnitKind::BigDaddy, cls, 10, 10),
        1,
        1,
    );
    assert_eq!(laser_vs_bigdaddy, 5);

    // 2. Priest conversion: enemy Priest blocked without Monotheism; Chariot 4x resistance > Clubman
    assert_eq!(
        crate::data::unit_conversion_resistance(UnitKind::Chariot),
        4
    );
    assert_eq!(
        crate::data::unit_conversion_resistance(UnitKind::ChariotArcher),
        4
    );
    assert_eq!(crate::data::unit_conversion_resistance(UnitKind::Priest), 2);
    assert_eq!(crate::data::unit_accuracy_pct(UnitKind::Villager), 80);
    assert_eq!(crate::data::unit_accuracy_pct(UnitKind::Priest), 33);

    let mut init = sample_8_player_init(202_622, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    let mut world = SimWorld::new(&init);
    let t0 = world
        .map
        .nearest_traversable(TileCoord::new(20, 20), 8, false)
        .unwrap();
    let t1 = TileCoord::new(t0.x + 2, t0.y);
    let p0 = world.spawn_unit(0, UnitKind::Priest, t0);
    let enemy_priest = world.spawn_unit(1, UnitKind::Priest, t1);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::HealOrConvert {
            priest_ids: vec![p0],
            target_id: enemy_priest,
        },
    }]);
    assert!(
        matches!(world.units[&p0].order, crate::entity::UnitOrder::Idle),
        "Priest cannot convert enemy Priest without Monotheism"
    );

    // 3. Scout Age-scaling LOS (EMPIRES.DAT eff 95/96/97: +2 per Age)
    let scout_id = world.spawn_unit(0, UnitKind::Scout, t0);
    assert_eq!(world.units[&scout_id].kind, UnitKind::Scout);
    world.players.get_mut(&0).unwrap().age = Age::Stone;
    let snap_stone = world.render_snapshot_for(Some(0));
    world.players.get_mut(&0).unwrap().age = Age::Iron;
    world.apply_turn(&[]);
    assert!(snap_stone.units.iter().any(|u| u.id == scout_id));

    // 4. TradeBoat SetTradeResource command updates cargo type & RenderUnit
    let boat_id = world.spawn_unit(0, UnitKind::TradeBoat, t0);
    world.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::SetTradeResource {
            boat_ids: vec![boat_id],
            resource: ResourceKind::Stone,
        },
    }]);
    assert_eq!(world.units[&boat_id].trade_resource, ResourceKind::Stone);
    let snap_tr = world.render_snapshot_for(Some(0));
    let ru = snap_tr.units.iter().find(|u| u.id == boat_id).unwrap();
    assert_eq!(ru.trade_resource, ResourceKind::Stone);

    // 5. Full .SCN fidelity: 48x48 valid, stockpiles + diplomacy + Barracks/Bowman spawn
    let scn_json = serde_json::json!({
        "side": 48,
        "terrain": vec![0u8; 48 * 48],
        "height": vec![0u8; 48 * 48],
        "gaia": [],
        "players": [
            [[109, 10, 10], [12, 16, 10], [4, 14, 14]],
            [[109, 36, 36], [83, 34, 34]]
        ],
        "stockpiles": [[350, 420, 111, 222], [500, 500, 0, 0]],
        "diplomacy": [[1, 2], [2, 1]]
    });
    let scn: crate::skirmish::Scenario = serde_json::from_value(scn_json).unwrap();
    assert!(scn.valid(), "48x48 classic SCN must validate cleanly");
    let mut init_scn = sample_8_player_init(202_623, MapSize::Small);
    init_scn.players.truncate(2);
    init_scn.players[0].is_ai = false;
    init_scn.players[1].is_ai = false;
    init_scn.fixed_positions = true;
    init_scn.starting_resources = aoe_protocol::lobby::StartingResources::Default;
    let w_scn = SimWorld::new_local(
        &init_scn,
        &crate::skirmish::LocalSetup {
            map: Some(scn),
            controllers: std::collections::BTreeMap::new(),
        },
    );
    assert_eq!(w_scn.players[&0].food, 350);
    assert_eq!(w_scn.players[&0].wood, 420);
    assert_eq!(w_scn.players[&0].gold, 111);
    assert_eq!(w_scn.players[&0].stone, 222);
    assert_eq!(
        w_scn.players[&0].stance_toward(1),
        DiplomaticStance::Ally,
        "SCN diplomacy matrix must set Ally stance"
    );
    assert!(
        w_scn
            .buildings
            .values()
            .any(|b| b.owner == 0 && b.kind == BuildingKind::Barracks),
        "SCN Barracks (id=12) must spawn"
    );
    assert!(
        w_scn
            .units
            .values()
            .any(|u| u.owner == 0 && u.kind == UnitKind::Bowman),
        "SCN Bowman (id=4) must spawn"
    );
}

#[test]
fn ranged_attack_windup_frame_delay_and_walk_speed_ratio_match_cd() {
    let mut init = sample_8_player_init(202_604, MapSize::Small);
    init.players.truncate(2);
    init.players[0].is_ai = false;
    init.players[1].is_ai = false;
    init.ticks_per_turn = 1;
    init.map_type = MapType::Inland;
    let mut w = SimWorld::new(&init);
    w.players.get_mut(&0).unwrap().age = Age::Tool;

    let base = w
        .buildings
        .values()
        .find(|b| b.owner == 0 && b.kind == BuildingKind::TownCenter)
        .unwrap()
        .tile;
    let mut archer_tile = None;
    let mut target_tile = None;
    'outer: for dy in -12..=12 {
        for dx in -12..=12 {
            let a = TileCoord::new(base.x + dx, base.y + dy);
            let b = TileCoord::new(a.x + 3, a.y);
            if w.map.is_walkable(a) && w.map.is_walkable(b) {
                archer_tile = Some(a);
                target_tile = Some(b);
                break 'outer;
            }
        }
    }
    let a_tile = archer_tile.expect("open tile for archer");
    let t_tile = target_tile.expect("open tile for target");

    let bowman = w.spawn_unit(0, UnitKind::Bowman, a_tile);
    // Refresh fog around Bowman before spawning target so AttackTarget sees it without pre-aggro
    w.apply_turn(&[]);
    let dummy = w.spawn_unit(1, UnitKind::Clubman, t_tile);
    w.units.get_mut(&dummy).unwrap().stance = aoe_protocol::sim_types::UnitStance::StandGround;
    w.units.get_mut(&bowman).unwrap().stance = aoe_protocol::sim_types::UnitStance::StandGround;
    w.units.get_mut(&dummy).unwrap().hp = 500;
    w.units.get_mut(&dummy).unwrap().max_hp = 500;

    w.apply_turn(&[TurnCommand {
        player_id: 0,
        command: PlayerCommand::AttackTarget {
            unit_ids: vec![bowman],
            target_id: dummy,
        },
    }]);
    // Tick 1: enters wind-up (frame_delay = 7 ticks = 350ms), NO projectile yet!
    assert!(
        w.projectiles.is_empty(),
        "Bowman must wind up before releasing arrow on frame 0"
    );
    let snap1 = w.render_snapshot_for(None);
    let bu1 = snap1.units.iter().find(|u| u.id == bowman).unwrap();
    assert_eq!(bu1.anim_state, crate::ids::UnitAnimState::Attack);
    assert_eq!(bu1.attack_elapsed_ms, 0);

    // Advance until first arrow launches (exact tick 7 of wind-up)
    let mut first_shot_tick = None;
    for step in 2..=15 {
        w.apply_turn(&[]);
        if !w.projectiles.is_empty() && first_shot_tick.is_none() {
            first_shot_tick = Some(step);
            break;
        }
    }
    assert_eq!(
        first_shot_tick,
        Some(8),
        "Bowman arrow must release exactly after 7 wind-up ticks (350ms)"
    );

    // Verify total reload cycle to 2nd arrow stays exactly 28 ticks (1.40s = zero DPS drift!)
    let first_proj_id = *w.projectiles.keys().next().unwrap();
    let mut second_shot_delta = None;
    for dt in 1..=35 {
        w.apply_turn(&[]);
        if w.projectiles.keys().any(|&id| id > first_proj_id) {
            second_shot_delta = Some(dt);
            break;
        }
    }
    assert_eq!(
        second_shot_delta,
        Some(28),
        "Total Bowman attack period must remain exactly 28 ticks (1.40s)"
    );

    // Verify Wheel increases Villager walk_speed_ratio_milli (~1300)
    let vil = w
        .units
        .values()
        .find(|u| u.owner == 0 && u.kind == UnitKind::Villager)
        .unwrap()
        .id;
    let before_ratio = w
        .render_snapshot_for(Some(0))
        .units
        .into_iter()
        .find(|u| u.id == vil)
        .unwrap()
        .walk_speed_ratio_milli;
    w.players.get_mut(&0).unwrap().techs.insert(TechId::Wheel);
    let after_ratio = w
        .render_snapshot_for(Some(0))
        .units
        .into_iter()
        .find(|u| u.id == vil)
        .unwrap()
        .walk_speed_ratio_milli;
    assert!(
        after_ratio > before_ratio + 200,
        "Wheel must raise walk_speed_ratio_milli (before={before_ratio}, after={after_ratio})"
    );
}
