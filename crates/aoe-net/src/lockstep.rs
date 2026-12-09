//! Deterministic client-side lockstep turn buffer and desync detector.

use std::collections::BTreeMap;

use aoe_protocol::sim_types::{TurnBundle, TurnNumber};
use aoe_sim::SimWorld;

/// Emitted when local `aoe-sim` diverges from the authoritative `aoe-server` hash.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DesyncDetected {
    pub turn: TurnNumber,
    pub local_hash: [u8; 32],
    pub server_hash: [u8; 32],
}

/// Buffers incoming authoritative `TurnBundle`s in order and steps a local `SimWorld`.
#[derive(Debug, Default)]
pub struct LockstepBuffer {
    pending: BTreeMap<TurnNumber, TurnBundle>,
    next_expected_turn: TurnNumber,
}

impl LockstepBuffer {
    #[must_use]
    pub const fn new() -> Self {
        Self {
            pending: BTreeMap::new(),
            next_expected_turn: 0,
        }
    }

    /// Inserts an authoritative bundle received from `aoe-server`.
    pub fn push_bundle(&mut self, bundle: TurnBundle) {
        if bundle.turn >= self.next_expected_turn {
            self.pending.insert(bundle.turn, bundle);
        }
    }

    /// Number of contiguous turns currently ready to execute.
    #[must_use]
    pub fn queued_count(&self) -> usize {
        self.pending.len()
    }

    #[must_use]
    pub const fn next_expected_turn(&self) -> TurnNumber {
        self.next_expected_turn
    }

    /// Advances `world` by all contiguous available turns and checks every turn's state hash.
    ///
    /// Returns `(turns_applied, optional_desync)`.
    pub fn drain_into(&mut self, world: &mut SimWorld) -> (u64, Option<DesyncDetected>) {
        let mut applied = 0u64;
        while let Some(bundle) = self.pending.remove(&self.next_expected_turn) {
            world.apply_turn(&bundle.commands);
            let local_hash = world.state_hash();
            self.next_expected_turn += 1;
            applied += 1;

            if local_hash != bundle.server_state_hash {
                return (
                    applied,
                    Some(DesyncDetected {
                        turn: bundle.turn,
                        local_hash,
                        server_hash: bundle.server_state_hash,
                    }),
                );
            }
        }
        (applied, None)
    }
}
