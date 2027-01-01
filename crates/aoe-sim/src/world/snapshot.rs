use super::{
    ARTIFACT_VICTORY_TICKS, Age, AiDifficulty, BTreeMap, BTreeSet, Building, BuildingKind,
    CheatAuditEntry, CivilizationId, Deserialize, DiplomaticStance, EntityId, FOG_EXPLORED,
    FOG_VISIBLE, GameSpeed, MapGeneratorStyle, MapType, MatchSummary, PlayerId, ProjectileKind,
    ResourceKind, RevealMap, SIM_TICKS_PER_SECOND, Serialize, SimEvent, SimWorld, SoundId,
    SpriteId, TechId, TileCoord, TurnNumber, UnitAnimState, UnitKind, UnitOrder, UnitStance,
    VictoryCondition, VillagerRole, default_world_tech_ext, unit_display_name, unit_stats,
    unit_tier_key, unit_upgrade_bonuses,
};

/// Read-only render record for a unit, consumed by `aoe-godot` or any future frontend.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderUnit {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub sprite: SpriteId,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub hp: i32,
    pub max_hp: i32,
    pub attack: i32,
    pub armor: i32,
    pub ranged_armor: i32,
    pub carrying: Option<ResourceKind>,
    pub carry_amount: u16,
    pub facing_left: bool,
    pub facing_dir: u8,
    pub anim_state: UnitAnimState,
    pub villager_role: VillagerRole,
    pub stance: UnitStance,
    pub passengers: u8,
    pub is_idle: bool,
    #[serde(default)]
    pub is_returning: bool,
    #[serde(default)]
    pub display_name: String,
    #[serde(default)]
    pub unit_tier_key: String,
    #[serde(default)]
    pub upgrade_tier: u8,
    #[serde(default)]
    pub faith: u16,
    /// Configured cargo resource for `TradeBoat` Dock-to-Dock routes.
    #[serde(default = "default_render_trade_res")]
    pub trade_resource: ResourceKind,
    /// Onboard gold currently carried back to home dock by a `TradeBoat`.
    #[serde(default)]
    pub trade_gold: u32,
    /// Milliseconds between attacks (`attack_cooldown_ticks * 50`).
    #[serde(default)]
    pub reload_ms: u32,
    /// Effective attack/heal/convert range in milli-tiles.
    #[serde(default)]
    pub range_milli: i64,
    /// Effective movement speed in milli-tiles per second (`speed_per_tick * 20`).
    #[serde(default)]
    pub speed_milli: i64,
    #[serde(default)]
    pub attack_elapsed_ms: u32,
    #[serde(default)]
    pub attack_cooldown_ms: u32,
    /// Effective walk speed relative to the unit's base speed (`1000` = `1.0x`), for `EMPIRES.DAT` `F61` stride scaling.
    #[serde(default = "default_walk_speed_ratio")]
    pub walk_speed_ratio_milli: u16,
}

const fn default_walk_speed_ratio() -> u16 {
    1_000
}

const fn default_render_trade_res() -> ResourceKind {
    ResourceKind::Wood
}

/// Read-only render record for a fading fallen unit playing its death animation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderCorpse {
    pub elapsed_ms: u32,
    pub upgrade_tier: u8,
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: UnitKind,
    pub sprite: SpriteId,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub facing_left: bool,
    pub progress_pct: u8,
}

/// Read-only render record for a building.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderBuilding {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: BuildingKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub footprint: u8,
    pub hp: i32,
    pub max_hp: i32,
    pub build_percent: u8,
    pub queue_len: u8,
    pub train_percent: u8,
    #[serde(default)]
    pub train_queue: Vec<UnitKind>,
    #[serde(default)]
    pub research: Option<crate::research::ResearchOrder>,
    pub rally_point: Option<TileCoord>,
    pub owner_age: u8,
    #[serde(default)]
    pub upgrade_tier: u8,
}

