//! Keyboard, hit targets, and dropped paths.
//!
//! The Win32 shell and the tests share this so transport keys do not depend
//! on a window procedure.

use std::path::{Path, PathBuf};

use crate::geometry::CompactMetrics;

/// Transport and window commands.
#[derive(Clone, Debug, PartialEq)]
pub enum Command {
    /// Space.
    PlayPause,
    /// X.
    Play,
    /// C.
    Pause,
    /// V.
    Stop,
    /// B.
    Next,
    /// Z.
    Previous,
    /// Left / right, seconds.
    SeekBy(f64),
    /// Up / down, linear gain delta.
    VolumeBy(f32),
    /// S.
    ToggleShuffle,
    /// R.
    CycleRepeat,
    /// Alt+W.
    ToggleMain,
    /// Alt+G.
    ToggleEqualizer,
    /// Alt+E.
    TogglePlaylist,
    /// Ctrl+O.
    OpenFiles,
    /// Ctrl+L.
    OpenFolder,
    /// Ctrl+K.
    PickSkin,
    /// Ctrl+D.
    ToggleScale,
    /// Shade the focused window.
    ShadeFocused,
    /// Playlist return.
    ActivateSelection,
    /// Playlist delete.
    RemoveSelection,
    /// Playlist arrow.
    MoveSelection(i32),
}

/// Which window currently has the keyboard.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Focus {
    /// Main window.
    Main,
    /// Equalizer.
    Equalizer,
    /// Playlist editor.
    Playlist,
    /// Settings.
    Settings,
}

/// A key the shell understood.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    /// Printable letter, already lowercased.
    Char(char),
    /// Space.
    Space,
    /// Left arrow.
    Left,
    /// Right arrow.
    Right,
    /// Up arrow.
    Up,
    /// Down arrow.
    Down,
    /// Return.
    Enter,
    /// Delete or backspace.
    Delete,
}

/// One key event.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct KeyEvent {
    /// Key.
    pub key: Key,
    /// Control is down.
    pub ctrl: bool,
    /// Alt is down.
    pub alt: bool,
    /// This is a typematic repeat.
    pub repeat: bool,
}

/// Map a key to a command. Repeats are ignored for toggles and accepted for seek.
pub fn command_for_key(event: KeyEvent, focus: Focus) -> Option<Command> {
    if event.ctrl && !event.alt && !event.repeat {
        return match event.key {
            Key::Char('o') => Some(Command::OpenFiles),
            Key::Char('l') => Some(Command::OpenFolder),
            Key::Char('k') => Some(Command::PickSkin),
            Key::Char('d') => Some(Command::ToggleScale),
            _ => None,
        };
    }
    if event.alt && !event.ctrl && !event.repeat {
        return match event.key {
            Key::Char('w') => Some(Command::ToggleMain),
            Key::Char('g') => Some(Command::ToggleEqualizer),
            Key::Char('e') => Some(Command::TogglePlaylist),
            _ => None,
        };
    }
    if event.ctrl || event.alt {
        return None;
    }
    if focus == Focus::Playlist {
        match event.key {
            Key::Up => return Some(Command::MoveSelection(-1)),
            Key::Down => return Some(Command::MoveSelection(1)),
            Key::Enter => return Some(Command::ActivateSelection),
            Key::Delete => return Some(Command::RemoveSelection),
            _ => {}
        }
    }
    match event.key {
        Key::Space if !event.repeat => Some(Command::PlayPause),
        Key::Left => Some(Command::SeekBy(-5.0)),
        Key::Right => Some(Command::SeekBy(5.0)),
        Key::Up => Some(Command::VolumeBy(0.05)),
        Key::Down => Some(Command::VolumeBy(-0.05)),
        Key::Char('z') if !event.repeat => Some(Command::Previous),
        Key::Char('x') if !event.repeat => Some(Command::Play),
        Key::Char('c') if !event.repeat => Some(Command::Pause),
        Key::Char('v') if !event.repeat => Some(Command::Stop),
        Key::Char('b') if !event.repeat => Some(Command::Next),
        Key::Char('s') if !event.repeat => Some(Command::ToggleShuffle),
        Key::Char('r') if !event.repeat => Some(Command::CycleRepeat),
        _ => None,
    }
}

