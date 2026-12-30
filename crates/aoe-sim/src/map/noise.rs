//! Fixed-point gradient noise shared by the map generators.

use rand_chacha::ChaCha8Rng;
use rand_core::RngCore;

/// Fixed-point unit scale for Perlin noise (`1024 == 1.0`).
pub(super) const NOISE_SHIFT: u32 = 10;
const NOISE_ONE: i64 = 1 << NOISE_SHIFT;
const NOISE_MASK: i64 = NOISE_ONE - 1;

/// 16 isotropic unit gradient vectors scaled by 1024 (`round(1024 * cos/sin(k * 2pi/16))`).
pub(super) const GRADS_16: [(i64, i64); 16] = [
    (1024, 0),
    (946, 392),
    (724, 724),
    (392, 946),
    (0, 1024),
    (-392, 946),
    (-724, 724),
    (-946, 392),
    (-1024, 0),
    (-946, -392),
    (-724, -724),
    (-392, -946),
    (0, -1024),
    (392, -946),
    (724, -724),
    (946, -392),
];

/// Pure-integer deterministic 2D Gradient Perlin Noise with quintic smoothstep interpolation
/// and per-layer random domain offset so no two seeds ever share lattice alignment.
#[derive(Debug, Clone)]
pub struct Perlin2D {
    perm: [u8; 512],
    offset_x: i64,
    offset_y: i64,
}

impl Perlin2D {
    /// Constructs a seeded permutation table + random lattice offset from `rng`.
    #[must_use]
    pub fn from_rng(rng: &mut ChaCha8Rng) -> Self {
        let mut p = [0u8; 256];
        for (i, slot) in p.iter_mut().enumerate() {
            *slot = i as u8;
        }
        for i in (1..256).rev() {
            let j = (rng.next_u32() as usize) % (i + 1);
            p.swap(i, j);
        }
        let mut perm = [0u8; 512];
        perm[..256].copy_from_slice(&p);
        perm[256..].copy_from_slice(&p);
        let offset_x = i64::from(rng.next_u32() & 0xFFFF);
        let offset_y = i64::from(rng.next_u32() & 0xFFFF);
        Self {
            perm,
            offset_x,
            offset_y,
        }
    }

    /// Classic Ken Perlin quintic fade `6t^5 - 15t^4 + 10t^3` in fixed-point (`t in 0..=1024`).
    #[must_use]
    const fn fade(t: i64) -> i64 {
        let t128 = t as i128;
        let t2 = (t128 * t128) >> NOISE_SHIFT;
        let t3 = (t2 * t128) >> NOISE_SHIFT;
        let poly = 6 * t2 - 15 * t128 + 10 * (NOISE_ONE as i128);
        ((t3 * poly) >> NOISE_SHIFT) as i64
    }

    #[must_use]
    const fn lerp(a: i64, b: i64, t: i64) -> i64 {
        a + (((b - a) as i128 * (t as i128)) >> NOISE_SHIFT) as i64
    }

    #[must_use]
    fn grad_dot(&self, ix: i32, iy: i32, fx: i64, fy: i64) -> i64 {
        let h_x = (ix.rem_euclid(256)) as usize;
        let h_y = (iy.rem_euclid(256)) as usize;
        let hash = self.perm[usize::from(self.perm[h_x]) + h_y] & 15;
        let (gx, gy) = GRADS_16[usize::from(hash)];
        ((i128::from(gx) * i128::from(fx) + i128::from(gy) * i128::from(fy)) >> NOISE_SHIFT) as i64
    }

    /// Samples single-octave 2D Perlin noise at fixed-point coordinates `(x_fp, y_fp)` (`1024 == 1.0`).
    #[must_use]
    pub fn sample_fp(&self, x_fp: i64, y_fp: i64) -> i64 {
        let xi = (x_fp >> NOISE_SHIFT) as i32;
        let yi = (y_fp >> NOISE_SHIFT) as i32;
        let xf = x_fp & NOISE_MASK;
        let yf = y_fp & NOISE_MASK;

        let u = Self::fade(xf);
        let v = Self::fade(yf);

        let aa = self.grad_dot(xi, yi, xf, yf);
        let ba = self.grad_dot(xi + 1, yi, xf - NOISE_ONE, yf);
        let ab = self.grad_dot(xi, yi + 1, xf, yf - NOISE_ONE);
        let bb = self.grad_dot(xi + 1, yi + 1, xf - NOISE_ONE, yf - NOISE_ONE);

        let x1 = Self::lerp(aa, ba, u);
        let x2 = Self::lerp(ab, bb, u);
        Self::lerp(x1, x2, v)
    }

    /// Multi-octave Fractal Brownian Motion (fBm) at tile `(x, y)` normalized to `[-1000, 1000]`.
    #[must_use]
    pub fn fbm(&self, x: i32, y: i32, period_tiles: i32, octaves: u8) -> i64 {
        let period = i64::from(period_tiles.max(2));
        let mut amp: i64 = 1000;
        let mut freq: i64 = 1;
        let mut total: i64 = 0;
        let mut norm: i64 = 0;

        for oct in 0..octaves.clamp(1, 6) {
            let ox = self.offset_x + i64::from(oct) * 317;
            let oy = self.offset_y + i64::from(oct) * 521;
            let x_fp = ((i64::from(x) * freq * NOISE_ONE) / period) + ox;
            let y_fp = ((i64::from(y) * freq * NOISE_ONE) / period) + oy;
            let n = self.sample_fp(x_fp, y_fp);
            total += (n * amp) >> NOISE_SHIFT;
            norm += amp;
            amp /= 2;
            freq *= 2;
        }
        if norm == 0 {
            0
        } else {
            ((total * 1000) / norm).clamp(-1000, 1000)
        }
    }
}
