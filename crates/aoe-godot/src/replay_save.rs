use super::*;

const REPLAY_KEYFRAME_STRIDE: usize = 120;
const REPLAY_MAX_KEYFRAMES: usize = 64;
#[derive(serde::Serialize, serde::Deserialize, Clone)]
struct LocalReplayFile {
    #[serde(default)]
    local: aoe_sim::skirmish::LocalSetup,
    init: MatchInit,
    turns: Vec<TurnBundle>,
}

impl AoeGameBridge {
    pub(super) fn save_local_game_impl(&self, abs_path: GString) -> bool {
        if self.is_multiplayer {
            return false;
        }
        let Some(world) = &self.world else {
            return false;
        };
        let Ok(json) = serde_json::to_vec(world) else {
            return false;
        };
        let p = std::path::PathBuf::from(abs_path.to_string());
        if let Some(parent) = p.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        std::fs::write(p, json).is_ok()
    }

    pub(super) fn load_local_game_impl(&mut self, abs_path: GString) -> bool {
        let Ok(bytes) = std::fs::read(abs_path.to_string()) else {
            return false;
        };
        let Ok(world) = serde_json::from_slice::<SimWorld>(&bytes) else {
            return false;
        };
        self.world = Some(world);
        self.replay_init = None;
        self.replay_local = Default::default();
        self.replay_mode = false;
        self.replay_playback_init = None;
        self.replay_playback_local = Default::default();
        self.replay_playback.clear();
        self.replay_keyframes.clear();
        self.replay_recorded.clear();
        self.replay_cursor = 0;
        self.local_player_id = 0;
        self.is_multiplayer = false;
        self.lockstep = LockstepBuffer::new();
        true
    }

    pub(super) fn save_replay_file_impl(&self, abs_path: GString) -> bool {
        let Some(init) = &self.replay_init else {
            return false;
        };
        if self.replay_recorded.is_empty() {
            return false;
        }
        let file = LocalReplayFile {
            local: self.replay_local.clone(),
            init: init.clone(),
            turns: self.replay_recorded.clone(),
        };
        let Ok(bytes) = serde_json::to_vec(&file) else {
            return false;
        };
        let p = std::path::PathBuf::from(abs_path.to_string());
        if let Some(parent) = p.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        std::fs::write(p, bytes).is_ok()
    }

    pub(super) fn start_replay_file_impl(&mut self, abs_path: GString) -> bool {
        let Ok(bytes) = std::fs::read(abs_path.to_string()) else {
            return false;
        };
        let Ok(rep) = serde_json::from_slice::<LocalReplayFile>(&bytes) else {
            return false;
        };
        let mut world = SimWorld::new_local(&rep.init, &rep.local);
        world.reveal_map = RevealMap::AllVisible;
        let kf0 = world.clone();
        self.world = Some(world);
        self.local_player_id = 0;
        self.is_multiplayer = false;
        self.replay_mode = true;
        self.replay_playback_init = Some(rep.init);
        self.replay_playback_local = rep.local;
        self.replay_playback = rep.turns;
        self.replay_keyframes = vec![(0, kf0)];
        self.replay_cursor = 0;
        true
    }

    pub(super) fn step_replay_turn_impl(&mut self, steps: i32) -> bool {
        if !self.replay_mode {
            return false;
        }
        let Some(world) = &mut self.world else {
            return false;
        };
        let n = steps.clamp(1, 16) as usize;
        for _ in 0..n {
            if self.replay_cursor >= self.replay_playback.len() {
                return false;
            }
            let bundle = &self.replay_playback[self.replay_cursor];
            world.apply_turn(&bundle.commands);
            self.replay_cursor += 1;
            if self.replay_cursor.is_multiple_of(REPLAY_KEYFRAME_STRIDE)
                && self.replay_keyframes.len() < REPLAY_MAX_KEYFRAMES
                && !self
                    .replay_keyframes
                    .iter()
                    .any(|(t, _)| *t == self.replay_cursor)
            {
                self.replay_keyframes
                    .push((self.replay_cursor, world.clone()));
            }
        }
        self.replay_cursor < self.replay_playback.len()
    }

