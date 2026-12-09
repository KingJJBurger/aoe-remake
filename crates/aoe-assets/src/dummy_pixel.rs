//! Procedural crisp pixel-art placeholder provider (`ThemeId::PixelClassic`) for Phase 1–3.

use aoe_sim::ids::{SpriteId, TileTypeId};

use crate::{AssetError, AssetProvider, SpriteSurface, ThemeId};

/// Generates crisp, readable, legally clean placeholder pixel-art sprites and isometric tiles.
#[derive(Debug, Default, Clone)]
pub struct DummyPixelProvider;

impl DummyPixelProvider {
    #[must_use]
    pub const fn new() -> Self {
        Self
    }

    fn draw_iso_diamond(base: [u8; 3], border: [u8; 3], speckle: [u8; 3]) -> SpriteSurface {
        let mut s = SpriteSurface::new(64, 32, 32, 16);
        for y in 0..32u32 {
            let dy = (y as i32 - 16).abs();
            let half_w = 32 - dy * 2;
            if half_w <= 0 {
                continue;
            }
            let x_start = (32 - half_w) as u32;
            let x_end = (32 + half_w).min(64) as u32;
            for x in x_start..x_end {
                let is_edge = x == x_start || x + 1 == x_end;
                let col = if is_edge {
                    [border[0], border[1], border[2], 255]
                } else if (x * 13 + y * 7) % 19 == 0 {
                    [speckle[0], speckle[1], speckle[2], 255]
                } else {
                    [base[0], base[1], base[2], 255]
                };
                s.set_pixel(x, y, col);
            }
        }
        s
    }

    fn draw_rect(s: &mut SpriteSurface, x0: u32, y0: u32, w: u32, h: u32, col: [u8; 4]) {
        for y in y0..(y0 + h).min(s.height) {
            for x in x0..(x0 + w).min(s.width) {
                s.set_pixel(x, y, col);
            }
        }
    }
}

impl AssetProvider for DummyPixelProvider {
    fn theme_id(&self) -> ThemeId {
        ThemeId::PixelClassic
    }

