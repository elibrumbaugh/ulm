//! In-place radix-2 FFT. Tiny, allocation-free after the caller provides buffers.

/// Forward FFT. `re` and `im` must be the same power-of-two length.
pub fn fft_radix2(re: &mut [f32], im: &mut [f32]) {
    let n = re.len();
    debug_assert_eq!(n, im.len());
    debug_assert!(n.is_power_of_two());

    // Bit-reversal permutation.
    let mut j = 0usize;
    for i in 1..n {
        let mut bit = n >> 1;
        while j & bit != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if i < j {
            re.swap(i, j);
            im.swap(i, j);
        }
    }

    let mut len = 2;
    while len <= n {
        let half = len / 2;
        let angle = -2.0 * std::f32::consts::PI / len as f32;
        let (wlen_im, wlen_re) = angle.sin_cos();
        for start in (0..n).step_by(len) {
            let mut wr = 1.0f32;
            let mut wi = 0.0f32;
            for k in 0..half {
                let even = start + k;
                let odd = even + half;
                let tr = wr * re[odd] - wi * im[odd];
                let ti = wr * im[odd] + wi * re[odd];
                re[odd] = re[even] - tr;
                im[odd] = im[even] - ti;
                re[even] += tr;
                im[even] += ti;
                let next_wr = wr * wlen_re - wi * wlen_im;
                wi = wr * wlen_im + wi * wlen_re;
                wr = next_wr;
            }
        }
        len <<= 1;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fft_of_impulse_is_flat() {
        let n = 16;
        let mut re = vec![0.0; n];
        let mut im = vec![0.0; n];
        re[0] = 1.0;
        fft_radix2(&mut re, &mut im);
        for i in 0..n {
            let mag = (re[i] * re[i] + im[i] * im[i]).sqrt();
            assert!((mag - 1.0).abs() < 1e-5, "bin {i} mag {mag}");
        }
    }

    #[test]
    fn fft_finds_bin_of_cosine() {
        let n = 64;
        let k = 5;
        let mut re: Vec<f32> = (0..n)
            .map(|i| (2.0 * std::f32::consts::PI * k as f32 * i as f32 / n as f32).cos())
            .collect();
        let mut im = vec![0.0; n];
        fft_radix2(&mut re, &mut im);
        let mut peak = 0usize;
        let mut peak_mag = 0.0;
        for i in 0..n / 2 {
            let mag = (re[i] * re[i] + im[i] * im[i]).sqrt();
            if mag > peak_mag {
                peak_mag = mag;
                peak = i;
            }
        }
        assert_eq!(peak, k);
    }
}
