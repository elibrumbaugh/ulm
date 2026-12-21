//! Headless skin renderer. Writes main, EQ, and playlist PNGs at 1× and 2×.

use std::env;
use std::path::PathBuf;
use std::process::ExitCode;
use ulm_skin::{load_skin, render_skin_to_dir};

fn main() -> ExitCode {
    let mut args = env::args().skip(1);
    let mut skin = PathBuf::from("skins/ulm-studio");
    let mut out = PathBuf::from("docs/renders");
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--skin" => {
                if let Some(v) = args.next() {
                    skin = PathBuf::from(v);
                }
            }
            "--out" => {
                if let Some(v) = args.next() {
                    out = PathBuf::from(v);
                }
            }
            "-h" | "--help" => {
                eprintln!("ulm-skin-render --skin <path> --out <dir>");
                return ExitCode::SUCCESS;
            }
            other => {
                eprintln!("unknown argument: {other}");
                return ExitCode::from(2);
            }
        }
    }

    match load_skin(&skin) {
        Ok(loaded) => match render_skin_to_dir(&loaded, &out) {
            Ok(paths) => {
                for p in paths {
                    println!("{p}");
                }
                ExitCode::SUCCESS
            }
            Err(err) => {
                eprintln!("render failed: {err}");
                ExitCode::from(1)
            }
        },
        Err(err) => {
            eprintln!("failed to load skin: {err}");
            ExitCode::from(1)
        }
    }
}