    fn provider_name(&self) -> &'static str {
        "DummyPixelProvider (Classic Pixel Placeholder)"
    }

    fn load_tile(&self, tile: TileTypeId) -> Result<SpriteSurface, AssetError> {
        let surface = match tile {
            TileTypeId::Grass => {
                Self::draw_iso_diamond([92, 148, 66], [76, 126, 54], [108, 164, 78])
            }
            TileTypeId::Dirt => {
                Self::draw_iso_diamond([150, 120, 82], [128, 100, 68], [166, 134, 94])
            }
            TileTypeId::Sand => {
                Self::draw_iso_diamond([214, 194, 132], [190, 170, 112], [228, 208, 148])
            }
            TileTypeId::Water => {
                Self::draw_iso_diamond([42, 108, 176], [34, 92, 154], [62, 134, 204])
            }
            TileTypeId::ForestFloor => {
                Self::draw_iso_diamond([64, 112, 52], [52, 92, 42], [78, 128, 62])
            }
        };
        Ok(surface)
    }

    fn load_sprite(
        &self,
        sprite: SpriteId,
        team_rgb: Option<[u8; 3]>,
    ) -> Result<SpriteSurface, AssetError> {
        let team = team_rgb.unwrap_or([210, 210, 210]);
        let team_rgba = [team[0], team[1], team[2], 255];
        let outline = [24, 20, 18, 255];

        let surface = match sprite {
            // Units: 24x32 crisp pixel pawns with team-colored tunic/shield
            SpriteId::UnitVillager
            | SpriteId::UnitClubman
            | SpriteId::UnitAxeman
            | SpriteId::UnitBowman
            | SpriteId::UnitScout
            | SpriteId::UnitSwordsman
            | SpriteId::UnitCavalry => {
                let mut s = SpriteSurface::new(24, 32, 12, 28);
                // Shadow
                Self::draw_rect(&mut s, 6, 26, 12, 4, [0, 0, 0, 96]);
                // Legs
                Self::draw_rect(&mut s, 8, 20, 3, 7, [90, 65, 45, 255]);
                Self::draw_rect(&mut s, 13, 20, 3, 7, [90, 65, 45, 255]);
                // Tunic (team color) + dark outline
                Self::draw_rect(&mut s, 6, 11, 12, 10, outline);
                Self::draw_rect(&mut s, 7, 12, 10, 8, team_rgba);
                // Head
                Self::draw_rect(&mut s, 8, 4, 8, 7, outline);
                Self::draw_rect(&mut s, 9, 5, 6, 5, [232, 192, 152, 255]);
                // Distinct weapon accent
                if !matches!(sprite, SpriteId::UnitVillager) {
                    Self::draw_rect(&mut s, 18, 8, 3, 12, [195, 200, 210, 255]);
                }
                s
            }

            // Buildings: 64x64 isometric block silhouettes with team banners
            SpriteId::BuildingTownCenter
            | SpriteId::BuildingHouse
            | SpriteId::BuildingGranary
            | SpriteId::BuildingStoragePit
            | SpriteId::BuildingBarracks
            | SpriteId::BuildingArcheryRange
            | SpriteId::BuildingStable
            | SpriteId::BuildingWatchTower => {
                let mut s = SpriteSurface::new(64, 64, 32, 52);
                // Ground shadow
                Self::draw_rect(&mut s, 8, 46, 48, 12, [0, 0, 0, 90]);
                // Stone/Timber walls
                Self::draw_rect(&mut s, 10, 24, 44, 28, outline);
                Self::draw_rect(&mut s, 12, 26, 40, 24, [186, 154, 112, 255]);
                // Roof (team-colored trim)
                Self::draw_rect(&mut s, 6, 12, 52, 14, outline);
                Self::draw_rect(&mut s, 8, 14, 48, 10, team_rgba);
                // Doorway
                Self::draw_rect(&mut s, 26, 36, 12, 14, [64, 42, 26, 255]);
                s
            }

            // Resource nodes: 32x32 pixel art icons
            SpriteId::ResourceBerryBush => {
                let mut s = SpriteSurface::new(32, 32, 16, 26);
                Self::draw_rect(&mut s, 6, 10, 20, 16, [44, 118, 44, 255]);
                Self::draw_rect(&mut s, 10, 14, 3, 3, [215, 38, 60, 255]);
                Self::draw_rect(&mut s, 18, 12, 3, 3, [215, 38, 60, 255]);
                Self::draw_rect(&mut s, 14, 20, 3, 3, [215, 38, 60, 255]);
                s
            }
            SpriteId::ResourceTree => {
                let mut s = SpriteSurface::new(32, 40, 16, 36);
                Self::draw_rect(&mut s, 13, 22, 6, 14, [104, 68, 36, 255]);
                Self::draw_rect(&mut s, 5, 4, 22, 20, [36, 104, 42, 255]);
                Self::draw_rect(&mut s, 8, 6, 16, 12, [52, 136, 54, 255]);
                s
            }
            SpriteId::ResourceGoldMine => {
                let mut s = SpriteSurface::new(32, 32, 16, 26);
                Self::draw_rect(&mut s, 5, 12, 22, 14, [156, 118, 22, 255]);
                Self::draw_rect(&mut s, 8, 14, 16, 8, [242, 202, 52, 255]);
                s
            }
            SpriteId::ResourceStoneMine => {
                let mut s = SpriteSurface::new(32, 32, 16, 26);
                Self::draw_rect(&mut s, 5, 12, 22, 14, [112, 116, 122, 255]);
                Self::draw_rect(&mut s, 9, 14, 14, 8, [168, 174, 182, 255]);
                s
            }
        };

        Ok(surface)
    }
}
