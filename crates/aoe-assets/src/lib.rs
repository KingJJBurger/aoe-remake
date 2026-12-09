//! Asset & ThemePack abstraction layer (`AssetProvider`, `DummyPixelProvider`, future `GenieAssetProvider`).
//!
//! Strictly separates visual presentation from `aoe-sim` determinism:
//! - Phase 1 (now): Crisp procedural pixel-art via `DummyPixelProvider` (`ThemeId::PixelClassic`).
//! - Phase 4 (M4): Local BYOA CD importer via `GenieAssetProvider` (`genie-rs` `.drs`/`.slp`/`.dat`).
//! - Phase 6 (M6): Drop-in `ThemeId::Enhanced` theme pack compatible in the same multiplayer match.

pub mod dummy_pixel;
pub mod genie_stub;

use std::path::PathBuf;

use aoe_sim::ids::{SoundId, SpriteId, TileTypeId};
use serde::{Deserialize, Serialize};
use thiserror::Error;

pub use dummy_pixel::DummyPixelProvider;
pub use genie_stub::{CdEdition, GenieAssetProviderStub};

/// Selectable visual theme pack (client-side only; zero effect on multiplayer determinism).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ThemeId {
    /// Original crisp pixel-art aesthetic (Nearest-Neighbor scaling).
    PixelClassic,
    /// Future M6 Enhanced pack (HD sprites, soft shadows, modern HUD).
    Enhanced,
}

/// Raw RGBA8 sprite or isometric tile surface ready for upload to any renderer (Godot, SDL3, etc.).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpriteSurface {
    pub width: u32,
    pub height: u32,
    pub pivot_x: i32,
    pub pivot_y: i32,
    /// `width * height * 4` bytes in RGBA8 order.
    pub rgba: Vec<u8>,
}

impl SpriteSurface {
    #[must_use]
    pub fn new(width: u32, height: u32, pivot_x: i32, pivot_y: i32) -> Self {
        Self {
            width,
            height,
            pivot_x,
            pivot_y,
            rgba: vec![0; (width as usize) * (height as usize) * 4],
        }
    }

    pub fn set_pixel(&mut self, x: u32, y: u32, color: [u8; 4]) {
        if x < self.width && y < self.height {
            let idx = ((y as usize) * (self.width as usize) + (x as usize)) * 4;
            self.rgba[idx..idx + 4].copy_from_slice(&color);
        }
    }
}

/// Asset loading errors.
#[derive(Debug, Error)]
pub enum AssetError {
    #[error("theme `{0:?}` is not yet installed or implemented")]
    ThemeUnavailable(ThemeId),
    #[error("original AoE 1 CD assets not found at {0}")]
    MissingOriginalAssets(PathBuf),
    #[error("sprite `{0:?}` not found in active theme")]
    MissingSprite(SpriteId),
}

/// Core trait implemented by every asset/theme provider.
pub trait AssetProvider: Send + Sync {
    /// Active visual theme identifier.
    fn theme_id(&self) -> ThemeId;

    /// Human-readable provider name.
    fn provider_name(&self) -> &'static str;

    /// Loads an isometric ground tile surface (classic 64x32 diamond in pixel mode).
    fn load_tile(&self, tile: TileTypeId) -> Result<SpriteSurface, AssetError>;

    /// Loads an entity/building/resource sprite, optionally tinted with a player's team color.
    fn load_sprite(
        &self,
        sprite: SpriteId,
        team_rgb: Option<[u8; 3]>,
    ) -> Result<SpriteSurface, AssetError>;

    /// Resolves an optional audio asset path for `sound`.
    fn resolve_sound_path(&self, _sound: SoundId) -> Option<PathBuf> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dummy_pixel_provider_generates_valid_tiles_and_sprites() {
        let provider = DummyPixelProvider::new();
        assert_eq!(provider.theme_id(), ThemeId::PixelClassic);

        let grass = provider.load_tile(TileTypeId::Grass).expect("grass tile");
        assert_eq!(grass.width, 64);
        assert_eq!(grass.height, 32);
        assert_eq!(grass.rgba.len(), 64 * 32 * 4);

        let villager = provider
            .load_sprite(SpriteId::UnitVillager, Some([40, 100, 220]))
            .expect("villager sprite");
        assert_eq!(villager.width, 24);
        assert_eq!(villager.height, 32);
        assert!(villager.rgba.iter().any(|&b| b > 0));
    }

    #[test]
    fn genie_stub_reports_missing_cd_cleanly() {
        let stub = GenieAssetProviderStub::new(PathBuf::from("/nonexistent/aoe_cd"));
        assert!(stub.detect_edition().is_none());
        let err = stub.load_tile(TileTypeId::Grass).unwrap_err();
        assert!(matches!(err, AssetError::MissingOriginalAssets(_)));
    }
}
