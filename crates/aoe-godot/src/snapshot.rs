use super::*;

impl AoeGameBridge {
    pub(super) fn has_active_world_impl(&self) -> bool {
        self.world.is_some()
    }

    pub(super) fn get_local_player_id_impl(&self) -> i32 {
        i32::from(self.local_player_id)
    }

    pub(super) fn get_map_width_impl(&self) -> i32 {
        self.world.as_ref().map_or(0, |w| i32::from(w.map.width))
    }

    pub(super) fn get_map_height_impl(&self) -> i32 {
        self.world.as_ref().map_or(0, |w| i32::from(w.map.height))
    }

    pub(super) fn get_map_tiles_impl(&self) -> PackedByteArray {
        match &self.world {
            Some(w) => {
                let bytes: Vec<u8> = w.map.tiles.iter().map(|t| *t as u8).collect();
                PackedByteArray::from(bytes.as_slice())
            }
            None => PackedByteArray::new(),
        }
    }

    pub(super) fn get_map_elevation_impl(&self) -> PackedByteArray {
        match &self.world {
            Some(w) => PackedByteArray::from(w.map.elevation.as_slice()),
            None => PackedByteArray::new(),
        }
    }

    pub(super) fn get_tile_elevation_impl(&self, x: i32, y: i32) -> i32 {
        self.world
            .as_ref()
            .map_or(0, |w| i32::from(w.map.elevation_at(TileCoord::new(x, y))))
    }

    pub(super) fn get_match_summary_json_impl(&self) -> GString {
        match &self.world {
            Some(w) => {
                let summary = w.match_summary();
                GString::from(&serde_json::to_string(&summary).unwrap_or_default())
            }
            None => GString::new(),
        }
    }

    pub(super) fn get_fog_of_war_impl(&self) -> PackedByteArray {
        match &self.world {
            Some(w) if self.replay_mode => {
                let len = usize::from(w.map.width) * usize::from(w.map.height);
                PackedByteArray::from(vec![2u8; len].as_slice())
            }
            Some(w) => PackedByteArray::from(w.fog_for_player(self.local_player_id)),
            None => PackedByteArray::new(),
        }
    }

    pub(super) fn get_sim_tick_impl(&self) -> i64 {
        self.world.as_ref().map_or(-1, |w| w.tick as i64)
    }

    pub(super) fn get_render_snapshot_json_impl(&self) -> GString {
        match &self.world {
            Some(w) => {
                let viewer = if self.replay_mode {
                    None
                } else {
                    Some(self.local_player_id)
                };
                let snap = w.render_snapshot_for(viewer);
                let json = serde_json::to_string(&snap).unwrap_or_default();
                GString::from(&json)
            }
            None => GString::new(),
        }
    }

    pub(super) fn get_dynamic_snapshot_json_impl(&self) -> GString {
        match &self.world {
            Some(w) => {
                let viewer = if self.replay_mode {
                    None
                } else {
                    Some(self.local_player_id)
                };
                let snap = w.render_snapshot_for_opts(viewer, false, self.is_multiplayer);
                let json = serde_json::to_string(&snap).unwrap_or_default();
                GString::from(&json)
            }
            None => GString::new(),
        }
    }

    pub(super) fn get_static_world_signature_impl(&self) -> i64 {
        let Some(w) = &self.world else {
            return -1;
        };
        let mut h: u64 = 0xcbf29ce484222325;
        let mut count: u64 = 0;
        for r in w.resources.values() {
            if r.is_huntable
                || matches!(
                    r.sprite,
                    SpriteId::ResourceWhale | SpriteId::ResourceFish | SpriteId::ResourceFarmPlot
                )
            {
                continue;
            }
            count += 1;
            let key = (u64::from(r.id) << 16) | u64::from(r.sprite as u16);
            h ^= key;
            h = h.wrapping_mul(0x100000001b3);
        }
        h ^= (count << 32) ^ (w.map.cliffs.len() as u64) ^ ((w.map.decorations.len() as u64) << 17);
        (h & 0x7FFF_FFFF_FFFF_FFFF) as i64
    }