/// Read-only render record for a resource node (berries, trees, gold, stone, hunt, fish, farm).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderResource {
    pub id: EntityId,
    pub kind: ResourceKind,
    pub sprite: SpriteId,
    pub tile: TileCoord,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub remaining: u32,
    pub is_huntable: bool,
    pub hp: i32,
    pub max_hp: i32,
    pub alive: bool,
    pub facing_dir: u8,
    pub anim_state: u8,
    pub owner: Option<PlayerId>,
}

/// Read-only render record for an in-flight projectile.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderProjectile {
    pub id: EntityId,
    pub owner: PlayerId,
    pub kind: ProjectileKind,
    #[serde(default)]
    pub start_x_milli: i64,
    #[serde(default)]
    pub start_y_milli: i64,
    pub pos_x_milli: i64,
    pub pos_y_milli: i64,
    pub target_x_milli: i64,
    pub target_y_milli: i64,
    #[serde(default)]
    pub flaming: bool,
}

/// Read-only render record for a map Artifact objective.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderArtifact {
    pub id: EntityId,
    pub tile: TileCoord,
    #[serde(default)]
    pub pos_x_milli: i64,
    #[serde(default)]
    pub pos_y_milli: i64,
    #[serde(default)]
    pub owner: Option<PlayerId>,
    pub controller_team: Option<u8>,
    pub remaining_secs: u64,
    #[serde(default)]
    pub facing_dir: u8,
    #[serde(default)]
    pub moving: bool,
    #[serde(default)]
    pub aboard_transport_id: Option<EntityId>,
}

/// Read-only render record for a capturable Ancient Ruin objective.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderRuin {
    pub id: EntityId,
    pub tile: TileCoord,
    #[serde(default)]
    pub owner: Option<PlayerId>,
    pub controller_team: Option<u8>,
}

/// Read-only render record for walkable building debris (`Rubble_1x1/2x2/3x3`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderRubble {
    pub id: EntityId,
    pub tile: TileCoord,
    pub footprint: u8,
}

