use super::{BuildingKind, PlayerId, ResourceKind, SimWorld, TileCoord};

/// Finds a resource-adjacent spot for `StoragePit` (`SN 86`) or `Granary` (`SN 87`) when a `.PER` profile is active.
pub(super) fn find_dropoff_spot(
    world: &SimWorld,
    player_id: PlayerId,
    tc_tile: TileCoord,
    kind: BuildingKind,
    footprint: u8,
    personality: Option<&crate::skirmish::Personality>,
) -> Option<TileCoord> {
    let p = personality?;
    let (want_res, max_dist) = match kind {
        BuildingKind::StoragePit => (
            [ResourceKind::Gold, ResourceKind::Stone, ResourceKind::Wood].as_slice(),
            i32::from(p.storage_pit_max_dist?.min(50)),
        ),
        BuildingKind::Granary => (
            [ResourceKind::Food].as_slice(),
            i32::from(p.granary_max_dist?.min(50)),
        ),
        _ => return None,
    };
    let anchor_res = world
        .resources
        .values()
        .filter(|r| {
            r.remaining > 0
                && want_res.contains(&r.kind)
                && (kind != BuildingKind::Granary
                    || r.sprite == crate::ids::SpriteId::ResourceBerryBush)
                && (r.tile.x - tc_tile.x)
                    .abs()
                    .max((r.tile.y - tc_tile.y).abs())
                    <= max_dist
        })
        .min_by_key(|r| {
            let dx = r.tile.x - tc_tile.x;
            let dy = r.tile.y - tc_tile.y;
            (dx * dx + dy * dy, r.id)
        })?;
    find_build_spot_in_radius(world, player_id, anchor_res.tile, footprint, 6)
}

pub(super) fn find_explore_tile(
    world: &SimWorld,
    team: u8,
    anchor: TileCoord,
    naval: bool,
    seed: u64,
) -> Option<TileCoord> {
    let dirs = [
        (14, 0),
        (0, 14),
        (-14, 0),
        (0, -14),
        (12, 12),
        (-12, 12),
        (12, -12),
        (-12, -12),
        (24, 6),
        (-24, -6),
        (6, 24),
        (-6, -24),
    ];
    let start = (seed as usize) % dirs.len();
    for i in 0..dirs.len() {
        let (dx, dy) = dirs[(start + i) % dirs.len()];
        let cand = TileCoord::new(anchor.x + dx, anchor.y + dy);
        if !world.map.in_bounds(cand) {
            continue;
        }
        let passable = if naval {
            world.map.is_navigable(cand)
        } else {
            world.map.is_walkable(cand)
        };
        if passable && world.fog.visibility_at(team, cand) == crate::fog::FOG_UNEXPLORED {
            return Some(cand);
        }
    }
    None
}

pub(super) fn find_build_spot(
    world: &SimWorld,
    player_id: PlayerId,
    anchor: TileCoord,
    footprint: u8,
) -> Option<TileCoord> {
    find_build_spot_in_radius(world, player_id, anchor, footprint, 20)
}

pub(super) fn find_build_spot_in_radius(
    world: &SimWorld,
    player_id: PlayerId,
    anchor: TileCoord,
    footprint: u8,
    max_radius: i32,
) -> Option<TileCoord> {
    let offsets: [(i32, i32); 20] = [
        (2, 0),
        (-3, 0),
        (0, 2),
        (0, -3),
        (4, 2),
        (-4, 2),
        (2, 5),
        (-2, 5),
        (5, -2),
        (-5, -2),
        (0, -6),
        (6, 5),
        (-6, 5),
        (3, -5),
        (-7, -3),
        (7, 0),
        (8, 3),
        (-8, 3),
        (4, 8),
        (-4, -7),
    ];
    for (ox, oy) in offsets {
        if ox.abs().max(oy.abs()) > max_radius {
            continue;
        }
        let cand = TileCoord::new(anchor.x + ox, anchor.y + oy);
        if world.can_place_building_footprint(cand, footprint)
            && world.footprint_explored_by_player(player_id, cand, footprint)
            && !world.has_actor_in_footprint(cand, footprint)
        {
            return Some(cand);
        }
    }
    // On crowded or hilly maps the preferred sites can all be occupied.
    for r in 1_i32..=max_radius {
        for offset in -r..r {
            for (dx, dy) in [(offset, -r), (r, offset), (-offset, r), (-r, -offset)] {
                let tile = TileCoord::new(anchor.x + dx, anchor.y + dy);
                if world.can_place_building_footprint(tile, footprint)
                    && world.footprint_explored_by_player(player_id, tile, footprint)
                    && !world.has_actor_in_footprint(tile, footprint)
                {
                    return Some(tile);
                }
            }
        }
    }
    None
}

pub(super) fn find_dock_spot(
    world: &SimWorld,
    anchor: TileCoord,
    footprint: u8,
) -> Option<TileCoord> {
    for r in 4_i32..=24 {
        for dy in -r..=r {
            for dx in -r..=r {
                if dx.abs() != r && dy.abs() != r {
                    continue;
                }
                let cand = TileCoord::new(anchor.x + dx, anchor.y + dy);
                if world.map.can_place_dock(cand, footprint) {
                    return Some(cand);
                }
            }
        }
    }
    None
}
