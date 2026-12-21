//! Audio output: cpal when a device exists, otherwise a null sink.

use std::sync::{Arc, Mutex};

/// Output construction failure.
#[derive(Debug, thiserror::Error)]
pub enum OutputError {
    /// Device or host error.
    #[error("audio output error: {0}")]
    Device(String),
}

/// Shared render callback: fill interleaved stereo `f32` frames.
pub type RenderFn = Arc<Mutex<dyn FnMut(&mut [f32]) + Send>>;

/// Running output stream. Dropping it stops playback.
pub struct AudioOutput {
    _inner: OutputInner,
    /// Sample rate of the opened device, or the requested headless rate.
    pub sample_rate: u32,
    /// True when a real device is in use.
    pub device_active: bool,
}

enum OutputInner {
    Null,
    #[cfg(feature = "output")]
    Device {
        _stream: cpal::Stream,
    },
}

/// Headless sink used when no device is available or output is compiled out.
pub struct NullOutput;

/// Try to open the default output device. Falls back to a null sink so
/// headless Linux CI never fails for missing ALSA hardware.
pub fn open_output(render: RenderFn, preferred_rate: u32) -> Result<AudioOutput, OutputError> {
    #[cfg(feature = "output")]
    {
        match open_cpal(render.clone(), preferred_rate) {
            Ok(out) => return Ok(out),
            Err(_) => {
                // Fall through to the null sink.
            }
        }
    }
    let _ = render;
    Ok(AudioOutput {
        _inner: OutputInner::Null,
        sample_rate: preferred_rate.max(8_000),
        device_active: false,
    })
}

#[cfg(feature = "output")]
fn open_cpal(render: RenderFn, _preferred_rate: u32) -> Result<AudioOutput, OutputError> {
    use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};

    let host = cpal::default_host();
    let device = host
        .default_output_device()
        .ok_or_else(|| OutputError::Device("no default output device".into()))?;
    let config = device
        .default_output_config()
        .map_err(|e| OutputError::Device(e.to_string()))?;
    let sample_rate = config.sample_rate().0;
    let channels = config.channels() as usize;
    let sample_format = config.sample_format();
    let stream_config: cpal::StreamConfig = config.into();

    let err_fn = |err| {
        eprintln!("ulm audio stream error: {err}");
    };

    let stream = match sample_format {
        cpal::SampleFormat::F32 => {
            let render = render.clone();
            device.build_output_stream(
                &stream_config,
                move |data: &mut [f32], _| write_frames(data, channels, &render, |s| s),
                err_fn,
                None,
            )
        }
        cpal::SampleFormat::I16 => {
            let render = render.clone();
            device.build_output_stream(
                &stream_config,
                move |data: &mut [i16], _| {
                    write_frames(data, channels, &render, |s| {
                        (s.clamp(-1.0, 1.0) * i16::MAX as f32) as i16
                    })
                },
                err_fn,
                None,
            )
        }
        cpal::SampleFormat::U16 => {
            let render = render.clone();
            device.build_output_stream(
                &stream_config,
                move |data: &mut [u16], _| {
                    write_frames(data, channels, &render, |s| {
                        ((s.clamp(-1.0, 1.0) * 0.5 + 0.5) * u16::MAX as f32) as u16
                    })
                },
                err_fn,
                None,
            )
        }
        other => {
            return Err(OutputError::Device(format!(
                "unsupported sample format {other:?}"
            )))
        }
    }
    .map_err(|e| OutputError::Device(e.to_string()))?;

    stream
        .play()
        .map_err(|e| OutputError::Device(e.to_string()))?;

    Ok(AudioOutput {
        _inner: OutputInner::Device { _stream: stream },
        sample_rate,
        device_active: true,
    })
}

#[cfg(feature = "output")]
fn write_frames<T: Copy>(
    data: &mut [T],
    channels: usize,
    render: &RenderFn,
    convert: impl Fn(f32) -> T,
) {
    let frames = data.len() / channels.max(1);
    let mut stereo = vec![0.0f32; frames * 2];
    if let Ok(mut cb) = render.lock() {
        cb(&mut stereo);
    }
    for i in 0..frames {
        let l = stereo[i * 2];
        let r = stereo[i * 2 + 1];
        if channels == 1 {
            data[i] = convert((l + r) * 0.5);
        } else {
            data[i * channels] = convert(l);
            data[i * channels + 1] = convert(r);
            for ch in 2..channels {
                data[i * channels + ch] = convert(0.0);
            }
        }
    }
}