/// Read-only player HUD summary.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[allow(clippy::struct_excessive_bools)]
pub struct RenderPlayerHud {
    pub player_id: PlayerId,
    pub username: String,
    #[serde(default)]
    pub color_id: u8,
    pub color_rgb: [u8; 3],
    pub team: u8,
    pub civ: CivilizationId,
    pub is_ai: bool,
    pub ai_difficulty: AiDifficulty,
    pub age: Age,
    pub food: u32,
    pub wood: u32,
    pub gold: u32,
    pub stone: u32,
    pub pop_current: u16,
    pub pop_capacity: u16,
    pub pop_limit: u16,
    pub techs: Vec<TechId>,
    pub diplomacy: BTreeMap<PlayerId, DiplomaticStance>,
    pub defeated: bool,
    pub score: u64,
    pub units_killed: u32,
    pub has_market: bool,
    pub tribute_fee_pct: u32,
    pub workers_food: u16,
    pub workers_wood: u16,
    pub workers_gold: u16,
    pub workers_stone: u16,
    pub workers_idle: u16,
    pub auto_reseed_farms: bool,
    pub cheats_count: u32,
    pub god_mode: bool,
    pub steroids_mode: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderFlare {
    pub player_id: PlayerId,
    pub tile: TileCoord,
    pub remaining_ticks: u16,
}

/// Complete read-only render snapshot exported across the FFI/GDExtension boundary.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderSnapshot {
    #[serde(default)]
    pub scenario_goal: crate::skirmish::Goal,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub scenario_triggers: Vec<crate::skirmish::Trigger>,
    pub tick: u64,
    pub turn: TurnNumber,
    pub elapsed_secs: u64,
    pub map_width: u16,
    pub map_height: u16,
    pub map_type: MapType,
    pub victory: VictoryCondition,
    pub reveal_map: RevealMap,
    pub game_speed: GameSpeed,
    pub cheats_enabled: bool,
    pub auto_reseed_allowed: bool,
    pub map_generator: MapGeneratorStyle,
    #[serde(default)]
    pub fixed_positions: bool,
    #[serde(default = "default_world_tech_ext")]
    pub extended_techs: bool,
    #[serde(default = "default_world_tech_ext")]
    pub ror_techs: bool,
    #[serde(default = "default_world_tech_ext")]
    pub custom_techs: bool,
    pub speed_cheat_mult: u8,
    pub state_hash: [u8; 32],
    pub finished: bool,
    pub winner_team: Option<u8>,
    pub wonder_countdown_team: Option<u8>,
    pub wonder_remaining_secs: u64,
    #[serde(default)]
    pub artifact_victory_team: Option<u8>,
    #[serde(default)]
    pub artifact_remaining_secs: u64,
    #[serde(default)]
    pub artifact_total: u8,
    #[serde(default)]
    pub artifact_held_by_leader: u8,
    #[serde(default)]
    pub artifact_leader_team: Option<u8>,
    #[serde(default)]
    pub ruins_victory_team: Option<u8>,
    #[serde(default)]
    pub ruins_remaining_secs: u64,
    #[serde(default)]
    pub ruins_total: u8,
    #[serde(default)]
    pub full_tech_tree: bool,
    pub players: Vec<RenderPlayerHud>,
    pub units: Vec<RenderUnit>,
    pub corpses: Vec<RenderCorpse>,
    pub buildings: Vec<RenderBuilding>,
    pub resources: Vec<RenderResource>,
    pub projectiles: Vec<RenderProjectile>,
    pub artifacts: Vec<RenderArtifact>,
    #[serde(default)]
    pub ruins: Vec<RenderRuin>,
    #[serde(default)]
    pub rubble: Vec<RenderRubble>,
    #[serde(default)]
    pub cliffs: Vec<TileCoord>,
    #[serde(default)]
    pub flares: Vec<RenderFlare>,
    pub events: Vec<SimEvent>,
    pub cheat_log: Vec<CheatAuditEntry>,
    pub chat_feed: Vec<String>,
    #[serde(default)]
    pub chat_seq: u64,
    pub recent_taunts: Vec<(PlayerId, u8)>,
    pub summary: Option<MatchSummary>,
}

impl SimWorld {
    pub(super) fn build_render_building(&self, b: &Building) -> RenderBuilding {
        let train_percent = b.train_queue.first().map_or(0, |item| {
            let done = item.total_ticks.saturating_sub(item.remaining_ticks);
            ((u32::from(done) * 100) / u32::from(item.total_ticks.max(1))) as u8
        });
        RenderBuilding {
            id: b.id,
            owner: b.owner,
            kind: b.kind,
            sprite: SpriteId::from(b.kind),
            tile: b.tile,
            footprint: b.footprint,
            hp: b.hp,
            max_hp: b.max_hp,
            build_percent: ((u32::from(b.build_progress) * 100)
                / u32::from(b.build_required.max(1))) as u8,
            queue_len: b.train_queue.len().min(255) as u8,
            train_percent,
            research: b.research,
            train_queue: b.train_queue.iter().map(|it| it.kind).collect(),
            rally_point: b.rally_point,
            owner_age: self.players.get(&b.owner).map_or(0, |p| p.age as u8),
            upgrade_tier: self.players.get(&b.owner).map_or(0, |p| match b.kind {
                BuildingKind::WatchTower => {
                    if p.has_tech(TechId::BallistaTower) {
                        3
                    } else if p.has_tech(TechId::GuardTower) {
                        2
                    } else {
                        u8::from(p.has_tech(TechId::SentryTower))
                    }
                }
                BuildingKind::StoneWall => {
                    if p.has_tech(TechId::FortifiedWall) {
                        2
                    } else {
                        u8::from(p.has_tech(TechId::MediumWall))
                    }
                }
                _ => 0,
            }),
        }
    }

