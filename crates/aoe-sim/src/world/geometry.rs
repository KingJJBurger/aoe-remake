//! Integer geometry used by movement and placement.

/// Pure-integer deterministic `(dx, dy)` offset from angle in degrees (`0..360`) and radius `r`.
pub(super) const fn angle_to_offset(deg: i32, r: i32) -> (i32, i32) {
    // 16-sector integer cos/sin table scaled by 1000
    const TABLE: [(i32, i32); 16] = [
        (1000, 0),
        (924, 383),
        (707, 707),
        (383, 924),
        (0, 1000),
        (-383, 924),
        (-707, 707),
        (-924, 383),
        (-1000, 0),
        (-924, -383),
        (-707, -707),
        (-383, -924),
        (0, -1000),
        (383, -924),
        (707, -707),
        (924, -383),
    ];
    let idx = (((deg.rem_euclid(360)) * 16 + 180) / 360) as usize % 16;
    let (cx, sy) = TABLE[idx];
    ((cx * r) / 1000, (sy * r) / 1000)
}

/// Pure-integer square root for non-negative `i64`.
pub(super) const fn isqrt_i64(n: i64) -> i64 {
    if n <= 0 {
        return 0;
    }
    let mut x = n;
    let mut y = (x + 1) / 2;
    while y < x {
        x = y;
        y = i64::midpoint(x, n / x);
    }
    x
}
