//! Research shares the production slot of its host. The order lives on the
//! building, so demolition, conversion and save/load cannot orphan a timer.
use aoe_protocol::sim_types::{Age, BuildingKind, EntityId, PlayerId, TechId};
use serde::{Deserialize, Serialize};

use crate::data::{TechStats, age_buildings, civ_allows_tech, next_age, tech_stats};
use crate::world::{SIM_TICKS_PER_SECOND, SimWorld};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Research {
    Advance(Age),
    Tech(TechId),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResearchOrder {
    pub target: Research,
    pub remaining: u32,
    pub total: u32,
}

impl Research {
    #[must_use]
    pub fn stats(self) -> TechStats {
        let (required_age, seconds, icon, name) = match self {
            Self::Tech(id) => return tech_stats(id),
            Self::Advance(Age::Tool) => (Age::Stone, 120, 65, "Jungsteinzeit"),
            Self::Advance(Age::Bronze) => (Age::Tool, 140, 66, "Bronzezeit"),
            Self::Advance(Age::Iron) => (Age::Bronze, 160, 67, "Eisenzeit"),
            Self::Advance(Age::Stone) => unreachable!("Stone is the initial age"),
        };
        TechStats {
            name,
            required_age,
            seconds,
            icon: Some(icon),
            requires: &[],
            building: BuildingKind::TownCenter,
            cost: next_age(required_age).unwrap().1,
        }
    }
}

#[derive(Debug, PartialEq, Eq, Serialize)]
pub enum ResearchStatus {
    Done,
    Unavailable,
    Running,
    MissingAge,
    MissingTech,
    MissingBuildings,
    Busy,
    Unaffordable,
    Ready,
}

impl SimWorld {
    #[must_use]
    pub fn completed(&self, player: PlayerId, kind: BuildingKind) -> bool {
        self.buildings
            .values()
            .any(|b| b.owner == player && b.kind == kind && b.is_complete())
    }

    #[must_use]
    pub fn has_age_prereq_buildings(&self, player: PlayerId, age: Age) -> bool {
        self.players.get(&player).is_some_and(|p| p.steroids_mode)
            || age_buildings(age)
                .iter()
                .filter(|&&kind| self.completed(player, kind))
                .count()
                >= 2
    }

    #[must_use]
    pub fn missing_build_requirement(
        &self,
        player: PlayerId,
        kind: BuildingKind,
    ) -> Option<&'static str> {
        use BuildingKind::{
            Academy, ArcheryRange, Barracks, Farm, GovernmentCenter, Granary, Market,
            SiegeWorkshop, Stable, StoneWall, Temple, TownCenter, WatchTower,
        };
        let p = self.players.get(&player)?;
        match kind {
            Academy
                if !self.full_tech_tree
                    && !crate::data::civ_allows_unit(
                        p.civ,
                        aoe_protocol::sim_types::UnitKind::Hoplite,
                    ) =>
            {
                Some("Für dieses Volk nicht verfügbar")
            }
            Temple
                if !self.full_tech_tree
                    && p.civ == aoe_protocol::lobby::CivilizationId::Macedonian =>
            {
                Some("Für dieses Volk nicht verfügbar")
            }
            Market if !self.completed(player, Granary) => Some("Kornspeicher"),
            WatchTower if !p.has_tech(TechId::WatchTower) => {
                Some("Beobachtungsturm im Kornspeicher")
            }
            StoneWall if !p.has_tech(TechId::SmallWall) => Some("Kleiner Wall im Kornspeicher"),
            Farm | Temple | GovernmentCenter if !self.completed(player, Market) => {
                Some("Marktplatz")
            }
            ArcheryRange | Stable if !self.completed(player, Barracks) => Some("Kaserne"),
            Academy if !self.completed(player, Stable) => Some("Stall"),
            SiegeWorkshop if !self.completed(player, ArcheryRange) => Some("Schießanlage"),
            TownCenter
                if self
                    .buildings
                    .values()
                    .any(|b| b.owner == player && b.kind == TownCenter)
                    && !self.completed(player, GovernmentCenter) =>
            {
                Some("Regierungszentrum")
            }
            _ => None,
        }
    }

    /// Locale-independent semantic prerequisite key for building construction tooltips.
    #[must_use]
    pub fn missing_build_requirement_key(
        &self,
        player: PlayerId,
        kind: BuildingKind,
    ) -> Option<&'static str> {
        use BuildingKind::{
            Academy, ArcheryRange, Barracks, Farm, GovernmentCenter, Granary, Market,
            SiegeWorkshop, Stable, StoneWall, Temple, TownCenter, WatchTower,
        };
        let p = self.players.get(&player)?;
        match kind {
            Academy
                if !self.full_tech_tree
                    && !crate::data::civ_allows_unit(
                        p.civ,
                        aoe_protocol::sim_types::UnitKind::Hoplite,
                    ) =>
            {
                Some("civ_unavailable")
            }
            Temple
                if !self.full_tech_tree
                    && p.civ == aoe_protocol::lobby::CivilizationId::Macedonian =>
            {
                Some("civ_unavailable")
            }
            Market if !self.completed(player, Granary) => Some("bldg:Granary"),
            WatchTower if !p.has_tech(TechId::WatchTower) => Some("tech:WatchTower"),
            StoneWall if !p.has_tech(TechId::SmallWall) => Some("tech:SmallWall"),
            Farm | Temple | GovernmentCenter if !self.completed(player, Market) => {
                Some("bldg:Market")
            }
            ArcheryRange | Stable if !self.completed(player, Barracks) => Some("bldg:Barracks"),
            Academy if !self.completed(player, Stable) => Some("bldg:Stable"),
            SiegeWorkshop if !self.completed(player, ArcheryRange) => Some("bldg:ArcheryRange"),
            TownCenter
                if self
                    .buildings
                    .values()
                    .any(|b| b.owner == player && b.kind == TownCenter)
                    && !self.completed(player, GovernmentCenter) =>
            {
                Some("bldg:GovernmentCenter")
            }
            _ => None,
        }
    }

    #[must_use]
    pub fn research_status(
        &self,
        player: PlayerId,
        host: Option<EntityId>,
        target: Research,
    ) -> ResearchStatus {
        use ResearchStatus::{
            Busy, Done, MissingAge, MissingBuildings, MissingTech, Ready, Running, Unaffordable,
            Unavailable,
        };
        let Some(p) = self.players.get(&player) else {
            return Unavailable;
        };
        if p.defeated {
            return Unavailable;
        }
        match target {
            Research::Advance(age) if age <= p.age => return Done,
            Research::Tech(id) if p.has_tech(id) => return Done,
            Research::Tech(id)
                if (!self.ror_techs && crate::data::is_ror_tech(id))
                    || (!self.custom_techs && crate::data::is_custom_tech(id))
                    || (!self.ror_techs
                        && !self.custom_techs
                        && !self.extended_techs
                        && !crate::data::is_original_cd_tech(id)) =>
            {
                return Unavailable;
            }
            Research::Tech(id) if !self.full_tech_tree && !civ_allows_tech(p.civ, id) => {
                return Unavailable;
            }
            _ => {}
        }
        let stats = target.stats();
        if self
            .buildings
            .values()
            .any(|b| b.owner == player && b.research.is_some_and(|r| r.target == target))
        {
            return Running;
        }
        if p.age < stats.required_age {
            return MissingAge;
        }
        if stats.requires.iter().any(|&t| !p.has_tech(t)) {
            return MissingTech;
        }
        if matches!(target, Research::Advance(_)) && !self.has_age_prereq_buildings(player, p.age) {
            return MissingBuildings;
        }
        let valid_host = |b: &&crate::entity::Building| {
            b.owner == player
                && b.kind == stats.building
                && b.is_complete()
                && host.is_none_or(|id| id == b.id)
        };
        let mut hosts = self.buildings.values().filter(valid_host).peekable();
        if hosts.peek().is_none() {
            return MissingBuildings;
        }
        if !hosts.any(|b| b.train_queue.is_empty() && b.research.is_none()) {
            return Busy;
        }
        if !p.can_afford(stats.cost) {
            return Unaffordable;
        }
        Ready
    }

    pub(crate) fn begin_research(&mut self, player: PlayerId, host: EntityId, target: Research) {
        if self.research_status(player, Some(host), target) != ResearchStatus::Ready {
            return;
        }
        let stats = target.stats();
        let p = self.players.get_mut(&player).unwrap();
        if !p.deduct(stats.cost) {
            return;
        }
        let total = if p.steroids_mode {
            1
        } else {
            u32::from(stats.seconds) * SIM_TICKS_PER_SECOND as u32
        };
        self.buildings.get_mut(&host).unwrap().research = Some(ResearchOrder {
            target,
            total,
            remaining: total,
        });
    }

    pub(crate) fn cancel_research(&mut self, player: PlayerId, host: EntityId) {
        if let Some(b) = self.buildings.get_mut(&host)
            && b.owner == player
            && let Some(order) = b.research.take()
            && let Some(p) = self.players.get_mut(&player)
        {
            let cost = order.target.stats().cost;
            p.food = p.food.saturating_add(cost.food);
            p.wood = p.wood.saturating_add(cost.wood);
            p.gold = p.gold.saturating_add(cost.gold);
            p.stone = p.stone.saturating_add(cost.stone);
        }
    }
}