    pub(super) fn get_static_world_json_impl(&self) -> GString {
        let Some(w) = &self.world else {
            return GString::new();
        };
        let static_res: Vec<_> = w
            .resources
            .values()
            .filter(|r| {
                !r.is_huntable
                    && !matches!(
                        r.sprite,
                        SpriteId::ResourceWhale
                            | SpriteId::ResourceFish
                            | SpriteId::ResourceFarmPlot
                    )
            })
            .map(|r| {
                serde_json::json!({
                    "id": r.id,
                    "kind": r.kind,
                    "sprite": r.sprite,
                    "tile": r.tile,
                    "pos_x_milli": r.pos.x.raw(),
                    "pos_y_milli": r.pos.y.raw(),
                    "remaining": r.remaining,
                    "is_huntable": false,
                    "alive": false,
                })
            })
            .collect();
        let decor_payload: Vec<_> = w
            .map
            .decorations
            .iter()
            .map(|d| {
                serde_json::json!([d.tile.x, d.tile.y, d.kind.sprite_stem(), d.kind.is_tall()])
            })
            .collect();
        let payload = serde_json::json!({
            "resources": static_res,
            "cliffs": w.map.cliffs,
            "decorations": decor_payload,
        });
        GString::from(&payload.to_string())
    }

    pub(super) fn get_static_world_delta_json_impl(&mut self, force_full: bool) -> GString {
        let Some(w) = &self.world else {
            self.last_static_res.clear();
            self.last_decor_count = usize::MAX;
            return GString::new();
        };
        let is_static = |r: &aoe_sim::entity::ResourceNode| -> bool {
            !r.is_huntable
                && !matches!(
                    r.sprite,
                    SpriteId::ResourceWhale | SpriteId::ResourceFish | SpriteId::ResourceFarmPlot
                )
        };
        let serialize_res = |r: &aoe_sim::entity::ResourceNode| {
            serde_json::json!({
                "id": r.id,
                "kind": r.kind,
                "sprite": r.sprite,
                "tile": r.tile,
                "pos_x_milli": r.pos.x.raw(),
                "pos_y_milli": r.pos.y.raw(),
                "remaining": r.remaining,
                "is_huntable": false,
                "alive": false,
            })
        };
        if force_full || self.last_static_res.is_empty() {
            self.last_static_res.clear();
            let mut static_res = Vec::new();
            for r in w.resources.values() {
                if !is_static(r) {
                    continue;
                }
                self.last_static_res.insert(r.id, r.sprite);
                static_res.push(serialize_res(r));
            }
            self.last_decor_count = w.map.decorations.len();
            let decor_payload: Vec<_> = w
                .map
                .decorations
                .iter()
                .map(|d| {
                    serde_json::json!([d.tile.x, d.tile.y, d.kind.sprite_stem(), d.kind.is_tall()])
                })
                .collect();
            let payload = serde_json::json!({
                "full": true,
                "resources": static_res,
                "cliffs": w.map.cliffs,
                "decorations": decor_payload,
            });
            return GString::from(&payload.to_string());
        }

        let mut removed: Vec<u32> = Vec::new();
        let mut upserted = Vec::new();
        let mut next_map = std::collections::BTreeMap::new();
        for r in w.resources.values() {
            if !is_static(r) {
                continue;
            }
            next_map.insert(r.id, r.sprite);
            if self.last_static_res.get(&r.id) != Some(&r.sprite) {
                upserted.push(serialize_res(r));
            }
        }
        for &old_id in self.last_static_res.keys() {
            if !next_map.contains_key(&old_id) {
                removed.push(old_id);
            }
        }
        self.last_static_res = next_map;
        let decor_changed = self.last_decor_count != w.map.decorations.len();
        let payload = if decor_changed {
            self.last_decor_count = w.map.decorations.len();
            let decor_payload: Vec<_> = w
                .map
                .decorations
                .iter()
                .map(|d| {
                    serde_json::json!([d.tile.x, d.tile.y, d.kind.sprite_stem(), d.kind.is_tall()])
                })
                .collect();
            serde_json::json!({
                "full": false,
                "removed": removed,
                "upserted": upserted,
                "decorations": decor_payload,
            })
        } else {
            serde_json::json!({
                "full": false,
                "removed": removed,
                "upserted": upserted,
            })
        };
        GString::from(&payload.to_string())
    }

    pub(super) fn get_resource_remaining_impl(&self, resource_id: i32) -> i32 {
        let Some(w) = &self.world else {
            return -1;
        };
        if resource_id < 0 {
            return -1;
        }
        w.resources
            .get(&(resource_id as u32))
            .map_or(-1, |r| r.remaining as i32)
    }
}
