use super::*;

impl AoeGameBridge {
    pub(super) fn get_production_json_impl(&self, building_id: i32) -> GString {
        use aoe_protocol::sim_types::Age;
        use aoe_sim::data::{
            age_buildings, can_train, civ_allows_unit, civ_unit_cost, tech_stats,
            unit_display_name, unit_stats,
        };
        use aoe_sim::research::Research;
        use serde_json::json;
        let pid = self.local_player_id;
        let Some(w) = &self.world else {
            return "[]".into();
        };
        let Some(p) = w.players.get(&pid) else {
            return "[]".into();
        };
        let host = u32::try_from(building_id).ok();
        let building = host.and_then(|id| w.buildings.get(&id));
        if host.is_some() && building.is_none_or(|b| b.owner != pid || !b.is_complete()) {
            return "[]".into();
        }
        let mut rows = Vec::new();
        if let Some(b) = building {
            for index in 0..=24 {
                let unit = unit_kind_from_index(index);
                if !can_train(b.kind, unit)
                    || aoe_sim::data::replaced_unit(unit, &p.techs).is_some()
                {
                    continue;
                }
                let stats = unit_stats(unit);
                let cost = civ_unit_cost(p.civ, unit);
                let required = stats
                    .required_tech
                    .filter(|&t| !p.has_tech(t))
                    .map(|t| tech_stats(t).name);
                let status = if !w.full_tech_tree && !civ_allows_unit(p.civ, unit) {
                    "Unavailable"
                } else if p.age < stats.required_age {
                    "MissingAge"
                } else if required.is_some() {
                    "MissingTech"
                } else if b.research.is_some() {
                    "Busy"
                } else if w.player_population(pid) >= w.player_pop_capacity(pid) {
                    "Population"
                } else if !p.can_afford(cost) {
                    "Unaffordable"
                } else {
                    "Ready"
                };
                rows.push(json!({
                    "unit": unit, "index": index, "name": unit_display_name(unit, &p.techs),
                    "cost": cost, "age": stats.required_age, "status": status,
                    "seconds": if p.steroids_mode { 0.05 } else { f64::from(stats.train_ticks) / 20.0 },
                    "missing": required.into_iter().collect::<Vec<_>>(),
                    "hp": w.effective_unit_max_hp(pid, unit),
                    "attack": w.effective_unit_attack(pid, unit),
                    "armor": w.effective_unit_armor(pid, unit, false),
                    "ranged_armor": w.effective_unit_armor(pid, unit, true),
                    "reload_ms": u32::from(w.effective_unit_cooldown(pid, unit)) * 50,
                    "range_milli": w.effective_unit_range(pid, unit).raw(),
                    "speed_milli": w.effective_unit_speed(pid, unit).raw() * 20,
                    "los": w.effective_unit_los(pid, unit),
                }));
            }
        }
        let targets = [Age::Tool, Age::Bronze, Age::Iron]
            .into_iter()
            .map(Research::Advance)
            .chain(TechId::ALL.into_iter().map(Research::Tech));
        for target in targets {
            let stats = target.stats();
            if building.is_some_and(|b| b.kind != stats.building) {
                continue;
            }
            let (index, tech) = match target {
                Research::Tech(t) => (t as i32, Some(t)),
                Research::Advance(_) => {
                    if building.is_some() && stats.required_age != p.age {
                        continue;
                    }
                    (-1, None)
                }
            };
            let missing: Vec<_> = stats
                .requires
                .iter()
                .filter(|&&id| !p.has_tech(id))
                .map(|&id| tech_stats(id).name)
                .collect();
            let choices = if tech.is_none() {
                age_buildings(stats.required_age)
            } else {
                &[]
            };
            let built: Vec<_> = choices.iter().filter(|&&k| w.completed(pid, k)).collect();
            let active = w
                .buildings
                .values()
                .find(|b| b.owner == pid && b.research.is_some_and(|r| r.target == target));
            rows.push(json!({
                "tech": tech, "index": index, "name": stats.name, "building": stats.building,
                "cost": stats.cost, "seconds": if p.steroids_mode { 0.05 } else { f64::from(stats.seconds) },
                "age": stats.required_age, "icon": stats.icon.map(|i| format!("tech_{i}")).unwrap_or_default(),
                "status": w.research_status(pid, host, target), "missing": missing,
                "choices": choices, "built": built, "active": active.map(|b| b.id),
                "original": tech.is_none_or(aoe_sim::data::is_original_cd_tech),
                "ror": tech.is_some_and(aoe_sim::data::is_ror_tech),
                "custom": tech.is_some_and(aoe_sim::data::is_custom_tech),
                "removed": tech.is_some_and(aoe_sim::data::is_removed_redundant_tech),
            }));
        }
        GString::from(&json!(rows).to_string())
    }

    pub(super) fn can_place_building_impl(
        &self,
        building_kind_idx: i32,
        tile_x: i32,
        tile_y: i32,
    ) -> bool {
        self.world.as_ref().is_some_and(|w| {
            w.can_place_building(
                self.local_player_id,
                building_kind_from_index(building_kind_idx),
                TileCoord::new(tile_x, tile_y),
            )
        })
    }

    pub(super) fn get_building_status_json_impl(&self, building_kind_idx: i32) -> GString {
        let Some(w) = &self.world else {
            return GString::from("{}");
        };
        let Some(p) = w.players.get(&self.local_player_id) else {
            return GString::from("{}");
        };
        let kind = building_kind_from_index(building_kind_idx);
        let stats = aoe_sim::data::building_stats(kind);
        let cost = aoe_sim::data::civ_building_cost(p.civ, kind);
        let age_name = |a: aoe_protocol::sim_types::Age| -> &'static str {
            match a {
                aoe_protocol::sim_types::Age::Stone => "Altsteinzeit",
                aoe_protocol::sim_types::Age::Tool => "Jungsteinzeit",
                aoe_protocol::sim_types::Age::Bronze => "Bronzezeit",
                aoe_protocol::sim_types::Age::Iron => "Eisenzeit",
            }
        };
        let locked_age = p.age < stats.required_age;
        let missing_prereq = w
            .missing_build_requirement(self.local_player_id, kind)
            .unwrap_or("");
        let locked_prereq = !missing_prereq.is_empty();
        let mut missing_res: Vec<String> = Vec::new();
        if p.food < cost.food {
            missing_res.push(format!("{}N", cost.food - p.food));
        }
        if p.wood < cost.wood {
            missing_res.push(format!("{}H", cost.wood - p.wood));
        }
        if p.gold < cost.gold {
            missing_res.push(format!("{}G", cost.gold - p.gold));
        }
        if p.stone < cost.stone {
            missing_res.push(format!("{}S", cost.stone - p.stone));
        }
        let affordable = missing_res.is_empty();
        let can_build = !p.defeated && !locked_age && !locked_prereq && affordable;
        let mut reasons: Vec<String> = Vec::new();
        if locked_age {
            reasons.push(format!("Ab {}", age_name(stats.required_age)));
        }
        if locked_prereq {
            reasons.push(format!("Benötigt {}", missing_prereq));
        }
        if !affordable {
            reasons.push(format!("Es fehlt: {}", missing_res.join(" ")));
        }
        let out = serde_json::json!({
            "can_build": can_build,
            "cost": cost,
            "locked_age": locked_age,
            "required_age": age_name(stats.required_age),
            "locked_prereq": locked_prereq,
            "missing_prereq": missing_prereq,
            "affordable": affordable,
            "missing_resources": missing_res.join(" "),
            "reason": reasons.join(" · "),
        });
        GString::from(&out.to_string())
    }
}
