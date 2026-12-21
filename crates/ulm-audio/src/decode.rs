//! Symphonia decoder wrapper.

use crate::replaygain::{self, ReplayGain};
use std::fs::File;
use std::path::{Path, PathBuf};
use symphonia::core::audio::{AudioBufferRef, SampleBuffer, SignalSpec};
use symphonia::core::codecs::{Decoder as SymDecoder, DecoderOptions, CODEC_TYPE_NULL};
use symphonia::core::errors::Error as SymError;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::{MetadataOptions, StandardTagKey};
use symphonia::core::probe::Hint;
use symphonia::core::units::Time;

/// Decode failure.
#[derive(Debug, thiserror::Error)]
pub enum DecodeError {
    /// I/O error opening or reading the file.
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    /// Container or codec error.
    #[error("decode error: {0}")]
    Symphonia(String),
    /// File has no usable audio track.
    #[error("no audio track in {0}")]
    NoTrack(PathBuf),
}

impl From<SymError> for DecodeError {
    fn from(value: SymError) -> Self {
        DecodeError::Symphonia(value.to_string())
    }
}

/// Static information about an opened track.
#[derive(Clone, Debug)]
pub struct TrackInfo {
    /// Source path.
    pub path: PathBuf,
    /// Sample rate in Hz.
    pub sample_rate: u32,
    /// Channel count.
    pub channels: usize,
    /// Duration in seconds, if known.
    pub duration_secs: Option<f64>,
    /// Codec name for display.
    pub codec: String,
    /// Title tag, if present.
    pub title: Option<String>,
    /// Artist tag, if present.
    pub artist: Option<String>,
    /// ReplayGain tags.
    pub replay_gain: ReplayGain,
}

/// Streaming decoder that yields interleaved `f32` frames at the source rate.
pub struct Decoder {
    format: Box<dyn FormatReader>,
    decoder: Box<dyn SymDecoder>,
    track_id: u32,
    spec: SignalSpec,
    info: TrackInfo,
    leftover: Vec<f32>,
    leftover_pos: usize,
    eof: bool,
    frames_emitted: u64,
}

impl Decoder {
    /// Open a file and prepare the default audio track.
    pub fn open(path: impl AsRef<Path>) -> Result<Self, DecodeError> {
        let path = path.as_ref();
        let file = File::open(path)?;
        let mss = MediaSourceStream::new(Box::new(file), Default::default());
        let mut hint = Hint::new();
        if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
            hint.with_extension(ext);
        }

        let format_opts = FormatOptions {
            enable_gapless: true,
            ..Default::default()
        };
        let metadata_opts = MetadataOptions::default();
        let mut probed = symphonia::default::get_probe()
            .format(&hint, mss, &format_opts, &metadata_opts)
            .map_err(|e| DecodeError::Symphonia(e.to_string()))?;

        let mut tags = collect_tags(&mut probed.format, probed.metadata.get());

        let track = probed
            .format
            .tracks()
            .iter()
            .find(|t| t.codec_params.codec != CODEC_TYPE_NULL)
            .ok_or_else(|| DecodeError::NoTrack(path.to_path_buf()))?;
        let track_id = track.id;
        let codec_params = track.codec_params.clone();

        let mut decoder = symphonia::default::get_codecs()
            .make(&codec_params, &DecoderOptions::default())
            .map_err(|e| DecodeError::Symphonia(e.to_string()))?;

        // Decode one packet so we know the actual spec (some codecs only
        // reveal rate/channels after the first frame).
        let mut spec = SignalSpec::new(
            codec_params.sample_rate.unwrap_or(44_100),
            codec_params
                .channels
                .unwrap_or(symphonia::core::audio::Channels::FRONT_LEFT),
        );
        let mut leftover = Vec::new();
        let mut eof = false;
        loop {
            match probed.format.next_packet() {
                Ok(packet) => {
                    if packet.track_id() != track_id {
                        continue;
                    }
                    match decoder.decode(&packet) {
                        Ok(buf) => {
                            spec = *buf.spec();
                            leftover = buffer_to_interleaved(buf);
                            break;
                        }
                        Err(SymError::DecodeError(_)) => continue,
                        Err(e) => return Err(e.into()),
                    }
                }
                Err(SymError::IoError(err)) if err.kind() == std::io::ErrorKind::UnexpectedEof => {
                    eof = true;
                    break;
                }
                Err(e) => return Err(e.into()),
            }
        }