    #[must_use]
    pub fn render_snapshot(&self) -> RenderSnapshot {
        self.render_snapshot_for(None)
    }

    #[must_use]
    pub fn render_snapshot_for(&self, viewer: Option<PlayerId>) -> RenderSnapshot {
        self.render_snapshot_for_opts(viewer, true, true)
    }

    #[must_use]
    pub fn render_snapshot_for_opts(
        &self,
        viewer: Option<PlayerId>,
        include_static: bool,
        include_hash: bool,
    ) -> RenderSnapshot {
        let viewer_team = viewer.and_then(|pid| self.players.get(&pid).map(|p| p.team));

        let players = self
            .players
            .values()
            .map(|p| {
                let has_market = self.buildings.values().any(|b| {
                    b.owner == p.player_id && b.kind == BuildingKind::Market && b.is_complete()
                });
                let mut food_workers: u16 = 0;
                let mut lumber_workers: u16 = 0;
                let mut gold_workers: u16 = 0;
                let mut stone_workers: u16 = 0;
                let mut idle_workers: u16 = 0;
                for u in self.units.values() {
                    if u.owner != p.player_id || u.kind != UnitKind::Villager {
                        continue;
                    }
                    match u.order {
                        UnitOrder::Idle => idle_workers = idle_workers.saturating_add(1),
                        UnitOrder::Gather { resource_id } => {
                            if let Some(rk) = self.resources.get(&resource_id).map(|r| r.kind) {
                                match rk {
                                    ResourceKind::Food => food_workers += 1,
                                    ResourceKind::Wood => lumber_workers += 1,
                                    ResourceKind::Gold => gold_workers += 1,
                                    ResourceKind::Stone => stone_workers += 1,
                                }
                            }
                        }
                        UnitOrder::ReturnResource { .. } => {
                            if let Some(rk) = u.carry_kind {
                                match rk {
                                    ResourceKind::Food => food_workers += 1,
                                    ResourceKind::Wood => lumber_workers += 1,
                                    ResourceKind::Gold => gold_workers += 1,
                                    ResourceKind::Stone => stone_workers += 1,
                                }
                            }
                        }
                        _ => {}
                    }
                }
                RenderPlayerHud {
                    player_id: p.player_id,
                    username: p.username.clone(),
                    color_id: p.color as u8,
                    color_rgb: p.color.rgb(),
                    team: p.team,
                    civ: p.civ,
                    is_ai: p.is_ai,
                    ai_difficulty: p.ai_difficulty,
                    age: p.age,
                    food: p.food,
                    wood: p.wood,
                    gold: p.gold,
                    stone: p.stone,
                    pop_current: self.player_population(p.player_id),
                    pop_capacity: self.player_pop_capacity(p.player_id),
                    pop_limit: self.pop_limit,
                    techs: p.techs.iter().copied().collect(),
                    diplomacy: p.diplomacy.clone(),
                    defeated: p.defeated,
                    score: p.score(),
                    units_killed: p.units_killed,
                    has_market,
                    tribute_fee_pct: p.tribute_fee_pct(self.full_tech_tree),
                    workers_food: food_workers,
                    workers_wood: lumber_workers,
                    workers_gold: gold_workers,
                    workers_stone: stone_workers,
                    workers_idle: idle_workers,
                    auto_reseed_farms: p.auto_reseed_farms,
                    cheats_count: p.cheats_count,
                    god_mode: p.god_mode,
                    steroids_mode: p.steroids_mode,
                }
            })
            .collect();

        let units = self
            .units
            .values()
            .filter(|u| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                if self.players.get(&u.owner).is_some_and(|p| p.team == vt) {
                    return true;
                }
                self.fog.visibility_at(vt, u.pos.to_tile()) == FOG_VISIBLE
            })
            .map(|u| {
                let attack_cd_ticks = if u.anim_state == UnitAnimState::Attack {
                    if u.kind == UnitKind::Villager
                        && u.villager_role == VillagerRole::Hunter
                        && matches!(u.order, UnitOrder::Gather { .. })
                    {
                        22
                    } else {
                        self.effective_unit_cooldown(u.owner, u.kind)
                    }
                } else {
                    0
                };
                let attack_elapsed_ms = if attack_cd_ticks > 0 {
                    if u.attack_windup_ticks > 0 {
                        u32::from(
                            u.attack_windup_total_ticks
                                .saturating_sub(u.attack_windup_ticks),
                        ) * 50
                    } else if u.attack_windup_total_ticks > 0 {
                        let post_ticks =
                            attack_cd_ticks.saturating_sub(u.attack_windup_total_ticks);
                        u32::from(
                            u.attack_windup_total_ticks + post_ticks.saturating_sub(u.action_timer),
                        ) * 50
                    } else {
                        u32::from(attack_cd_ticks.saturating_sub(u.action_timer)) * 50
                    }
                } else {
                    0
                };
                let attack_cooldown_ms = u32::from(attack_cd_ticks) * 50;
                let base_spd_raw = unit_stats(u.kind).speed_per_tick.raw().max(1);
                let mut eff_spd_raw = self.effective_unit_speed(u.owner, u.kind).raw();
                if u.anim_state == UnitAnimState::Walk
                    && let Some(&next_tile) = u.path.first()
                {
                    let cur_e = self.map.elevation_at(u.pos.to_tile());
                    let nxt_e = self.map.elevation_at(next_tile);
                    if nxt_e > cur_e {
                        eff_spd_raw = (eff_spd_raw * 3) / 4;
                    } else if nxt_e < cur_e {
                        eff_spd_raw = (eff_spd_raw * 11) / 10;
                    }
                }
                let walk_speed_ratio_milli =
                    ((eff_spd_raw * 1_000) / base_spd_raw).clamp(400, 2_500) as u16;
                RenderUnit {
                    id: u.id,
                    owner: u.owner,
                    kind: u.kind,
                    sprite: SpriteId::from(u.kind),
                    pos_x_milli: u.pos.x.raw(),
                    pos_y_milli: u.pos.y.raw(),
                    hp: u.hp,
                    max_hp: u.max_hp,
                    attack: self.effective_unit_attack(u.owner, u.kind),
                    armor: self.effective_unit_armor(u.owner, u.kind, false),
                    ranged_armor: self.effective_unit_armor(u.owner, u.kind, true),
                    carrying: if u.carry_amount > 0 {
                        u.carry_kind
                    } else {
                        None
                    },
                    carry_amount: u.carry_amount,
                    facing_left: u.facing_left,
                    facing_dir: u.facing_dir,
                    anim_state: u.anim_state,
                    villager_role: u.villager_role,
                    stance: u.stance,
                    passengers: (u.passengers.len()
                        + self
                            .artifacts
                            .values()
                            .filter(|a| a.aboard_transport_id == Some(u.id))
                            .count()) as u8,
                    is_idle: matches!(u.order, UnitOrder::Idle),
                    is_returning: matches!(u.order, UnitOrder::ReturnResource { .. }),
                    display_name: self.players.get(&u.owner).map_or_else(
                        || format!("{:?}", u.kind),
                        |p| unit_display_name(u.kind, &p.techs).to_string(),
                    ),
                    unit_tier_key: self.players.get(&u.owner).map_or_else(
                        || format!("unit.{:?}", u.kind).to_ascii_lowercase(),
                        |p| unit_tier_key(u.kind, &p.techs).to_string(),
                    ),
                    upgrade_tier: self
                        .players
                        .get(&u.owner)
                        .map_or(0, |p| unit_upgrade_bonuses(u.kind, &p.techs).tier),
                    faith: u.faith,
                    trade_resource: u.trade_resource,
                    trade_gold: match u.order {
                        UnitOrder::TradeDock { carrying_gold, .. } => carrying_gold,
                        _ => 0,
                    },
                    reload_ms: u32::from(self.effective_unit_cooldown(u.owner, u.kind)) * 50,
                    range_milli: self.effective_unit_range(u.owner, u.kind).raw(),
                    speed_milli: self.effective_unit_speed(u.owner, u.kind).raw()
                        * SIM_TICKS_PER_SECOND as i64,
                    attack_elapsed_ms,
                    attack_cooldown_ms,
                    walk_speed_ratio_milli,
                }
            })
            .collect();

