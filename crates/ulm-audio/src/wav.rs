//! Tiny PCM WAV writer used by tests and fixtures. Not a general encoder.

use std::fs::File;
use std::io::{self, Write};
use std::path::Path;

/// Write a 16-bit stereo sine WAV. Useful for headless tests without shipping audio.
pub fn write_sine_wav(
    path: &Path,
    sample_rate: u32,
    duration_secs: f32,
    freq_hz: f32,
) -> io::Result<()> {
    let frames = (sample_rate as f32 * duration_secs).round() as u32;
    let mut pcm = Vec::with_capacity(frames as usize * 4);
    for i in 0..frames {
        let t = i as f32 / sample_rate as f32;
        let s = (2.0 * std::f32::consts::PI * freq_hz * t).sin();
        let v = (s * 0.5 * i16::MAX as f32) as i16;
        pcm.extend_from_slice(&v.to_le_bytes());
        pcm.extend_from_slice(&v.to_le_bytes());
    }
    write_pcm16_wav(path, sample_rate, 2, &pcm)
}

/// Write interleaved little-endian PCM16.
pub fn write_pcm16_wav(path: &Path, sample_rate: u32, channels: u16, pcm: &[u8]) -> io::Result<()> {
    let mut f = File::create(path)?;
    let data_len = pcm.len() as u32;
    let byte_rate = sample_rate * channels as u32 * 2;
    let block_align = channels * 2;
    f.write_all(b"RIFF")?;
    f.write_all(&(36 + data_len).to_le_bytes())?;
    f.write_all(b"WAVE")?;
    f.write_all(b"fmt ")?;
    f.write_all(&16u32.to_le_bytes())?;
    f.write_all(&1u16.to_le_bytes())?;
    f.write_all(&channels.to_le_bytes())?;
    f.write_all(&sample_rate.to_le_bytes())?;
    f.write_all(&byte_rate.to_le_bytes())?;
    f.write_all(&block_align.to_le_bytes())?;
    f.write_all(&16u16.to_le_bytes())?;
    f.write_all(b"data")?;
    f.write_all(&data_len.to_le_bytes())?;
    f.write_all(pcm)?;
    Ok(())
}