        // Tags can arrive after probe; refresh.
        tags.extend(collect_tags(&mut probed.format, None));
        let replay_gain = replaygain::from_tags(&tags);
        let title = tag_value(&tags, &["TITLE", "TIT2", "TRACKTITLE"]);
        let artist = tag_value(&tags, &["ARTIST", "TPE1", "TRACKARTIST"]);

        let duration_secs = codec_params
            .n_frames
            .and_then(|frames| {
                codec_params.time_base.map(|tb| {
                    let t = tb.calc_time(frames);
                    t.seconds as f64 + t.frac
                })
            })
            .or_else(|| {
                codec_params
                    .n_frames
                    .zip(codec_params.sample_rate)
                    .map(|(frames, rate)| frames as f64 / rate as f64)
            });

        let codec = format!("{:?}", codec_params.codec);

        let info = TrackInfo {
            path: path.to_path_buf(),
            sample_rate: spec.rate,
            channels: spec.channels.count(),
            duration_secs,
            codec,
            title,
            artist,
            replay_gain,
        };

        Ok(Self {
            format: probed.format,
            decoder,
            track_id,
            spec,
            info,
            leftover,
            leftover_pos: 0,
            eof,
            frames_emitted: 0,
        })
    }

    /// Track information.
    pub fn info(&self) -> &TrackInfo {
        &self.info
    }

    /// Current playback position in seconds, based on frames emitted.
    pub fn position_secs(&self) -> f64 {
        if self.info.sample_rate == 0 {
            0.0
        } else {
            self.frames_emitted as f64 / self.info.sample_rate as f64
        }
    }

    /// Fill `out` with interleaved source samples. Returns frames written.
    /// `out.len()` must be a multiple of channel count.
    pub fn read_interleaved(&mut self, out: &mut [f32]) -> Result<usize, DecodeError> {
        let channels = self.info.channels.max(1);
        let want_frames = out.len() / channels;
        let mut written = 0usize;

        while written < want_frames {
            if self.leftover_pos < self.leftover.len() {
                let remain_frames = (self.leftover.len() - self.leftover_pos) / channels;
                let take = remain_frames.min(want_frames - written);
                let src = self.leftover_pos;
                let dst = written * channels;
                let count = take * channels;
                out[dst..dst + count].copy_from_slice(&self.leftover[src..src + count]);
                self.leftover_pos += count;
                written += take;
                continue;
            }
            if self.eof {
                break;
            }
            self.refill()?;
        }

        self.frames_emitted += written as u64;
        Ok(written)
    }

    /// Seek to `seconds` from the start. Accurate mode is used when possible.
    pub fn seek(&mut self, seconds: f64) -> Result<(), DecodeError> {
        let seconds = seconds.max(0.0);
        let time = Time::from(seconds);
        self.format
            .seek(
                SeekMode::Accurate,
                SeekTo::Time {
                    time,
                    track_id: Some(self.track_id),
                },
            )
            .map_err(|e| DecodeError::Symphonia(e.to_string()))?;
        self.decoder.reset();
        self.leftover.clear();
        self.leftover_pos = 0;
        self.eof = false;
        self.frames_emitted = (seconds * self.info.sample_rate as f64).round() as u64;
        Ok(())
    }

    fn refill(&mut self) -> Result<(), DecodeError> {
        loop {
            match self.format.next_packet() {
                Ok(packet) => {
                    if packet.track_id() != self.track_id {
                        continue;
                    }
                    match self.decoder.decode(&packet) {
                        Ok(buf) => {
                            self.spec = *buf.spec();
                            self.leftover = buffer_to_interleaved(buf);
                            self.leftover_pos = 0;
                            if !self.leftover.is_empty() {
                                return Ok(());
                            }
                        }
                        Err(SymError::DecodeError(_)) => continue,
                        Err(SymError::ResetRequired) => {
                            self.decoder.reset();
                            continue;
                        }
                        Err(e) => return Err(e.into()),
                    }
                }
                Err(SymError::IoError(err)) if err.kind() == std::io::ErrorKind::UnexpectedEof => {
                    self.eof = true;
                    self.leftover.clear();
                    self.leftover_pos = 0;
                    return Ok(());
                }
                Err(SymError::ResetRequired) => {
                    self.decoder.reset();
                }
                Err(e) => return Err(e.into()),
            }
        }
    }
}

