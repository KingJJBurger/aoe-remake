//! Deterministic fixed-point math for 100% cross-architecture (x86_64 <-> ARM64) lockstep parity.
//!
//! No `f32` or `f64` types are ever used inside `aoe-sim`.

use std::ops::{Add, AddAssign, Sub, SubAssign};

use aoe_protocol::sim_types::TileCoord;
use serde::{Deserialize, Serialize};

/// Scaling factor: `1000` raw units = `1.0` isometric tile.
pub const FIXED_SCALE: i64 = 1000;

/// Fixed-point scalar with 3 decimal places of precision (`1_000 == 1.0`).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub struct Fixed(pub i64);

impl Fixed {
    pub const ZERO: Self = Self(0);
    pub const ONE: Self = Self(FIXED_SCALE);
    pub const HALF: Self = Self(FIXED_SCALE / 2);

    #[must_use]
    pub const fn from_int(v: i32) -> Self {
        Self((v as i64) * FIXED_SCALE)
    }

    #[must_use]
    pub const fn from_milli(milli: i64) -> Self {
        Self(milli)
    }

    #[must_use]
    pub const fn raw(self) -> i64 {
        self.0
    }

    /// Floor to integer tile coordinate.
    #[must_use]
    pub const fn floor_int(self) -> i32 {
        self.0.div_euclid(FIXED_SCALE) as i32
    }

    #[must_use]
    pub const fn abs(self) -> Self {
        Self(self.0.abs())
    }

    #[must_use]
    pub const fn mul(self, rhs: Self) -> Self {
        Self(((self.0 as i128 * rhs.0 as i128) / FIXED_SCALE as i128) as i64)
    }

    #[must_use]
    pub const fn div(self, rhs: Self) -> Self {
        if rhs.0 == 0 {
            return Self::ZERO;
        }
        Self(((self.0 as i128 * FIXED_SCALE as i128) / rhs.0 as i128) as i64)
    }
}

impl Add for Fixed {
    type Output = Self;
    fn add(self, rhs: Self) -> Self::Output {
        Self(self.0 + rhs.0)
    }
}

impl AddAssign for Fixed {
    fn add_assign(&mut self, rhs: Self) {
        self.0 += rhs.0;
    }
}

impl Sub for Fixed {
    type Output = Self;
    fn sub(self, rhs: Self) -> Self::Output {
        Self(self.0 - rhs.0)
    }
}

impl SubAssign for Fixed {
    fn sub_assign(&mut self, rhs: Self) {
        self.0 -= rhs.0;
    }
}

/// Exact integer square root (`floor(sqrt(n))`), bit-exact across every CPU architecture.
#[must_use]
pub const fn isqrt_u128(n: u128) -> u128 {
    if n < 2 {
        return n;
    }
    let mut x = n;
    let mut y = x.div_ceil(2);
    while y < x {
        x = y;
        y = u128::midpoint(x, n / x);
    }
    x
}

/// 2D fixed-point position vector in isometric world tile-space.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub struct FixedVec2 {
    pub x: Fixed,
    pub y: Fixed,
}

impl FixedVec2 {
    #[must_use]
    pub const fn new(x: Fixed, y: Fixed) -> Self {
        Self { x, y }
    }

    /// Center of the given discrete tile (`x + 0.5, y + 0.5`).
    #[must_use]
    pub const fn tile_center(tile: TileCoord) -> Self {
        Self {
            x: Fixed::from_milli((tile.x as i64) * FIXED_SCALE + FIXED_SCALE / 2),
            y: Fixed::from_milli((tile.y as i64) * FIXED_SCALE + FIXED_SCALE / 2),
        }
    }

    #[must_use]
    pub const fn to_tile(self) -> TileCoord {
        TileCoord::new(self.x.floor_int(), self.y.floor_int())
    }

    /// Euclidean distance in `Fixed` milli-tiles.
    #[must_use]
    pub const fn distance(self, other: Self) -> Fixed {
        let dx = (other.x.0 as i128) - (self.x.0 as i128);
        let dy = (other.y.0 as i128) - (self.y.0 as i128);
        let dist_sq = (dx * dx + dy * dy) as u128;
        Fixed::from_milli(isqrt_u128(dist_sq) as i64)
    }

    /// Advances `self` toward `target` by at most `max_step`. Returns `(new_pos, arrived)`.
    #[must_use]
    pub const fn step_toward(self, target: Self, max_step: Fixed) -> (Self, bool) {
        let dx = target.x.0 - self.x.0;
        let dy = target.y.0 - self.y.0;
        let dist = self.distance(target);
        if dist.0 <= max_step.0 || dist.0 == 0 {
            return (target, true);
        }
        let step_x = ((dx as i128 * max_step.0 as i128) / dist.0 as i128) as i64;
        let step_y = ((dy as i128 * max_step.0 as i128) / dist.0 as i128) as i64;
        (
            Self {
                x: Fixed::from_milli(self.x.0 + step_x),
                y: Fixed::from_milli(self.y.0 + step_y),
            },
            false,
        )
    }
}
