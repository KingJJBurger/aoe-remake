//! BYOA (Bring Your Own Assets) importer interface prepared for Milestone 4 (`genie-rs`).
//!
//! No copyrighted AoE 1 CD data is ever bundled in this repository.

use std::path::PathBuf;

use aoe_sim::ids::{SpriteId, TileTypeId};

use crate::{AssetError, AssetProvider, SpriteSurface, ThemeId};

/// Detected original CD edition for local BYOA import.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CdEdition {
    /// Age of Empires (1997) base game (`empires.dat`)
    Original1997,
    /// Age of Empires: The Rise of Rome / Gold Edition (`empires_x1.dat`)
    RiseOfRome,
}

/// Extension point for the M4 `genie-rs` `.drs`/`.slp`/`.dat` importer.
#[derive(Debug, Clone)]
pub struct GenieAssetProviderStub {
    pub cd_root: PathBuf,
}

impl GenieAssetProviderStub {
    #[must_use]
    pub const fn new(cd_root: PathBuf) -> Self {
        Self { cd_root }
    }

    /// Probes `cd_root` for `data/empires_x1.dat` or `data/empires.dat`.
    #[must_use]
    pub fn detect_edition(&self) -> Option<CdEdition> {
        if self.cd_root.join("data/empires_x1.dat").exists()
            || self.cd_root.join("DATA/EMPIRES_X1.DAT").exists()
        {
            Some(CdEdition::RiseOfRome)
        } else if self.cd_root.join("data/empires.dat").exists()
            || self.cd_root.join("DATA/EMPIRES.DAT").exists()
        {
            Some(CdEdition::Original1997)
        } else {
            None
        }
    }
}

impl AssetProvider for GenieAssetProviderStub {
    fn theme_id(&self) -> ThemeId {
        ThemeId::PixelClassic
    }

    fn provider_name(&self) -> &'static str {
        "GenieAssetProvider (BYOA Original CD Importer - M4)"
    }

    fn load_tile(&self, _tile: TileTypeId) -> Result<SpriteSurface, AssetError> {
        Err(AssetError::MissingOriginalAssets(self.cd_root.clone()))
    }

    fn load_sprite(
        &self,
        _sprite: SpriteId,
        _team_rgb: Option<[u8; 3]>,
    ) -> Result<SpriteSurface, AssetError> {
        Err(AssetError::MissingOriginalAssets(self.cd_root.clone()))
    }
}
