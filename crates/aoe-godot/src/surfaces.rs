use super::*;

fn surface_to_dict(s: &SpriteSurface) -> VarDictionary {
    let mut dict = VarDictionary::new();
    dict.set("width", s.width as i32);
    dict.set("height", s.height as i32);
    dict.set("pivot_x", s.pivot_x);
    dict.set("pivot_y", s.pivot_y);
    dict.set("rgba", PackedByteArray::from(s.rgba.as_slice()));
    dict
}
impl AoeGameBridge {
    pub(super) fn get_active_theme_name_impl(&self) -> GString {
        self.assets.provider_name().into()
    }

    pub(super) fn get_tile_surface_impl(&self, tile_type_id: i32) -> VarDictionary {
        let tile = match tile_type_id {
            1 => TileTypeId::Dirt,
            2 => TileTypeId::Sand,
            3 => TileTypeId::Water,
            4 => TileTypeId::ForestFloor,
            5 => TileTypeId::Shallows,
            6 => TileTypeId::DeepWater,
            _ => TileTypeId::Grass,
        };
        match self.assets.load_tile(tile) {
            Ok(surface) => surface_to_dict(&surface),
            Err(_) => VarDictionary::new(),
        }
    }

    pub(super) fn get_sprite_surface_impl(
        &self,
        sprite_id: i32,
        r: i32,
        g: i32,
        b: i32,
    ) -> VarDictionary {
        let sprite = match sprite_id {
            100 => SpriteId::UnitVillager,
            101 => SpriteId::UnitClubman,
            102 => SpriteId::UnitAxeman,
            103 => SpriteId::UnitBowman,
            104 => SpriteId::UnitScout,
            105 => SpriteId::UnitSwordsman,
            106 => SpriteId::UnitCavalry,
            107 => SpriteId::UnitSlinger,
            108 => SpriteId::UnitHoplite,
            109 => SpriteId::UnitPriest,
            110 => SpriteId::UnitCatapult,
            111 => SpriteId::UnitBallista,
            112 => SpriteId::UnitCompositeBowman,
            113 => SpriteId::UnitChariot,
            114 => SpriteId::UnitChariotArcher,
            115 => SpriteId::UnitHorseArcher,
            116 => SpriteId::UnitWarElephant,
            117 => SpriteId::UnitFishingBoat,
            118 => SpriteId::UnitTradeBoat,
            119 => SpriteId::UnitWarGalley,
            120 => SpriteId::UnitTrireme,
            121 => SpriteId::UnitTransportShip,
            122 => SpriteId::UnitBigDaddy,
            123 => SpriteId::UnitPhotonMan,
            124 => SpriteId::UnitNukeTrooper,
            125 => SpriteId::UnitBigMomma,
            126 => SpriteId::UnitStormbilly,
            127 => SpriteId::UnitPow,
            128 => SpriteId::UnitSaintFrancis,
            129 => SpriteId::UnitDragonBird,
            130 => SpriteId::UnitLaserBear,
            131 => SpriteId::UnitCamelRider,
            132 => SpriteId::UnitElephantArcher,
            133 => SpriteId::UnitCatapultTrireme,
            200 => SpriteId::BuildingTownCenter,
            201 => SpriteId::BuildingHouse,
            202 => SpriteId::BuildingGranary,
            203 => SpriteId::BuildingStoragePit,
            204 => SpriteId::BuildingBarracks,
            205 => SpriteId::BuildingArcheryRange,
            206 => SpriteId::BuildingStable,
            207 => SpriteId::BuildingWatchTower,
            208 => SpriteId::BuildingMarket,
            209 => SpriteId::BuildingFarm,
            210 => SpriteId::BuildingStoneWall,
            211 => SpriteId::BuildingTemple,
            212 => SpriteId::BuildingAcademy,
            213 => SpriteId::BuildingSiegeWorkshop,
            214 => SpriteId::BuildingGovernmentCenter,
            215 => SpriteId::BuildingWonder,
            216 => SpriteId::BuildingDock,
            300 => SpriteId::ResourceBerryBush,
            301 => SpriteId::ResourceTree,
            302 => SpriteId::ResourceGoldMine,
            303 => SpriteId::ResourceStoneMine,
            304 => SpriteId::ResourceGazelle,
            305 => SpriteId::ResourceElephant,
            306 => SpriteId::ResourceFish,
            307 => SpriteId::ResourceFarmPlot,
            308 => SpriteId::MapArtifact,
            309 => SpriteId::ResourceLion,
            310 => SpriteId::ResourceTreeStump,
            311 => SpriteId::MapRuin,
            312 => SpriteId::Rubble,
            313 => SpriteId::ResourceCrocodile,
            314 => SpriteId::ResourceWhale,
            _ => SpriteId::UnitVillager,
        };
        let team = Some([r as u8, g as u8, b as u8]);
        match self.assets.load_sprite(sprite, team) {
            Ok(surface) => surface_to_dict(&surface),
            Err(_) => VarDictionary::new(),
        }
    }
}