/// Hit target inside a window, in logical pixels. `None` means the title strip drag region.
pub fn hit_main(x: f32, y: f32, shaded: bool, width: f32, studio: bool) -> Option<&'static str> {
    let shade_x = if studio { width - 34.0 } else { 236.0 };
    let close_x = if studio { width - 20.0 } else { 254.0 };
    let key_w = if studio { 12.0 } else { 16.0 };
    if y <= 14.0 {
        if hit(x, y, shade_x, 2.5, key_w, 9.0) {
            return Some("shade");
        }
        if hit(x, y, close_x, 2.5, key_w, 9.0) {
            return Some("close");
        }
        return None;
    }
    if shaded {
        return None;
    }
    if !studio {
        return hit_main_classic(x, y);
    }
    if hit(x, y, 8.0, 18.0, 108.0, 36.0) {
        return Some(if y < 36.0 { "time" } else { "vis" });
    }
    if hit(x, y, 8.0, 58.0, width - 16.0, 12.0) {
        return Some("seek");
    }
    if hit(x, y, 8.0, 77.0, 24.0, 16.0) {
        return Some("prev");
    }
    if hit(x, y, 36.0, 77.0, 24.0, 16.0) {
        return Some("play");
    }
    if hit(x, y, 64.0, 77.0, 24.0, 16.0) {
        return Some("pause");
    }
    if hit(x, y, 92.0, 77.0, 24.0, 16.0) {
        return Some("stop");
    }
    if hit(x, y, 120.0, 77.0, 24.0, 16.0) {
        return Some("next");
    }
    if hit(x, y, 156.0, 76.0, 111.0, 18.0) {
        return Some("volume");
    }
    if hit(x, y, 8.0, 97.0, 32.0, 13.0) {
        return Some("eqwin");
    }
    if hit(x, y, 44.0, 97.0, 32.0, 13.0) {
        return Some("plwin");
    }
    if hit(x, y, 80.0, 97.0, 32.0, 13.0) {
        return Some("shuffle");
    }
    if hit(x, y, 116.0, 97.0, 32.0, 13.0) {
        return Some("repeat");
    }
    if hit(x, y, width - 52.0, 97.0, 44.0, 13.0) {
        return Some("open");
    }
    None
}

fn hit_main_classic(x: f32, y: f32) -> Option<&'static str> {
    if hit(x, y, 8.0, 20.0, 62.0, 16.0) {
        return Some("time");
    }
    if hit(x, y, 8.0, 42.0, 76.0, 16.0) {
        return Some("vis");
    }
    if hit(x, y, 8.0, 62.0, 259.0, 12.0) {
        return Some("seek");
    }
    if hit(x, y, 8.0, 80.0, 24.0, 16.0) {
        return Some("prev");
    }
    if hit(x, y, 36.0, 80.0, 24.0, 16.0) {
        return Some("play");
    }
    if hit(x, y, 64.0, 80.0, 24.0, 16.0) {
        return Some("pause");
    }
    if hit(x, y, 92.0, 80.0, 24.0, 16.0) {
        return Some("stop");
    }
    if hit(x, y, 120.0, 80.0, 24.0, 16.0) {
        return Some("next");
    }
    if hit(x, y, 154.0, 84.0, 70.0, 14.0) {
        return Some("volume");
    }
    if hit(x, y, 232.0, 80.0, 18.0, 10.0) {
        return Some("eqwin");
    }
    if hit(x, y, 252.0, 80.0, 18.0, 10.0) {
        return Some("plwin");
    }
    if hit(x, y, 8.0, 104.0, 48.0, 10.0) {
        return Some("shuffle");
    }
    if hit(x, y, 60.0, 104.0, 44.0, 10.0) {
        return Some("repeat");
    }
    if hit(x, y, 108.0, 104.0, 32.0, 10.0) {
        return Some("open");
    }
    None
}