        let corpses = self
            .corpses
            .values()
            .filter(|c| {
                viewer_team
                    .is_none_or(|vt| self.fog.visibility_at(vt, c.pos.to_tile()) >= FOG_EXPLORED)
            })
            .map(|c| {
                let done = c.max_ticks.saturating_sub(c.remaining_ticks);
                let pct = ((u32::from(done) * 100) / u32::from(c.max_ticks.max(1))) as u8;
                RenderCorpse {
                    elapsed_ms: u32::from(done) * 50,
                    upgrade_tier: self
                        .players
                        .get(&c.owner)
                        .map_or(0, |p| unit_upgrade_bonuses(c.kind, &p.techs).tier),
                    id: c.id,
                    owner: c.owner,
                    kind: c.kind,
                    sprite: c.sprite,
                    pos_x_milli: c.pos.x.raw(),
                    pos_y_milli: c.pos.y.raw(),
                    facing_left: c.facing_left,
                    progress_pct: pct,
                }
            })
            .collect();

        let buildings: Vec<RenderBuilding> = if let Some(vt) = viewer_team
            && self.reveal_map != RevealMap::AllVisible
        {
            let mut out: Vec<RenderBuilding> = Vec::new();
            let mut seen_ids: BTreeSet<EntityId> = BTreeSet::new();
            for b in self.buildings.values() {
                let same_team = self.players.get(&b.owner).is_some_and(|p| p.team == vt);
                if same_team || self.building_visible_to_team(vt, b.tile, b.footprint) {
                    seen_ids.insert(b.id);
                    out.push(self.build_render_building(b));
                }
            }
            if let Some(mem) = self.remembered_buildings.get(&vt) {
                for rb in mem.values() {
                    if !seen_ids.contains(&rb.id)
                        && self.fog.visibility_at(vt, rb.tile) >= FOG_EXPLORED
                    {
                        out.push(rb.clone());
                    }
                }
            }
            out
        } else {
            self.buildings
                .values()
                .map(|b| self.build_render_building(b))
                .collect()
        };

