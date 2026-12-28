//! Standalone spectrum / oscilloscope analyzer for companion PCM.

use std::ptr;
use ulm_dsp::{Oscilloscope, SpectrumAnalyzer, VuMeter};

/// Opaque analyzer handle used by companion audio taps.
pub struct UlmAnalyzer {
    spectrum: SpectrumAnalyzer,
    scope: Oscilloscope,
    vu: VuMeter,
    sample_rate: f32,
}

/// Create a companion analyzer. Returns null on failure.
#[no_mangle]
pub extern "C" fn ulm_analyzer_create() -> *mut UlmAnalyzer {
    match SpectrumAnalyzer::new(512) {
        Ok(spectrum) => Box::into_raw(Box::new(UlmAnalyzer {
            spectrum,
            scope: Oscilloscope::new(76),
            vu: VuMeter::new(48_000.0),
            sample_rate: 48_000.0,
        })),
        Err(_) => ptr::null_mut(),
    }
}

/// Destroy an analyzer created by [`ulm_analyzer_create`].
#[no_mangle]
pub unsafe extern "C" fn ulm_analyzer_destroy(analyzer: *mut UlmAnalyzer) {
    if !analyzer.is_null() {
        drop(Box::from_raw(analyzer));
    }
}

/// Push interleaved PCM. `channels` is typically 1 or 2.
#[no_mangle]
pub unsafe extern "C" fn ulm_analyzer_push(
    analyzer: *mut UlmAnalyzer,
    samples: *const f32,
    frames: usize,
    channels: u32,
    sample_rate: u32,
) {
    let Some(analyzer) = analyzer.as_mut() else {
        return;
    };
    if samples.is_null() || frames == 0 || channels == 0 {
        return;
    }
    if sample_rate > 0 {
        analyzer.sample_rate = sample_rate as f32;
        analyzer.vu.set_sample_rate(sample_rate as f32);
    }
    let count = frames.saturating_mul(channels as usize);
    let slice = std::slice::from_raw_parts(samples, count);
    analyzer.spectrum.push_interleaved(slice, channels as usize);
    analyzer.scope.push_interleaved(slice, channels as usize);
    analyzer.vu.push_interleaved(slice, channels as usize);
}

/// Write up to `bands` spectrum bars in `0.0..=1.0`. Returns the number written.
#[no_mangle]
pub unsafe extern "C" fn ulm_analyzer_spectrum(
    analyzer: *mut UlmAnalyzer,
    out: *mut f32,
    bands: usize,
) -> usize {
    let Some(analyzer) = analyzer.as_mut() else {
        return 0;
    };
    if out.is_null() || bands == 0 {
        return 0;
    }
    let bars = analyzer.spectrum.bars(bands, analyzer.sample_rate);
    let n = bars.len().min(bands);
    ptr::copy_nonoverlapping(bars.as_ptr(), out, n);
    n
}

/// Write 4 VU values: left RMS, right RMS, left peak, right peak in `0.0..=1.0`.
#[no_mangle]
pub unsafe extern "C" fn ulm_analyzer_vu(
    analyzer: *mut UlmAnalyzer,
    out: *mut f32,
    count: usize,
) -> usize {
    let Some(analyzer) = analyzer.as_mut() else {
        return 0;
    };
    if out.is_null() || count == 0 {
        return 0;
    }
    let levels = analyzer.vu.levels();
    let values = [
        levels.left_rms,
        levels.right_rms,
        levels.left_peak,
        levels.right_peak,
    ];
    let n = values.len().min(count);
    ptr::copy_nonoverlapping(values.as_ptr(), out, n);
    n
}

/// Write up to `count` oscilloscope samples. Returns the number written.
#[no_mangle]
pub unsafe extern "C" fn ulm_analyzer_oscilloscope(
    analyzer: *mut UlmAnalyzer,
    out: *mut f32,
    count: usize,
) -> usize {
    let Some(analyzer) = analyzer.as_mut() else {
        return 0;
    };
    if out.is_null() || count == 0 {
        return 0;
    }
    let samples = analyzer.scope.snapshot();
    let n = samples.len().min(count);
    ptr::copy_nonoverlapping(samples.as_ptr(), out, n);
    n
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn analyzer_push_feeds_spectrum_and_scope() {
        unsafe {
            let analyzer = ulm_analyzer_create();
            assert!(!analyzer.is_null());
            let frames = 512;
            let mut pcm = vec![0.0f32; frames * 2];
            for i in 0..frames {
                let sample = (i as f32 * 0.2).sin() * 0.7;
                pcm[i * 2] = sample;
                pcm[i * 2 + 1] = sample;
            }
            ulm_analyzer_push(analyzer, pcm.as_ptr(), frames, 2, 48_000);
            let mut bars = vec![0.0f32; 8];
            assert_eq!(ulm_analyzer_spectrum(analyzer, bars.as_mut_ptr(), 8), 8);
            assert!(bars.iter().any(|b| *b > 0.01));
            let mut scope = vec![0.0f32; 16];
            assert_eq!(
                ulm_analyzer_oscilloscope(analyzer, scope.as_mut_ptr(), 16),
                16
            );
            let mut vu = vec![0.0f32; 4];
            assert_eq!(ulm_analyzer_vu(analyzer, vu.as_mut_ptr(), 4), 4);
            assert!(vu[0] > 0.01);
            ulm_analyzer_destroy(analyzer);
            ulm_analyzer_destroy(ptr::null_mut());
            assert_eq!(
                ulm_analyzer_spectrum(ptr::null_mut(), bars.as_mut_ptr(), 8),
                0
            );
        }
    }
}