/// Equalizer hit target.
pub fn hit_equalizer(
    x: f32,
    y: f32,
    shaded: bool,
    width: f32,
    studio: bool,
) -> Option<&'static str> {
    if y <= 14.0 {
        if hit(x, y, 148.0, 2.5, 22.0, 9.0) {
            return Some("eqon");
        }
        if hit(x, y, 174.0, 2.5, 42.0, 9.0) {
            return Some("preset");
        }
        if hit(x, y, width - 34.0, 2.5, 12.0, 9.0) {
            return Some("shade");
        }
        if hit(x, y, width - 20.0, 2.5, 12.0, 9.0) {
            return Some("close");
        }
        return None;
    }
    if shaded {
        return None;
    }
    if eq_slider_at(x, y, studio).is_some() {
        return Some("slider");
    }
    None
}

/// Playlist hit target.
pub fn hit_playlist(
    x: f32,
    y: f32,
    shaded: bool,
    width: f32,
    height: f32,
    studio: bool,
) -> Option<&'static str> {
    if y <= 14.0 {
        if hit(x, y, width - 34.0, 2.5, 12.0, 9.0) {
            return Some("shade");
        }
        if hit(x, y, width - 20.0, 2.5, 12.0, 9.0) {
            return Some("close");
        }
        return None;
    }
    if shaded {
        return None;
    }
    let key_w = if studio { 32.0 } else { 28.0 };
    let rem_x = if studio { 44.0 } else { 40.0 };
    let clear_x = if studio { 80.0 } else { 72.0 };
    if hit(x, y, 8.0, height - 18.0, key_w, 13.0) {
        return Some("add");
    }
    if hit(x, y, rem_x, height - 18.0, key_w, 13.0) {
        return Some("rem");
    }
    if hit(x, y, clear_x, height - 18.0, key_w, 13.0) {
        return Some("clear");
    }
    if y >= 18.0 && y <= height - 24.0 {
        return Some("row");
    }
    let _ = CompactMetrics::PLAYLIST_ROW;
    None
}

/// Which EQ slider is under the pointer, `0` = preamp.
pub fn eq_slider_at(x: f32, y: f32, studio: bool) -> Option<usize> {
    if !(22.0..=90.0).contains(&y) {
        return None;
    }
    let origin = if studio { 28.0 } else { 10.0 };
    let pitch = if studio { 21.0 } else { 24.0 };
    for i in 0..11 {
        let sx = origin + i as f32 * pitch;
        if (sx - 2.0..=sx + 16.0).contains(&x) {
            return Some(i);
        }
    }
    None
}

/// dB from a slider y, clamped to ±12.
pub fn eq_db_from_y(y: f32) -> f32 {
    let t = 1.0 - ((y - 22.0) / 64.0).clamp(0.0, 1.0);
    t * 24.0 - 12.0
}

/// Seek position as a fraction of the rail.
pub fn seek_fraction(x: f32, width: f32) -> f32 {
    ((x - 8.0) / (width - 16.0)).clamp(0.0, 1.0)
}

/// Volume as a fraction of the main rail.
pub fn volume_fraction(x: f32) -> f32 {
    ((x - 156.0) / 111.0).clamp(0.0, 1.0)
}

/// Playlist row under a logical y.
pub fn playlist_row_at(y: f32) -> usize {
    ((y - 20.0) / CompactMetrics::PLAYLIST_ROW as f32)
        .floor()
        .max(0.0) as usize
}

fn hit(x: f32, y: f32, rx: f32, ry: f32, rw: f32, rh: f32) -> bool {
    x >= rx - 1.0 && y >= ry - 1.0 && x < rx + rw + 1.0 && y < ry + rh + 1.0
}

const AUDIO_EXT: &[&str] = &["mp3", "flac", "aac", "m4a", "ogg", "wav", "aiff", "aif"];
const PLAYLIST_EXT: &[&str] = &["m3u", "m3u8", "pls"];
const SKIN_EXT: &[&str] = &["wsz", "ulmskin", "zip"];