        let resources = self
            .resources
            .values()
            .filter(|r| {
                if !include_static
                    && !r.is_huntable
                    && !matches!(
                        r.sprite,
                        SpriteId::ResourceWhale
                            | SpriteId::ResourceFish
                            | SpriteId::ResourceFarmPlot
                    )
                {
                    return false;
                }
                let Some(vt) = viewer_team else {
                    return true;
                };
                if r.is_huntable {
                    self.fog.visibility_at(vt, r.tile) == FOG_VISIBLE
                } else {
                    self.fog.visibility_at(vt, r.tile) >= FOG_EXPLORED
                }
            })
            .map(|r| RenderResource {
                id: r.id,
                kind: r.kind,
                sprite: r.sprite,
                tile: r.tile,
                pos_x_milli: r.pos.x.raw(),
                pos_y_milli: r.pos.y.raw(),
                remaining: r.remaining,
                is_huntable: r.is_huntable,
                owner: r.owner,
                hp: r.hp,
                max_hp: r.max_hp,
                alive: r.alive,
                facing_dir: r.facing_dir,
                anim_state: r.anim_state,
            })
            .collect();

        let projectiles = self
            .projectiles
            .values()
            .filter(|proj| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                self.fog.visibility_at(vt, proj.pos.to_tile()) == FOG_VISIBLE
            })
            .map(|proj| RenderProjectile {
                id: proj.id,
                owner: proj.owner,
                kind: proj.kind,
                start_x_milli: proj.start.x.raw(),
                start_y_milli: proj.start.y.raw(),
                pos_x_milli: proj.pos.x.raw(),
                pos_y_milli: proj.pos.y.raw(),
                target_x_milli: proj.target_pos.x.raw(),
                target_y_milli: proj.target_pos.y.raw(),
                flaming: proj.flaming,
            })
            .collect();

        let artifacts = self
            .artifacts
            .values()
            .filter(|a| {
                if a.aboard_transport_id.is_some() {
                    return false;
                }
                if let Some(vt) = viewer_team {
                    if a.owner
                        .and_then(|o| self.players.get(&o))
                        .is_some_and(|p| p.team == vt)
                    {
                        return true;
                    }
                    if a.owner.is_some() {
                        // Moving enemy-owned Artifacts must only appear when directly visible!
                        self.fog.visibility_at(vt, a.tile) == FOG_VISIBLE
                    } else {
                        self.fog.visibility_at(vt, a.tile) >= FOG_EXPLORED
                    }
                } else {
                    true
                }
            })
            .map(|a| RenderArtifact {
                id: a.id,
                tile: a.tile,
                pos_x_milli: a.pos.x.raw(),
                pos_y_milli: a.pos.y.raw(),
                owner: a.owner,
                controller_team: a.controller_team,
                remaining_secs: ARTIFACT_VICTORY_TICKS.saturating_sub(a.hold_ticks)
                    / SIM_TICKS_PER_SECOND,
                facing_dir: a.facing_dir,
                moving: a.moving,
                aboard_transport_id: a.aboard_transport_id,
            })
            .collect();

        let (wonder_countdown_team, wonder_remaining_secs) = self
            .wonder_timers
            .iter()
            .min_by_key(|&(_, rem)| *rem)
            .map_or((None, 0), |(wid, rem)| {
                let team = self
                    .buildings
                    .get(wid)
                    .and_then(|b| self.players.get(&b.owner))
                    .map(|p| p.team);
                (team, *rem / SIM_TICKS_PER_SECOND)
            });

        let artifact_total = self.artifacts.len().min(255) as u8;
        let mut counts_by_team: BTreeMap<u8, u8> = BTreeMap::new();
        for a in self.artifacts.values() {
            if let Some(t) = a.controller_team {
                *counts_by_team.entry(t).or_default() += 1;
            }
        }
        let (artifact_leader_team, artifact_held_by_leader) = counts_by_team
            .into_iter()
            .max_by_key(|&(t, c)| (c, std::cmp::Reverse(t)))
            .map_or((None, 0), |(t, c)| (Some(t), c));
        let artifact_remaining_secs = if self.artifact_victory_team.is_some() {
            ARTIFACT_VICTORY_TICKS.saturating_sub(self.artifact_victory_ticks)
                / SIM_TICKS_PER_SECOND
        } else {
            ARTIFACT_VICTORY_TICKS / SIM_TICKS_PER_SECOND
        };

        let events = self
            .recent_events
            .iter()
            .filter(|ev| {
                let Some(vt) = viewer_team else {
                    return true;
                };
                ev.owner
                    .and_then(|o| self.players.get(&o))
                    .is_some_and(|p| p.team == vt)
                    || self.fog.visibility_at(vt, ev.tile) == FOG_VISIBLE
                    || matches!(
                        ev.sound,
                        SoundId::Victory
                            | SoundId::Defeat
                            | SoundId::AgeAdvance
                            | SoundId::WonderStart
                            | SoundId::WonderDone
                            | SoundId::WonderKilled
                            | SoundId::ArtifactHeld
                            | SoundId::ArtifactLost
                    )
            })
            .cloned()
            .collect();

        let ruins = self
            .ruins
            .values()
            .filter(|r| {
                viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, r.tile) >= FOG_EXPLORED)
            })
            .map(|r| RenderRuin {
                id: r.id,
                tile: r.tile,
                owner: r.owner,
                controller_team: r.controller_team,
            })
            .collect();

        let rubble = self
            .rubble
            .iter()
            .filter(|rb| {
                viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, rb.tile) >= FOG_EXPLORED)
            })
            .map(|rb| RenderRubble {
                id: rb.id,
                tile: rb.tile,
                footprint: rb.footprint,
            })
            .collect();

        let ruins_total = self.ruins.len().min(255) as u8;
        let ruins_remaining_secs = if self.ruins_victory_team.is_some() {
            ARTIFACT_VICTORY_TICKS.saturating_sub(self.ruins_victory_ticks) / SIM_TICKS_PER_SECOND
        } else {
            ARTIFACT_VICTORY_TICKS / SIM_TICKS_PER_SECOND
        };

        let summary = if self.finished {
            Some(self.match_summary())
        } else {
            None
        };

        let cliffs = if include_static {
            self.map
                .cliffs
                .iter()
                .copied()
                .filter(|t| {
                    viewer_team.is_none_or(|vt| self.fog.visibility_at(vt, *t) >= FOG_EXPLORED)
                })
                .collect()
        } else {
            Vec::new()
        };

        let flares = self
            .flares
            .iter()
            .filter(|fl| {
                let Some(vp_id) = viewer else {
                    return true;
                };
                if fl.player_id == vp_id {
                    return true;
                }
                let same_team = self.players.get(&fl.player_id).map(|p| p.team)
                    == self.players.get(&vp_id).map(|p| p.team);
                let allied = self
                    .players
                    .get(&vp_id)
                    .is_some_and(|p| p.stance_toward(fl.player_id) == DiplomaticStance::Ally);
                same_team || allied
            })
            .cloned()
            .collect();

        RenderSnapshot {
            scenario_goal: self.scenario_goal,
            scenario_triggers: self.scenario_triggers.clone(),
            tick: self.tick,
            turn: self.turn,
            elapsed_secs: self.tick / SIM_TICKS_PER_SECOND,
            map_width: self.map.width,
            map_height: self.map.height,
            map_type: self.map_type,
            victory: self.victory,
            reveal_map: self.reveal_map,
            game_speed: self.game_speed,
            cheats_enabled: self.cheats_enabled,
            auto_reseed_allowed: self.auto_reseed_allowed,
            map_generator: self.map_generator,
            fixed_positions: self.fixed_positions,
            extended_techs: self.ror_techs || self.custom_techs || self.extended_techs,
            ror_techs: self.ror_techs,
            custom_techs: self.custom_techs,
            speed_cheat_mult: self.speed_cheat_mult,
            state_hash: if include_hash {
                self.state_hash()
            } else {
                [0u8; 32]
            },
            finished: self.finished,
            winner_team: self.winner_team,
            wonder_countdown_team,
            wonder_remaining_secs,
            artifact_victory_team: self.artifact_victory_team,
            artifact_remaining_secs,
            artifact_total,
            artifact_held_by_leader,
            artifact_leader_team,
            ruins_victory_team: self.ruins_victory_team,
            ruins_remaining_secs,
            ruins_total,
            full_tech_tree: self.full_tech_tree,
            players,
            units,
            corpses,
            buildings,
            resources,
            projectiles,
            artifacts,
            ruins,
            rubble,
            cliffs,
            flares,
            events,
            cheat_log: self.cheat_log.clone(),
            chat_feed: self.chat_feed.clone(),
            chat_seq: self.chat_seq,
            recent_taunts: self.recent_taunts.clone(),
            summary,
        }
    }
}
