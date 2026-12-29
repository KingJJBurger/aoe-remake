//! 100% deterministic RTS simulation core for the Age of Empires 1 remake.
//!
//! Architectural guarantees:
//! - Zero floating-point operations (`f32`/`f64`) anywhere in simulation logic.
//! - Zero non-deterministic collections (`HashMap`/`HashSet`).
//! - Canonical Blake3 `state_hash()` for lockstep cross-architecture parity (x86_64 <-> ARM64).

pub mod ai;
mod classic;
pub mod data;
pub mod entity;
pub mod fixed;
pub mod fog;
pub mod ids;
pub mod map;
pub mod research;
pub mod skirmish;
pub mod world;

pub use world::{
    RenderArtifact, RenderBuilding, RenderCorpse, RenderPlayerHud, RenderProjectile,
    RenderResource, RenderSnapshot, RenderUnit, SimWorld,
};

#[cfg(test)]
mod tests;