/// What a dropped path is.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DropKind {
    /// Audio file.
    Audio,
    /// m3u / m3u8 / pls.
    Playlist,
    /// `.wsz`, `.ulmskin`, or a directory with `skin.toml`.
    Skin,
    /// Directory of audio.
    Directory,
    /// Ignored.
    Ignore,
}

/// Classify one path without walking it.
pub fn classify_path(path: &Path) -> DropKind {
    if path.is_dir() {
        if path.join("skin.toml").is_file() {
            DropKind::Skin
        } else {
            DropKind::Directory
        }
    } else {
        match extension(path) {
            Some(ext) if AUDIO_EXT.contains(&ext) => DropKind::Audio,
            Some(ext) if PLAYLIST_EXT.contains(&ext) => DropKind::Playlist,
            Some(ext) if SKIN_EXT.contains(&ext) => DropKind::Skin,
            _ => DropKind::Ignore,
        }
    }
}

fn extension(path: &Path) -> Option<&str> {
    path.extension().and_then(|ext| ext.to_str())
}

/// Files and skins gathered from a drop, in walk order.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct OpenPlan {
    /// Skin paths. The shell loads the first.
    pub skins: Vec<PathBuf>,
    /// Audio files and playlists.
    pub files: Vec<PathBuf>,
}

/// Expand files, folders, playlists, and skins.
pub fn plan_open(paths: &[PathBuf]) -> OpenPlan {
    let mut plan = OpenPlan::default();
    let mut pending: Vec<PathBuf> = paths.to_vec();
    pending.sort();
    let mut seen = Vec::new();
    while let Some(path) = pending.pop() {
        if seen.iter().any(|prior: &PathBuf| prior == &path) {
            continue;
        }
        seen.push(path.clone());
        match classify_path(&path) {
            DropKind::Skin => plan.skins.push(path),
            DropKind::Audio | DropKind::Playlist => plan.files.push(path),
            DropKind::Directory => {
                let mut children: Vec<PathBuf> = std::fs::read_dir(&path)
                    .into_iter()
                    .flatten()
                    .filter_map(|entry| entry.ok())
                    .map(|entry| entry.path())
                    .collect();
                children.sort();
                children.reverse();
                pending.extend(children);
            }
            DropKind::Ignore => {}
        }
    }
    plan.files.sort();
    plan.skins.sort();
    plan
}

