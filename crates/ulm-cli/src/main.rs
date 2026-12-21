//! Ulm command-line player.
//!
//! Headless mode never opens an audio device, which keeps CI and remote
//! shells honest. Device playback is best-effort and falls back to headless
//! when no output is available.

use clap::{Parser, Subcommand};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::thread;
use std::time::{Duration, Instant};
use ulm_audio::{write_sine_wav, Engine, PlaybackState, TrackInfo};
use ulm_dsp::preset_by_name;
use ulm_playlist::{format_from_path, load_playlist_file};
use ulm_skin::{load_skin, render_skin_to_dir};

#[derive(Parser, Debug)]
#[command(name = "ulm", version, about = "Ulm compact local music player")]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand, Debug)]
enum Command {
    /// Play a file or playlist.
    Play {
        /// Audio file or m3u/m3u8/pls playlist.
        path: PathBuf,
        /// Decode and analyse without opening an audio device.
        #[arg(long)]
        headless: bool,
        /// EQ preset name. Playback always enables the equalizer.
        #[arg(long, default_value = "Flat")]
        preset: String,
        /// Stop after this many seconds. Headless defaults to the track length.
        #[arg(long)]
        seconds: Option<f64>,
        /// Print spectrum bars while playing.
        #[arg(long, default_value_t = true)]
        spectrum: bool,
    },
    /// Render a skin to PNG proofs.
    Render {
        /// Skin directory, `.wsz`, or `.ulmskin`.
        #[arg(long, default_value = "skins/ulm-studio")]
        skin: PathBuf,
        /// Output directory.
        #[arg(long, default_value = "docs/renders")]
        out: PathBuf,
    },
    /// Write a short sine WAV, useful for smoke tests.
    Tone {
        /// Destination WAV path.
        path: PathBuf,
    },
}

fn main() -> ExitCode {
    let cli = Cli::parse();
    match cli.command {
        Command::Play {
            path,
            headless,
            preset,
            seconds,
            spectrum,
        } => match play(&path, headless, &preset, seconds, spectrum) {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("ulm: {err}");
                ExitCode::from(1)
            }
        },
        Command::Render { skin, out } => match render(&skin, &out) {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("ulm: {err}");
                ExitCode::from(1)
            }
        },
        Command::Tone { path } => match write_sine_wav(&path, 44_100, 0.5, 440.0) {
            Ok(()) => {
                println!("{}", path.display());
                ExitCode::SUCCESS
            }
            Err(err) => {
                eprintln!("ulm: {err}");
                ExitCode::from(1)
            }
        },
    }
}

fn play(
    path: &Path,
    headless: bool,
    preset: &str,
    seconds: Option<f64>,
    spectrum: bool,
) -> Result<(), String> {
    let engine = if headless {
        Engine::new_headless().map_err(|e| e.to_string())?
    } else {
        Engine::new().map_err(|e| e.to_string())?
    };

    if format_from_path(path).is_some() {
        let list = load_playlist_file(path).map_err(|e| e.to_string())?;
        engine.load_playlist(list).map_err(|e| e.to_string())?;
    } else {
        engine.load_file(path).map_err(|e| e.to_string())?;
    }

    let preset = preset_by_name(preset).ok_or_else(|| format!("unknown preset {preset}"))?;
    engine.with_eq(|eq| {
        eq.set_enabled(true);
        eq.apply_preset(preset);
    });

    let info = engine.current_info();
    print_track(info.as_ref(), engine.device_active() && !headless);
    engine.play();

    let limit = seconds.or_else(|| engine.duration_secs()).unwrap_or(3.0);
    if headless || !engine.device_active() {
        play_headless(&engine, limit, spectrum)
    } else {
        play_device(&engine, limit, spectrum)
    }
}

fn play_headless(engine: &Engine, limit_secs: f64, spectrum: bool) -> Result<(), String> {
    let rate = engine.sample_rate().max(1) as f64;
    let mut rendered = 0.0;
    let block = 1024usize;
    while rendered < limit_secs && engine.state() == PlaybackState::Playing {
        let _ = engine.render(block);
        rendered += block as f64 / rate;
        if spectrum {
            print_spectrum(engine);
        }
    }
    println!("headless done  pos={:.2}s", engine.position_secs());
    Ok(())
}

fn play_device(engine: &Engine, limit_secs: f64, spectrum: bool) -> Result<(), String> {
    let start = Instant::now();
    while start.elapsed().as_secs_f64() < limit_secs && engine.state() == PlaybackState::Playing {
        if spectrum {
            print_spectrum(engine);
        }
        thread::sleep(Duration::from_millis(80));
    }
    engine.pause();
    println!("device done  pos={:.2}s", engine.position_secs());
    Ok(())
}

fn print_track(info: Option<&TrackInfo>, device: bool) {
    match info {
        Some(info) => {
            let title = info
                .title
                .clone()
                .unwrap_or_else(|| info.path.display().to_string());
            println!(
                "ulm  {}  {} Hz  {} ch  eq=on  out={}",
                title,
                info.sample_rate,
                info.channels,
                if device { "device" } else { "headless" }
            );
        }
        None => println!("ulm  (no track)"),
    }
}

fn print_spectrum(engine: &Engine) {
    let bars = engine.spectrum_bars(19);
    let glyphs: String = bars
        .iter()
        .map(|v| {
            let idx = (v.clamp(0.0, 1.0) * 7.0).round() as usize;
            b" .:-=+*#%@"[idx] as char
        })
        .collect();
    println!("|{glyphs}|");
}

fn render(skin: &Path, out: &Path) -> Result<(), String> {
    let loaded = load_skin(skin).map_err(|e| e.to_string())?;
    let paths = render_skin_to_dir(&loaded, out).map_err(|e| e.to_string())?;
    for p in paths {
        println!("{p}");
    }
    Ok(())
}