fn buffer_to_interleaved(buf: AudioBufferRef<'_>) -> Vec<f32> {
    let spec = *buf.spec();
    let frames = buf.frames();
    let mut sample_buf = SampleBuffer::<f32>::new(frames as u64, spec);
    sample_buf.copy_interleaved_ref(buf);
    sample_buf.samples().to_vec()
}

fn collect_tags(
    format: &mut Box<dyn FormatReader>,
    mut probed: Option<symphonia::core::meta::Metadata<'_>>,
) -> Vec<(String, String)> {
    let mut tags = Vec::new();
    if let Some(meta) = probed.as_mut() {
        if let Some(rev) = meta.skip_to_latest() {
            push_revision_tags(&mut tags, rev);
        }
    }
    let mut metadata = format.metadata();
    if let Some(rev) = metadata.skip_to_latest() {
        push_revision_tags(&mut tags, rev);
    }
    tags
}

fn push_revision_tags(
    out: &mut Vec<(String, String)>,
    rev: &symphonia::core::meta::MetadataRevision,
) {
    for tag in rev.tags() {
        let key = tag
            .std_key
            .map(std_key_name)
            .unwrap_or_else(|| tag.key.clone());
        out.push((key, tag.value.to_string()));
        if tag.key != out.last().unwrap().0 {
            out.push((tag.key.clone(), tag.value.to_string()));
        }
    }
}

fn std_key_name(key: StandardTagKey) -> String {
    format!("{key:?}").to_ascii_uppercase()
}

fn tag_value(tags: &[(String, String)], keys: &[&str]) -> Option<String> {
    for (k, v) in tags {
        let nk = k.to_ascii_uppercase();
        if keys.iter().any(|want| nk == *want || nk.ends_with(want)) && !v.is_empty() {
            return Some(v.clone());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wav::write_sine_wav;

    #[test]
    fn decode_generated_wav() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("tone.wav");
        write_sine_wav(&path, 44_100, 0.25, 440.0).unwrap();
        let mut dec = Decoder::open(&path).unwrap();
        assert_eq!(dec.info().sample_rate, 44_100);
        assert_eq!(dec.info().channels, 2);
        let mut buf = vec![0.0; 44_100];
        let mut frames = 0;
        loop {
            let n = dec.read_interleaved(&mut buf).unwrap();
            if n == 0 {
                break;
            }
            frames += n;
        }
        assert!(frames > 10_000, "decoded only {frames} frames");
        let peak = buf.iter().fold(0.0f32, |a, s| a.max(s.abs()));
        let _ = peak;
    }

    #[test]
    fn seek_moves_position() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("tone.wav");
        write_sine_wav(&path, 22_050, 1.0, 330.0).unwrap();
        let mut dec = Decoder::open(&path).unwrap();
        dec.seek(0.5).unwrap();
        assert!((dec.position_secs() - 0.5).abs() < 0.05);
        let mut buf = vec![0.0; 256];
        let n = dec.read_interleaved(&mut buf).unwrap();
        assert!(n > 0);
    }
}