/// `mm:ss`, or `h:mm:ss` past an hour.
pub fn format_clock(secs: f64) -> String {
    let total = secs.round().max(0.0) as u64;
    let seconds = total % 60;
    let minutes = (total / 60) % 60;
    let hours = total / 3600;
    if hours > 0 {
        format!("{hours}:{minutes:02}:{seconds:02}")
    } else {
        format!("{minutes:02}:{seconds:02}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key(key: Key) -> KeyEvent {
        KeyEvent {
            key,
            ctrl: false,
            alt: false,
            repeat: false,
        }
    }

    #[test]
    fn classic_transport_keys() {
        assert_eq!(
            command_for_key(key(Key::Char('z')), Focus::Main),
            Some(Command::Previous)
        );
        assert_eq!(
            command_for_key(key(Key::Char('x')), Focus::Main),
            Some(Command::Play)
        );
        assert_eq!(
            command_for_key(key(Key::Char('c')), Focus::Main),
            Some(Command::Pause)
        );
        assert_eq!(
            command_for_key(key(Key::Char('v')), Focus::Main),
            Some(Command::Stop)
        );
        assert_eq!(
            command_for_key(key(Key::Char('b')), Focus::Main),
            Some(Command::Next)
        );
        assert_eq!(
            command_for_key(key(Key::Space), Focus::Main),
            Some(Command::PlayPause)
        );
        assert_eq!(
            command_for_key(key(Key::Left), Focus::Main),
            Some(Command::SeekBy(-5.0))
        );
        assert_eq!(
            command_for_key(key(Key::Up), Focus::Equalizer),
            Some(Command::VolumeBy(0.05))
        );
    }

    #[test]
    fn modifiers_and_playlist_focus() {
        let mut open = key(Key::Char('o'));
        open.ctrl = true;
        assert_eq!(command_for_key(open, Focus::Main), Some(Command::OpenFiles));
        let mut folder = key(Key::Char('l'));
        folder.ctrl = true;
        assert_eq!(
            command_for_key(folder, Focus::Main),
            Some(Command::OpenFolder)
        );
        let mut skin = key(Key::Char('k'));
        skin.ctrl = true;
        assert_eq!(command_for_key(skin, Focus::Main), Some(Command::PickSkin));
        let mut scale = key(Key::Char('d'));
        scale.ctrl = true;
        assert_eq!(
            command_for_key(scale, Focus::Main),
            Some(Command::ToggleScale)
        );
        let mut eq = key(Key::Char('g'));
        eq.alt = true;
        assert_eq!(
            command_for_key(eq, Focus::Main),
            Some(Command::ToggleEqualizer)
        );
        let mut playlist = key(Key::Char('e'));
        playlist.alt = true;
        assert_eq!(
            command_for_key(playlist, Focus::Main),
            Some(Command::TogglePlaylist)
        );
        let mut main = key(Key::Char('w'));
        main.alt = true;
        assert_eq!(
            command_for_key(main, Focus::Main),
            Some(Command::ToggleMain)
        );
        assert_eq!(
            command_for_key(key(Key::Down), Focus::Playlist),
            Some(Command::MoveSelection(1))
        );
        assert_eq!(
            command_for_key(key(Key::Enter), Focus::Playlist),
            Some(Command::ActivateSelection)
        );
    }

    #[test]
    fn hits_match_studio_layout() {
        assert_eq!(hit_main(48.0, 84.0, false, 275.0, true), Some("play"));
        assert_eq!(hit_main(260.0, 6.0, false, 275.0, true), Some("close"));
        assert_eq!(hit_main(10.0, 6.0, false, 275.0, true), None);
        assert_eq!(
            hit_equalizer(28.0, 40.0, false, 275.0, true),
            Some("slider")
        );
        assert!((eq_db_from_y(22.0) - 12.0).abs() < 0.01);
        assert!((eq_db_from_y(54.0) - 0.0).abs() < 0.2);
        assert_eq!(
            hit_playlist(10.0, 220.0, false, 275.0, 232.0, true),
            Some("add")
        );
        assert_eq!(playlist_row_at(20.0), 0);
        assert!((seek_fraction(8.0 + 259.0, 275.0) - 1.0).abs() < 0.001);
        assert!((volume_fraction(156.0 + 111.0 * 0.78) - 0.78).abs() < 0.02);
    }

    #[test]
    fn drop_plan_sorts_audio_and_skins() {
        let root = std::env::temp_dir().join(format!("ulm-drop-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("album")).unwrap();
        std::fs::write(root.join("album").join("b.flac"), b"x").unwrap();
        std::fs::write(root.join("album").join("a.wav"), b"x").unwrap();
        std::fs::write(root.join("album").join("notes.txt"), b"x").unwrap();
        std::fs::write(root.join("list.m3u"), b"a.wav\n").unwrap();
        std::fs::write(root.join("face.wsz"), b"x").unwrap();
        let plan = plan_open(&[
            root.join("album"),
            root.join("list.m3u"),
            root.join("face.wsz"),
        ]);
        assert_eq!(plan.skins, vec![root.join("face.wsz")]);
        assert_eq!(
            plan.files,
            vec![
                root.join("album").join("a.wav"),
                root.join("album").join("b.flac"),
                root.join("list.m3u"),
            ]
        );
        assert_eq!(format_clock(12.0), "00:12");
        assert_eq!(format_clock(664.0), "11:04");
        let _ = std::fs::remove_dir_all(&root);
    }
}