    pub(super) fn seek_replay_turn_impl(&mut self, target_turn: i32) -> bool {
        if !self.replay_mode {
            return false;
        }
        let Some(init) = self.replay_playback_init.clone() else {
            return false;
        };
        let target = usize::try_from(target_turn.max(0))
            .unwrap_or(0)
            .min(self.replay_playback.len());
        if target == self.replay_cursor {
            return true;
        }

        let mut world = if target > self.replay_cursor {
            match self.world.take() {
                Some(w) => w,
                None => {
                    let mut w = SimWorld::new_local(&init, &self.replay_playback_local);
                    w.reveal_map = RevealMap::AllVisible;
                    self.replay_cursor = 0;
                    w
                }
            }
        } else if let Some((kf_turn, kf_world)) = self
            .replay_keyframes
            .iter()
            .filter(|(t, _)| *t <= target)
            .max_by_key(|(t, _)| *t)
        {
            self.replay_cursor = *kf_turn;
            kf_world.clone()
        } else {
            let mut w = SimWorld::new_local(&init, &self.replay_playback_local);
            w.reveal_map = RevealMap::AllVisible;
            self.replay_cursor = 0;
            w
        };

        let jumped_many = target.abs_diff(self.replay_cursor) > 1;
        while self.replay_cursor < target {
            let bundle = &self.replay_playback[self.replay_cursor];
            world.apply_turn(&bundle.commands);
            self.replay_cursor += 1;
            if self.replay_cursor.is_multiple_of(REPLAY_KEYFRAME_STRIDE)
                && self.replay_keyframes.len() < REPLAY_MAX_KEYFRAMES
                && !self
                    .replay_keyframes
                    .iter()
                    .any(|(t, _)| *t == self.replay_cursor)
            {
                self.replay_keyframes
                    .push((self.replay_cursor, world.clone()));
            }
        }
        world.reveal_map = RevealMap::AllVisible;
        if jumped_many {
            world.recent_events.clear();
            world.recent_taunts.clear();
        }
        self.world = Some(world);
        true
    }

    pub(super) fn stop_replay_mode_impl(&mut self) {
        self.replay_mode = false;
        self.replay_playback_init = None;
        self.replay_playback_local = Default::default();
        self.replay_playback.clear();
        self.replay_keyframes.clear();
        self.replay_cursor = 0;
    }

    pub(super) fn is_replay_active_impl(&self) -> bool {
        self.replay_mode
    }

    pub(super) fn get_replay_progress_json_impl(&self) -> GString {
        let ticks_per_turn = self
            .replay_playback_init
            .as_ref()
            .map_or(4u64, |i| u64::from(i.ticks_per_turn.max(1)));
        let tps = aoe_sim::world::SIM_TICKS_PER_SECOND.max(1);
        let elapsed_secs = self
            .world
            .as_ref()
            .map_or((self.replay_cursor as u64 * ticks_per_turn) / tps, |w| {
                w.tick / tps
            });
        let total_secs = (self.replay_playback.len() as u64 * ticks_per_turn) / tps;
        GString::from(
            &serde_json::json!({
                "active": self.replay_mode,
                "turn": self.replay_cursor,
                "total": self.replay_playback.len(),
                "elapsed_secs": elapsed_secs,
                "total_secs": total_secs,
                "ticks_per_turn": ticks_per_turn,
                "ticks_per_sec": tps,
                "done": self.replay_mode && self.replay_cursor >= self.replay_playback.len(),
            })
            .to_string(),
        )
    }

    pub(super) fn has_recorded_replay_impl(&self) -> bool {
        self.replay_init.is_some() && !self.replay_recorded.is_empty()
    }
}
