//! Channel mix to stereo plus linear sample-rate conversion.

/// Convert interleaved source frames to interleaved stereo at `dst_rate`.
pub fn to_stereo_resampled(
    input: &[f32],
    src_channels: usize,
    src_rate: u32,
    dst_rate: u32,
) -> Vec<f32> {
    let stereo = to_stereo(input, src_channels);
    if src_rate == 0 || dst_rate == 0 || src_rate == dst_rate {
        return stereo;
    }
    resample_linear_stereo(&stereo, src_rate, dst_rate)
}

/// Mix any channel count down or up to stereo.
pub fn to_stereo(input: &[f32], channels: usize) -> Vec<f32> {
    if channels == 0 {
        return Vec::new();
    }
    if channels == 2 {
        return input.to_vec();
    }
    let frames = input.len() / channels;
    let mut out = Vec::with_capacity(frames * 2);
    for frame in input.chunks_exact(channels) {
        if channels == 1 {
            out.push(frame[0]);
            out.push(frame[0]);
        } else {
            out.push(frame[0]);
            out.push(frame[1]);
        }
    }
    out
}

fn resample_linear_stereo(input: &[f32], src_rate: u32, dst_rate: u32) -> Vec<f32> {
    let src_frames = input.len() / 2;
    if src_frames == 0 {
        return Vec::new();
    }
    let dst_frames = ((src_frames as u64) * dst_rate as u64 / src_rate as u64) as usize;
    let mut out = Vec::with_capacity(dst_frames * 2);
    let ratio = src_rate as f32 / dst_rate as f32;
    for i in 0..dst_frames {
        let src_pos = i as f32 * ratio;
        let i0 = src_pos.floor() as usize;
        let i1 = (i0 + 1).min(src_frames - 1);
        let frac = src_pos - i0 as f32;
        for ch in 0..2 {
            let a = input[i0 * 2 + ch];
            let b = input[i1 * 2 + ch];
            out.push(a + (b - a) * frac);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mono_duplicates_to_stereo() {
        let out = to_stereo(&[0.5, -0.25], 1);
        assert_eq!(out, vec![0.5, 0.5, -0.25, -0.25]);
    }

    #[test]
    fn resample_changes_length() {
        let input = vec![0.0, 0.0, 1.0, 1.0, 0.0, 0.0, -1.0, -1.0];
        let out = resample_linear_stereo(&input, 4, 8);
        assert_eq!(out.len(), 16);
    }
}
