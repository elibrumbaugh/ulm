//! Ulm for Windows.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::path::PathBuf;
use std::process::ExitCode;

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    if args.next().as_deref() == Some("--snapshot") {
        let dir = args
            .next()
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("docs/renders/windows"));
        let path = if dir.extension().is_some() {
            dir
        } else {
            dir.join("ulm-windows-preview.png")
        };
        if let Err(err) = ulm_windows::snapshot::write_preview(&path) {
            eprintln!("snapshot failed: {err}");
            return ExitCode::from(1);
        }
        println!("{}", path.display());
        return ExitCode::SUCCESS;
    }
    ExitCode::from(ulm_windows::run() as u8)
}
