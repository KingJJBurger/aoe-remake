//! Procedural crisp pixel-art placeholder provider (`ThemeId::PixelClassic`) for fallback & classic mode.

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
            TileTypeId::Shallows => {
                Self::draw_iso_diamond([104, 152, 162], [86, 134, 144], [128, 174, 182])
            }
            TileTypeId::DeepWater => {
                Self::draw_iso_diamond([22, 62, 132], [16, 48, 112], [36, 84, 158])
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
            // Land Units
            SpriteId::UnitVillager
            | SpriteId::UnitClubman
            | SpriteId::UnitAxeman
            | SpriteId::UnitBowman
            | SpriteId::UnitScout
            | SpriteId::UnitSwordsman
            | SpriteId::UnitCavalry
            | SpriteId::UnitSlinger
            | SpriteId::UnitHoplite
            | SpriteId::UnitPriest
            | SpriteId::UnitCatapult
            | SpriteId::UnitBallista
            | SpriteId::UnitCompositeBowman
            | SpriteId::UnitChariot
            | SpriteId::UnitChariotArcher
            | SpriteId::UnitHorseArcher
            | SpriteId::UnitWarElephant
            | SpriteId::UnitCamelRider
            | SpriteId::UnitElephantArcher => {
                let mut s = SpriteSurface::new(24, 32, 12, 28);
                Self::draw_rect(&mut s, 6, 26, 12, 4, [0, 0, 0, 96]);
                Self::draw_rect(&mut s, 8, 20, 3, 7, [90, 65, 45, 255]);
                Self::draw_rect(&mut s, 13, 20, 3, 7, [90, 65, 45, 255]);
                Self::draw_rect(&mut s, 6, 11, 12, 10, outline);
                Self::draw_rect(&mut s, 7, 12, 10, 8, team_rgba);
                Self::draw_rect(&mut s, 8, 4, 8, 7, outline);
                Self::draw_rect(&mut s, 9, 5, 6, 5, [232, 192, 152, 255]);
                if matches!(sprite, SpriteId::UnitPriest) {
                    Self::draw_rect(&mut s, 18, 5, 2, 18, [235, 205, 60, 255]);
                } else if !matches!(sprite, SpriteId::UnitVillager) {
                    Self::draw_rect(&mut s, 18, 8, 3, 12, [195, 200, 210, 255]);
                }
                s
            }

            // Iconic 1997 Cheat Units (BigDaddy sports car, Photon Man, Nuke Trooper)
            SpriteId::UnitBigDaddy => {
                let mut s = SpriteSurface::new(36, 26, 18, 22);
                Self::draw_rect(&mut s, 3, 12, 30, 10, [18, 18, 22, 255]);
                Self::draw_rect(&mut s, 8, 7, 18, 7, [40, 44, 54, 255]);
                Self::draw_rect(&mut s, 12, 9, 10, 4, team_rgba);
                Self::draw_rect(&mut s, 6, 20, 6, 4, [12, 12, 12, 255]);
                Self::draw_rect(&mut s, 24, 20, 6, 4, [12, 12, 12, 255]);
                s
            }
            SpriteId::UnitPhotonMan
            | SpriteId::UnitNukeTrooper
            | SpriteId::UnitStormbilly
            | SpriteId::UnitSaintFrancis
            | SpriteId::UnitPow
            | SpriteId::UnitDragonBird
            | SpriteId::UnitLaserBear
            | SpriteId::UnitBigMomma => {
                let mut s = SpriteSurface::new(24, 32, 12, 28);
                let suit = match sprite {
                    SpriteId::UnitNukeTrooper => [235, 195, 120, 255],
                    SpriteId::UnitStormbilly => [130, 150, 225, 255],
                    SpriteId::UnitSaintFrancis => [248, 214, 96, 255],
                    SpriteId::UnitPow => [238, 175, 112, 255],
                    SpriteId::UnitDragonBird => [230, 96, 52, 255],
                    SpriteId::UnitLaserBear => [210, 72, 62, 255],
                    SpriteId::UnitBigMomma => [245, 245, 255, 255],
                    _ => [232, 240, 248, 255],
                };
                Self::draw_rect(&mut s, 8, 4, 8, 7, suit);
                Self::draw_rect(&mut s, 10, 6, 5, 3, [40, 220, 255, 255]);
                Self::draw_rect(&mut s, 7, 11, 10, 12, suit);
                Self::draw_rect(&mut s, 9, 13, 6, 6, team_rgba);
                Self::draw_rect(&mut s, 16, 13, 7, 3, [255, 70, 50, 255]);
                Self::draw_rect(&mut s, 8, 23, 3, 7, suit);
                Self::draw_rect(&mut s, 13, 23, 3, 7, suit);
                s
            }

            // Naval Ships
            SpriteId::UnitFishingBoat
            | SpriteId::UnitTradeBoat
            | SpriteId::UnitWarGalley
            | SpriteId::UnitTrireme
            | SpriteId::UnitTransportShip
            | SpriteId::UnitCatapultTrireme => {
                let mut s = SpriteSurface::new(40, 36, 20, 28);
                Self::draw_rect(&mut s, 4, 22, 32, 9, outline);
                Self::draw_rect(&mut s, 6, 23, 28, 7, [132, 86, 44, 255]);
                Self::draw_rect(&mut s, 19, 6, 2, 18, [96, 62, 32, 255]);
                Self::draw_rect(&mut s, 10, 8, 16, 11, [240, 234, 214, 255]);
                Self::draw_rect(&mut s, 13, 11, 10, 5, team_rgba);
                s
            }

            // Farm (walkable golden wheat plot)
            SpriteId::BuildingFarm | SpriteId::ResourceFarmPlot => {
                let mut s = SpriteSurface::new(64, 32, 32, 16);
                Self::draw_rect(&mut s, 10, 6, 44, 20, [186, 148, 52, 255]);
                for y in (8..24).step_by(4) {
                    Self::draw_rect(&mut s, 12, y, 40, 2, [222, 184, 72, 255]);
                }
                s
            }

            // Stone Wall
            SpriteId::BuildingStoneWall => {
                let mut s = SpriteSurface::new(32, 32, 16, 24);
                Self::draw_rect(&mut s, 6, 8, 20, 20, outline);
                Self::draw_rect(&mut s, 8, 10, 16, 16, [175, 170, 160, 255]);
                s
            }

            // Buildings
            SpriteId::BuildingTownCenter
            | SpriteId::BuildingHouse
            | SpriteId::BuildingGranary
            | SpriteId::BuildingStoragePit
            | SpriteId::BuildingBarracks
            | SpriteId::BuildingArcheryRange
            | SpriteId::BuildingStable
            | SpriteId::BuildingWatchTower
            | SpriteId::BuildingMarket
            | SpriteId::BuildingTemple
            | SpriteId::BuildingAcademy
            | SpriteId::BuildingSiegeWorkshop
            | SpriteId::BuildingGovernmentCenter
            | SpriteId::BuildingWonder
            | SpriteId::BuildingDock => {
                let mut s = SpriteSurface::new(64, 64, 32, 52);
                Self::draw_rect(&mut s, 8, 46, 48, 12, [0, 0, 0, 90]);
                Self::draw_rect(&mut s, 10, 24, 44, 28, outline);
                Self::draw_rect(&mut s, 12, 26, 40, 24, [186, 154, 112, 255]);
                Self::draw_rect(&mut s, 6, 12, 52, 14, outline);
                Self::draw_rect(&mut s, 8, 14, 48, 10, team_rgba);
                Self::draw_rect(&mut s, 26, 36, 12, 14, [64, 42, 26, 255]);
                s
            }

            // Resources & Wildlife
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
            SpriteId::ResourceTreeStump => {
                let mut s = SpriteSurface::new(24, 20, 12, 16);
                Self::draw_rect(&mut s, 7, 10, 10, 7, [98, 66, 38, 255]);
                Self::draw_rect(&mut s, 8, 8, 8, 3, [178, 138, 92, 255]);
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
            SpriteId::ResourceGazelle
            | SpriteId::ResourceElephant
            | SpriteId::ResourceLion
            | SpriteId::ResourceCrocodile => {
                let mut s = SpriteSurface::new(32, 32, 16, 26);
                let col = match sprite {
                    SpriteId::ResourceElephant => [126, 124, 130, 255],
                    SpriteId::ResourceLion => [206, 152, 58, 255],
                    SpriteId::ResourceCrocodile => [72, 122, 64, 255],
                    _ => [188, 138, 86, 255],
                };
                Self::draw_rect(&mut s, 6, 12, 20, 12, col);
                Self::draw_rect(&mut s, 22, 8, 6, 8, col);
                s
            }
            SpriteId::ResourceFish | SpriteId::ResourceWhale => {
                let mut s = SpriteSurface::new(32, 24, 16, 14);
                let col = if sprite == SpriteId::ResourceWhale {
                    [78, 110, 148, 255]
                } else {
                    [110, 195, 235, 255]
                };
                Self::draw_rect(&mut s, 6, 8, 20, 8, col);
                Self::draw_rect(&mut s, 10, 10, 12, 4, [215, 238, 250, 255]);
                s
            }
            SpriteId::MapArtifact | SpriteId::MapRuin | SpriteId::Rubble => {
                let mut s = SpriteSurface::new(32, 32, 16, 26);
                let col = match sprite {
                    SpriteId::MapRuin => [186, 178, 160, 255],
                    SpriteId::Rubble => [124, 114, 98, 255],
                    _ => [235, 192, 42, 255],
                };
                Self::draw_rect(&mut s, 8, 10, 16, 14, col);
                Self::draw_rect(&mut s, 12, 6, 8, 4, [230, 224, 200, 255]);
                s
            }
        };

        Ok(surface)
    }
}
