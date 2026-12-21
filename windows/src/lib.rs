//! Windows shell for Ulm.
//!
//! Layout, snapping, skins, and companion state compile and test on Linux.
//! The Win32 window procedure, per-monitor DPI, and SMTC session manager are
//! built for `x86_64-pc-windows-gnu` and `windows-msvc`.

#![allow(clippy::too_many_arguments)]

pub mod canvas;
pub mod companion;
pub mod engine;
pub mod geometry;
pub mod input;
pub mod paint;
pub mod palette;
pub mod snapshot;
pub mod theme;
pub mod typeface;

#[cfg(windows)]
pub mod win32;

/// Run the native shell. On Windows this is the message loop.
pub fn run() -> i32 {
    #[cfg(windows)]
    {
        win32::run()
    }
    #[cfg(not(windows))]
    {
        eprintln!(
            "Ulm.exe is the Windows shell. On this host, run `ulm-windows --snapshot <dir>`."
        );
        2
    }
}

#[cfg(test)]
mod icon_file {
    #[test]
    fn ulm_ico_contains_the_seven_sizes() {
        let bytes = include_bytes!("../resources/Ulm.ico");
        assert_eq!(&bytes[..4], &[0, 0, 1, 0]);
        let count = u16::from_le_bytes([bytes[4], bytes[5]]);
        assert_eq!(count, 7);
        let mut seen = [false; 7];
        let expected = [16u8, 24, 32, 48, 64, 128, 0];
        for index in 0..count as usize {
            let entry = 6 + index * 16;
            let width = bytes[entry];
            if let Some(slot) = expected.iter().position(|size| *size == width) {
                seen[slot] = true;
            }
        }
        assert!(seen.iter().all(|present| *present), "missing an icon size");
    }
}
