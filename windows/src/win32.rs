//! Win32 shell: borderless compact windows, per-monitor DPI, and SMTC.
//!
//! This module is compiled only for Windows targets. Layout decisions go
//! through the shared geometry, input, and paint modules.

use std::path::PathBuf;
use std::sync::atomic::{AtomicIsize, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::Mutex;
use std::time::Duration;

use windows::core::{factory, w, HSTRING, PCWSTR};
use windows::Foundation::TypedEventHandler;
use windows::Media::Control::{
    GlobalSystemMediaTransportControlsSession, GlobalSystemMediaTransportControlsSessionManager,
    GlobalSystemMediaTransportControlsSessionPlaybackStatus,
};
use windows::Media::{
    MediaPlaybackStatus, MediaPlaybackType, SystemMediaTransportControls,
    SystemMediaTransportControlsButton, SystemMediaTransportControlsButtonPressedEventArgs,
};
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows::Win32::Graphics::Gdi::{
    BeginPaint, EndPaint, GetMonitorInfoW, InvalidateRect, MonitorFromWindow, ScreenToClient,
    SetDIBitsToDevice, BITMAPINFO, BITMAPINFOHEADER, DIB_RGB_COLORS, MONITORINFO,
    MONITOR_DEFAULTTONEAREST, PAINTSTRUCT,
};
use windows::Win32::System::Com::CoCreateInstance;
use windows::Win32::System::Com::{CoTaskMemFree, CLSCTX_INPROC_SERVER};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Registry::{
    RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_CURRENT_USER, KEY_READ, REG_DWORD,
};
use windows::Win32::System::WinRT::{
    ISystemMediaTransportControlsInterop, RoInitialize, RO_INIT_MULTITHREADED,
    RO_INIT_SINGLETHREADED,
};
use windows::Win32::UI::HiDpi::{
    GetDpiForWindow, SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    GetKeyState, ReleaseCapture, SetCapture, VK_CONTROL, VK_DOWN, VK_LEFT, VK_MENU, VK_RETURN,
    VK_RIGHT, VK_SPACE, VK_UP,
};
use windows::Win32::UI::Shell::{
    DragAcceptFiles, DragFinish, DragQueryFileW, FileOpenDialog, IFileOpenDialog, IShellItem,
    FOS_ALLOWMULTISELECT, FOS_FILEMUSTEXIST, FOS_FORCEFILESYSTEM, FOS_PICKFOLDERS, HDROP,
    SIGDN_FILESYSPATH,
};
use windows::Win32::UI::WindowsAndMessaging::{
    AppendMenuW, CreatePopupMenu, CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW,
    GetCursorPos, GetMessageW, GetWindowLongPtrW, LoadCursorW, PostMessageW, PostQuitMessage,
    RegisterClassW, SetTimer, SetWindowLongPtrW, SetWindowPos, ShowWindow, TrackPopupMenu,
    TranslateMessage, CS_HREDRAW, CS_VREDRAW, GWLP_USERDATA, IDC_ARROW, MF_CHECKED, MF_SEPARATOR,
    MF_STRING, MSG, SWP_NOACTIVATE, SWP_NOZORDER, SW_HIDE, SW_SHOW, TPM_LEFTALIGN, TPM_RIGHTBUTTON,
    WM_CLOSE, WM_COMMAND, WM_CONTEXTMENU, WM_DESTROY, WM_DPICHANGED, WM_DROPFILES, WM_ERASEBKGND,
    WM_KEYDOWN, WM_LBUTTONDBLCLK, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_PAINT,
    WM_RBUTTONUP, WM_SETFOCUS, WM_SETTINGCHANGE, WM_SYSKEYDOWN, WM_TIMER, WNDCLASSW,
    WS_EX_APPWINDOW, WS_EX_TOOLWINDOW, WS_POPUP, WS_VISIBLE,
};

use crate::companion::{
    classify_smtc_source, companion_owner, ticks_to_secs, CompanionOwner, ExternalTrack,
};
use crate::engine::{Engine, PlayState};
use crate::geometry::{
    scaled_window_size, CompactMetrics, CompactWindowId, FrameSet, IntegerScale, LogicalRect,
};
use crate::input::{
    classify_path, command_for_key, eq_db_from_y, eq_slider_at, hit_equalizer, hit_main,
    hit_playlist, plan_open, playlist_row_at, seek_fraction, volume_fraction, Command, DropKind,
    Focus, Key, KeyEvent,
};
use crate::paint::{
    hit_settings, render_equalizer, render_main, render_playlist, render_settings, PlaybackView,
    Pointer, SettingsModel, PRESETS,
};
use crate::palette::{palette_from_skin, SkinPalette};
use crate::theme::{appearance_from_apps_use_light_theme, is_theme_setting, Appearance};

const WM_APP_BUTTON: u32 = 0x8000 + 2;
const TIMER_UI: usize = 1;

static APP: Mutex<Option<App>> = Mutex::new(None);
static MAIN_HWND: AtomicIsize = AtomicIsize::new(0);

// The shell touches `App` only on the UI thread. `HWND` is a raw pointer,
// so the mutex boundary needs an explicit Send.
unsafe impl Send for App {}

struct App {
    engine: Engine,
    palette: SkinPalette,
    appearance: Appearance,
    scale: IntegerScale,
    manual_scale: bool,
    frames: FrameSet,
    shaded: [bool; 3],
    playlist_w: f64,
    playlist_h: f64,
    hwnds: [HWND; 4],
    focus: Focus,
    pressed: Option<&'static str>,
    drag: Option<Drag>,
    show_remaining: bool,
    oscilloscope: bool,
    follow: bool,
    companion: Option<ExternalTrack>,
    selected: usize,
    peaks: Vec<f32>,
    companion_rx: Receiver<Option<ExternalTrack>>,
    transport_tx: Sender<TransportCmd>,
    smtc: Option<SystemMediaTransportControls>,
    pending_close: bool,
    pending_preset: bool,
}

struct Drag {
    id: CompactWindowId,
    snapshot: FrameSet,
    grab_x: i32,
    grab_y: i32,
    resize: bool,
}

#[derive(Clone, Copy)]
enum TransportCmd {
    Toggle,
    Next,
    Previous,
}

/// Enter the Win32 message loop.
pub fn run() -> i32 {
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let _ = RoInitialize(RO_INIT_SINGLETHREADED);
    }
    let (companion_tx, companion_rx) = mpsc::channel();
    let (transport_tx, transport_rx) = mpsc::channel();
    std::thread::spawn(move || smtc_worker(companion_tx, transport_rx));

    let instance = unsafe { GetModuleHandleW(None) }.expect("module");
    let class_name = w!("UlmCompact");
    let class = WNDCLASSW {
        style: CS_HREDRAW | CS_VREDRAW,
        lpfnWndProc: Some(wndproc),
        hInstance: windows::Win32::Foundation::HINSTANCE(instance.0),
        hCursor: unsafe { LoadCursorW(None, IDC_ARROW) }.unwrap_or_default(),
        lpszClassName: class_name,
        ..Default::default()
    };
    unsafe { RegisterClassW(&class) };

    let scale = IntegerScale::One;
    let playlist_h = CompactMetrics::PLAYLIST_DEFAULT_HEIGHT;
    let playlist_w = CompactMetrics::WIDTH;
    let mut frames = FrameSet::tower(48.0, 48.0, playlist_h, false);
    frames.playlist.width = playlist_w;

    let main = create_window(class_name, "Ulm", 0, &frames, scale, None, true);
    let eq = create_window(
        class_name,
        "Equalizer",
        1,
        &frames,
        scale,
        Some(main),
        false,
    );
    let playlist = create_window(class_name, "Playlist", 2, &frames, scale, Some(main), false);
    let settings = create_settings(class_name, main);
    MAIN_HWND.store(main.0 as isize, Ordering::Relaxed);

    let mut app = App {
        engine: Engine::new(),
        palette: SkinPalette::bone(),
        appearance: Appearance::Auto,
        scale,
        manual_scale: false,
        frames,
        shaded: [false; 3],
        playlist_w,
        playlist_h,
        hwnds: [main, eq, playlist, settings],
        focus: Focus::Main,
        pressed: None,
        drag: None,
        show_remaining: false,
        oscilloscope: false,
        follow: true,
        companion: None,
        selected: 0,
        peaks: Vec::new(),
        companion_rx,
        transport_tx,
        smtc: attach_smtc(main),
        pending_close: false,
        pending_preset: false,
    };
    app.engine.set_volume(0.8);
    app.engine.set_eq_enabled(true);
    apply_auto_theme(&mut app);
    sync_scale_from_dpi(&mut app, main);
    place_all(&app);
    for hwnd in [main, eq, playlist] {
        unsafe { DragAcceptFiles(hwnd, true) };
        unsafe { SetTimer(Some(hwnd), TIMER_UI, 33, None) };
    }
    {
        let mut slot = APP.lock().unwrap_or_else(|err| err.into_inner());
        *slot = Some(app);
    }
    for hwnd in [main, eq, playlist] {
        unsafe {
            let _ = InvalidateRect(Some(hwnd), None, false);
        }
    }

    let mut msg = MSG::default();
    while unsafe { GetMessageW(&mut msg, None, 0, 0) }.0 != 0 {
        unsafe {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    0
}

fn create_window(
    class_name: PCWSTR,
    title: &str,
    kind: isize,
    frames: &FrameSet,
    scale: IntegerScale,
    owner: Option<HWND>,
    appwindow: bool,
) -> HWND {
    let id = match kind {
        1 => CompactWindowId::Equalizer,
        2 => CompactWindowId::Playlist,
        _ => CompactWindowId::Main,
    };
    let rect = frames.rect(id);
    let s = scale.factor();
    let title = HSTRING::from(title);
    let ex = if appwindow {
        WS_EX_APPWINDOW
    } else {
        WS_EX_TOOLWINDOW
    };
    let hwnd = unsafe {
        CreateWindowExW(
            ex,
            class_name,
            &title,
            WS_POPUP | WS_VISIBLE,
            (rect.x * s) as i32,
            (rect.y * s) as i32,
            (rect.width * s) as i32,
            (rect.height * s) as i32,
            owner,
            None,
            None,
            Some(&kind as *const isize as *const _),
        )
    }
    .expect("create window");
    unsafe { SetWindowLongPtrW(hwnd, GWLP_USERDATA, kind) };
    hwnd
}

fn create_settings(class_name: PCWSTR, owner: HWND) -> HWND {
    let hwnd = unsafe {
        CreateWindowExW(
            WS_EX_TOOLWINDOW,
            class_name,
            w!("Settings"),
            WS_POPUP,
            80,
            80,
            420,
            700,
            Some(owner),
            None,
            None,
            None,
        )
    }
    .expect("settings");
    unsafe { SetWindowLongPtrW(hwnd, GWLP_USERDATA, 3) };
    hwnd
}

fn kind_of(hwnd: HWND) -> isize {
    unsafe { GetWindowLongPtrW(hwnd, GWLP_USERDATA) }
}

unsafe extern "system" fn wndproc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_ERASEBKGND => LRESULT(1),
        WM_PAINT => {
            paint_window(hwnd);
            LRESULT(0)
        }
        WM_LBUTTONDOWN => {
            on_mouse_down(hwnd, lparam, false);
            LRESULT(0)
        }
        WM_LBUTTONDBLCLK => {
            on_mouse_down(hwnd, lparam, true);
            LRESULT(0)
        }
        WM_MOUSEMOVE => {
            on_mouse_move(hwnd);
            LRESULT(0)
        }
        WM_LBUTTONUP => {
            on_mouse_up(hwnd, lparam);
            LRESULT(0)
        }
        WM_RBUTTONUP | WM_CONTEXTMENU => {
            show_menu(hwnd);
            LRESULT(0)
        }
        WM_KEYDOWN | WM_SYSKEYDOWN => {
            on_key(hwnd, wparam, lparam, msg == WM_SYSKEYDOWN);
            LRESULT(0)
        }
        WM_DROPFILES => {
            on_drop(hwnd, HDROP(wparam.0 as *mut _));
            LRESULT(0)
        }
        WM_COMMAND => {
            on_command(hwnd, (wparam.0 & 0xffff) as u32);
            LRESULT(0)
        }
        WM_TIMER => {
            on_timer(hwnd);
            LRESULT(0)
        }
        WM_SETFOCUS => {
            with_app(|app| {
                app.focus = focus_for(kind_of(hwnd));
            });
            LRESULT(0)
        }
        WM_DPICHANGED => {
            on_dpi(hwnd, wparam);
            LRESULT(0)
        }
        WM_SETTINGCHANGE => {
            on_setting(lparam);
            LRESULT(0)
        }
        msg if msg == WM_APP_BUTTON => {
            on_media_button(wparam.0 as i32);
            LRESULT(0)
        }
        WM_CLOSE => {
            if kind_of(hwnd) == 0 {
                unsafe { DestroyWindow(hwnd) }.ok();
            } else {
                hide_kind(kind_of(hwnd));
            }
            LRESULT(0)
        }
        WM_DESTROY => {
            if kind_of(hwnd) == 0 {
                unsafe { PostQuitMessage(0) };
            }
            LRESULT(0)
        }
        _ => unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) },
    }
}

fn paint_window(hwnd: HWND) {
    let mut ps = PAINTSTRUCT::default();
    let hdc = unsafe { BeginPaint(hwnd, &mut ps) };
    let kind = kind_of(hwnd);
    if let Some((bgra, width, height)) = with_app(|app| raster(app, kind)) {
        blit(hdc, &bgra, width, height);
    }
    unsafe {
        let _ = EndPaint(hwnd, &ps);
    }
}

fn blit(hdc: windows::Win32::Graphics::Gdi::HDC, bgra: &[u8], width: u32, height: u32) {
    if width == 0 || height == 0 {
        return;
    }
    let info = BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: width as i32,
            biHeight: -(height as i32),
            biPlanes: 1,
            biBitCount: 32,
            biCompression: 0,
            ..Default::default()
        },
        ..Default::default()
    };
    unsafe {
        SetDIBitsToDevice(
            hdc,
            0,
            0,
            width,
            height,
            0,
            0,
            0,
            height,
            bgra.as_ptr().cast(),
            &info,
            DIB_RGB_COLORS,
        );
    }
}

fn raster(app: &mut App, kind: isize) -> (Vec<u8>, u32, u32) {
    let view = playback_view(app);
    let pointer = Pointer {
        pressed: app.pressed,
        hovered: None,
    };
    let canvas = match kind {
        1 => render_equalizer(
            &app.palette,
            &view,
            app.shaded[1],
            app.frames.edges_of(CompactWindowId::Equalizer, false),
            app.scale,
            pointer,
        ),
        2 => render_playlist(
            &app.palette,
            &view,
            app.playlist_w,
            if app.shaded[2] {
                CompactMetrics::SHADE_HEIGHT
            } else {
                app.playlist_h
            },
            app.shaded[2],
            app.frames.edges_of(CompactWindowId::Playlist, false),
            app.scale,
            pointer,
        ),
        3 => render_settings(&settings_model(app), app.scale),
        _ => render_main(
            &app.palette,
            &view,
            app.shaded[0],
            app.frames.edges_of(CompactWindowId::Main, false),
            app.scale,
            pointer,
        ),
    };
    let mut bgra = vec![0u8; canvas.pixels().len()];
    for (src, dst) in canvas
        .pixels()
        .chunks_exact(4)
        .zip(bgra.chunks_exact_mut(4))
    {
        dst[0] = src[2];
        dst[1] = src[1];
        dst[2] = src[0];
        dst[3] = 255;
    }
    (bgra, canvas.width, canvas.height)
}

fn playback_view(app: &mut App) -> PlaybackView {
    let local = app.engine.state();
    let external = app.companion.as_ref();
    let companion = companion_owner(local, app.follow, external) == CompanionOwner::External;
    let (title, source_line, position, duration) = if companion {
        let track = external.expect("companion");
        (
            track.title.clone(),
            track.source_line(),
            track.position_secs.unwrap_or(0.0),
            track.duration_secs,
        )
    } else {
        (
            {
                let title = app.engine.title();
                if title.is_empty() {
                    "Ulm".into()
                } else {
                    title
                }
            },
            app.engine.source_line(),
            app.engine.position(),
            app.engine.duration(),
        )
    };
    let spectrum = app.engine.spectrum(24);
    if app.peaks.len() != spectrum.len() {
        app.peaks.clone_from(&spectrum);
    }
    for (peak, value) in app.peaks.iter_mut().zip(&spectrum) {
        *peak = (*peak * 0.92).max(*value);
    }
    PlaybackView {
        state: if companion {
            if external.is_some_and(|track| track.playing) {
                PlayState::Playing
            } else {
                PlayState::Paused
            }
        } else {
            local
        },
        position,
        duration,
        volume: app.engine.volume(),
        shuffle: app.engine.shuffle(),
        repeat_mode: app.engine.repeat_mode(),
        title,
        source_line,
        show_remaining: app.show_remaining,
        oscilloscope: app.oscilloscope,
        spectrum,
        peaks: app.peaks.clone(),
        scope: if app.oscilloscope {
            app.engine.oscilloscope(64)
        } else {
            Vec::new()
        },
        eq_on: app.engine.eq_enabled(),
        gains: {
            let mut gains = [0.0; 11];
            gains[0] = app.engine.preamp_db();
            for band in 0..10 {
                gains[band + 1] = app.engine.eq_band(band as u32);
            }
            gains
        },
        rows: app.engine.playlist_rows(),
        current: app.engine.playlist_current(),
        selected: Some(app.selected),
        eq_visible: app.frames.visible[1],
        pl_visible: app.frames.visible[2],
    }
}

fn settings_model(app: &App) -> SettingsModel {
    let device = if app.engine.device_active() {
        "Default output device"
    } else {
        "Headless sink"
    };
    SettingsModel {
        scale: app.scale,
        appearance: app.appearance,
        skin_name: app.palette.name.clone(),
        replay_gain: app.engine.replay_gain(),
        gapless: app.engine.gapless(),
        follow: app.follow,
        note: String::new(),
        output: format!("{device}  ·  {} Hz", app.engine.sample_rate()),
    }
}

fn on_mouse_down(hwnd: HWND, lparam: LPARAM, double: bool) {
    let (x, y) = client_point(hwnd, lparam);
    let kind = kind_of(hwnd);
    with_app(|app| {
        app.focus = focus_for(kind);
        if kind == 3 {
            if let Some(id) = hit_settings(x, y) {
                settings_command(app, id);
            }
            return;
        }
        let id = window_id(kind);
        let studio = !app.palette.classic;
        let width = if id == CompactWindowId::Playlist {
            app.playlist_w as f32
        } else {
            CompactMetrics::WIDTH as f32
        };
        let shaded = app.shaded[kind as usize];
        let hit = match id {
            CompactWindowId::Main => hit_main(x, y, shaded, width, studio),
            CompactWindowId::Equalizer => hit_equalizer(x, y, shaded, width, studio),
            CompactWindowId::Playlist => {
                hit_playlist(x, y, shaded, width, app.playlist_h as f32, studio)
            }
        };
        if y <= 14.0 && hit.is_none() {
            begin_drag(app, id, false);
            return;
        }
        if id == CompactWindowId::Playlist
            && !shaded
            && x > width - 16.0
            && y > app.playlist_h as f32 - 16.0
        {
            begin_drag(app, id, true);
            return;
        }
        match hit {
            Some("shade") => toggle_shade(app, id),
            Some("close") => {
                if id == CompactWindowId::Main {
                    app.pending_close = true;
                } else {
                    app.frames.visible[kind as usize] = false;
                    app.frames.rebuild_links();
                }
            }
            Some("time") => app.show_remaining = !app.show_remaining,
            Some("vis") => app.oscilloscope = !app.oscilloscope,
            Some("eqon") => app.engine.set_eq_enabled(!app.engine.eq_enabled()),
            Some("preset") => app.pending_preset = true,
            Some("rem") => {
                app.engine.playlist_remove(app.selected);
            }
            Some("clear") => {
                app.engine.playlist_clear();
            }
            Some("slider") => {
                if let Some(band) = eq_slider_at(x, y, studio) {
                    let db = eq_db_from_y(y);
                    if band == 0 {
                        app.engine.set_preamp_db(db);
                    } else {
                        app.engine.set_eq_band((band - 1) as u32, db);
                    }
                    app.pressed = Some("slider");
                }
            }
            Some("row") => {
                let index = playlist_row_at(y);
                if index < app.engine.playlist_len() {
                    app.selected = index;
                    if double {
                        app.engine.playlist_play(index);
                    }
                }
            }
            Some("seek") => {
                let fraction = seek_fraction(x, width) as f64;
                if let Some(duration) = app.engine.duration() {
                    app.engine.seek(duration * fraction);
                }
                app.pressed = Some("seek");
            }
            Some("volume") => {
                app.engine.set_volume(volume_fraction(x));
                app.pressed = Some("volume");
            }
            Some(other) => {
                app.pressed = Some(leak_id(other));
                dispatch(app, command_from_hit(other));
            }
            None => {}
        }
    });
    let (close, preset) = with_app(|app| {
        (
            std::mem::take(&mut app.pending_close),
            std::mem::take(&mut app.pending_preset),
        )
    })
    .unwrap_or((false, false));
    if close {
        unsafe {
            let _ = PostMessageW(Some(hwnd), WM_CLOSE, WPARAM(0), LPARAM(0));
        }
    }
    if preset {
        show_preset_menu(hwnd);
    }
    refresh_after_input(hwnd);
}

fn on_mouse_move(hwnd: HWND) {
    let mut point = POINT::default();
    if unsafe { GetCursorPos(&mut point) }.is_err() {
        return;
    }
    let mut place = None;
    with_app(|app| {
        let Some(drag) = app.drag.as_ref() else {
            if app.pressed == Some("seek")
                || app.pressed == Some("volume")
                || app.pressed == Some("slider")
            {
                let (x, y) = screen_to_client_logical(app, hwnd, point);
                drag_control(app, hwnd, x, y);
            }
            return;
        };
        let scale = app.scale.factor();
        let dx = (point.x - drag.grab_x) as f64 / scale;
        let dy = (point.y - drag.grab_y) as f64 / scale;
        if drag.resize {
            let (w, h) =
                crate::geometry::snap_playlist_size(app.playlist_w + dx, app.playlist_h + dy);
            app.playlist_w = w;
            app.playlist_h = h;
            app.frames.resize(CompactWindowId::Playlist, w, h, false);
        } else {
            app.frames = drag.snapshot.clone();
            let work = work_area(hwnd, scale);
            app.frames.move_window(drag.id, dx, dy, Some(work));
        }
        place = Some(placement(app));
    });
    if let Some(place) = place {
        apply_placement(&place);
    }
    invalidate_all();
}

fn on_mouse_up(hwnd: HWND, lparam: LPARAM) {
    let _ = lparam;
    with_app(|app| {
        app.drag = None;
        app.pressed = None;
    });
    unsafe {
        let _ = ReleaseCapture();
    }
    invalidate_all();
    let _ = hwnd;
}

fn begin_drag(app: &mut App, id: CompactWindowId, resize: bool) {
    let mut point = POINT::default();
    if unsafe { GetCursorPos(&mut point) }.is_err() {
        return;
    }
    unsafe {
        let _ = SetCapture(app.hwnds[index_of(id)]);
    }
    app.drag = Some(Drag {
        id,
        snapshot: app.frames.clone(),
        grab_x: point.x,
        grab_y: point.y,
        resize,
    });
}

fn drag_control(app: &mut App, hwnd: HWND, x: f32, y: f32) {
    let studio = !app.palette.classic;
    match app.pressed {
        Some("seek") => {
            if let Some(duration) = app.engine.duration() {
                app.engine
                    .seek(duration * seek_fraction(x, logical_width(app, hwnd)) as f64);
            }
        }
        Some("volume") => app.engine.set_volume(volume_fraction(x)),
        Some("slider") => {
            if let Some(band) = eq_slider_at(x, y, studio) {
                let db = eq_db_from_y(y);
                if band == 0 {
                    app.engine.set_preamp_db(db);
                } else {
                    app.engine.set_eq_band((band - 1) as u32, db);
                }
            }
        }
        _ => {}
    }
}

fn on_key(hwnd: HWND, wparam: WPARAM, lparam: LPARAM, alt_msg: bool) {
    let vk = wparam.0 as i32;
    let repeat = (lparam.0 & (1 << 30)) != 0;
    let ctrl = unsafe { GetKeyState(VK_CONTROL.0 as i32) } < 0;
    let alt = alt_msg || unsafe { GetKeyState(VK_MENU.0 as i32) } < 0;
    let key = match vk {
        value if value == VK_SPACE.0 as i32 => Key::Space,
        value if value == VK_LEFT.0 as i32 => Key::Left,
        value if value == VK_RIGHT.0 as i32 => Key::Right,
        value if value == VK_UP.0 as i32 => Key::Up,
        value if value == VK_DOWN.0 as i32 => Key::Down,
        value if value == VK_RETURN.0 as i32 => Key::Enter,
        0x2e | 0x08 => Key::Delete,
        value if (0x41..=0x5a).contains(&value) => {
            Key::Char((value as u8 as char).to_ascii_lowercase())
        }
        _ => return,
    };
    let mut acted = false;
    with_app(|app| {
        if let Some(command) = command_for_key(
            KeyEvent {
                key,
                ctrl,
                alt,
                repeat,
            },
            app.focus,
        ) {
            dispatch(app, Some(command));
            acted = true;
        }
    });
    if acted {
        invalidate_all();
        let _ = hwnd;
    }
}

fn dispatch(app: &mut App, command: Option<Command>) {
    let Some(command) = command else {
        return;
    };
    let companion = companion_owner(app.engine.state(), app.follow, app.companion.as_ref())
        == CompanionOwner::External;
    match command {
        Command::PlayPause => {
            if companion {
                let _ = app.transport_tx.send(TransportCmd::Toggle);
            } else if app.engine.state() == PlayState::Playing {
                app.engine.pause();
            } else {
                app.engine.play();
            }
        }
        Command::Play => {
            if companion {
                let _ = app.transport_tx.send(TransportCmd::Toggle);
            } else {
                app.engine.play();
            }
        }
        Command::Pause => {
            if companion {
                let _ = app.transport_tx.send(TransportCmd::Toggle);
            } else {
                app.engine.pause();
            }
        }
        Command::Stop => {
            if !companion {
                app.engine.stop();
            }
        }
        Command::Next => {
            if companion {
                let _ = app.transport_tx.send(TransportCmd::Next);
            } else {
                app.engine.next();
            }
        }
        Command::Previous => {
            if companion {
                let _ = app.transport_tx.send(TransportCmd::Previous);
            } else {
                app.engine.previous();
            }
        }
        Command::SeekBy(delta) => {
            if !companion {
                app.engine.seek((app.engine.position() + delta).max(0.0));
            }
        }
        Command::VolumeBy(delta) => app.engine.set_volume(app.engine.volume() + delta),
        Command::ToggleShuffle => {
            let next = !app.engine.shuffle();
            app.engine.set_shuffle(next);
        }
        Command::CycleRepeat => {
            app.engine.cycle_repeat();
        }
        Command::ToggleMain => toggle_visible(app, 0),
        Command::ToggleEqualizer => toggle_visible(app, 1),
        Command::TogglePlaylist => toggle_visible(app, 2),
        Command::OpenFiles => {
            let paths = pick_paths(app.hwnds[0], false);
            open_paths(app, &paths, false);
        }
        Command::OpenFolder => {
            let paths = pick_paths(app.hwnds[0], true);
            open_paths(app, &paths, true);
        }
        Command::PickSkin => {
            let paths = pick_paths(app.hwnds[0], false);
            open_paths(app, &paths, true);
        }
        Command::ToggleScale => {
            app.scale = app.scale.toggle();
            app.manual_scale = true;
            resize_all(app);
        }
        Command::ShadeFocused => {
            let id = match app.focus {
                Focus::Equalizer => CompactWindowId::Equalizer,
                Focus::Playlist => CompactWindowId::Playlist,
                _ => CompactWindowId::Main,
            };
            toggle_shade(app, id);
        }
        Command::ActivateSelection => {
            app.engine.playlist_play(app.selected);
        }
        Command::RemoveSelection => {
            app.engine.playlist_remove(app.selected);
        }
        Command::MoveSelection(delta) => {
            let len = app.engine.playlist_len();
            if len > 0 {
                let next = app.selected as i32 + delta;
                app.selected = next.clamp(0, len as i32 - 1) as usize;
            }
        }
    }
    publish_smtc(app);
}

fn command_from_hit(id: &str) -> Option<Command> {
    Some(match id {
        "play" => Command::PlayPause,
        "pause" => Command::Pause,
        "stop" => Command::Stop,
        "next" => Command::Next,
        "prev" => Command::Previous,
        "shuffle" => Command::ToggleShuffle,
        "repeat" => Command::CycleRepeat,
        "eqwin" => Command::ToggleEqualizer,
        "plwin" => Command::TogglePlaylist,
        "open" | "add" => Command::OpenFiles,
        "time" => return None,
        _ => return None,
    })
}

fn settings_command(app: &mut App, id: &str) {
    match id {
        "scale-1" => {
            app.scale = IntegerScale::One;
            app.manual_scale = true;
            resize_all(app);
        }
        "scale-2" => {
            app.scale = IntegerScale::Two;
            app.manual_scale = true;
            resize_all(app);
        }
        "bone" => set_appearance(app, Appearance::Bone),
        "charcoal" => set_appearance(app, Appearance::Charcoal),
        "auto" => set_appearance(app, Appearance::Auto),
        "load-skin" => {
            let paths = pick_paths(app.hwnds[0], false);
            open_paths(app, &paths, true);
        }
        "rg-0" => app.engine.set_replay_gain(0),
        "rg-1" => app.engine.set_replay_gain(1),
        "rg-2" => app.engine.set_replay_gain(2),
        "gapless" => app.engine.set_gapless(!app.engine.gapless()),
        "follow" => app.follow = !app.follow,
        _ => {}
    }
}

fn open_paths(app: &mut App, paths: &[PathBuf], append: bool) {
    let plan = plan_open(paths);
    if let Some(skin) = plan.skins.first() {
        if let Some(palette) = palette_from_skin(skin) {
            app.palette = palette;
            app.appearance = Appearance::Custom;
        }
    }
    if plan.files.is_empty() {
        return;
    }
    let playlist = plan.files.len() == 1 && classify_path(&plan.files[0]) == DropKind::Playlist;
    if append && app.engine.playlist_len() > 0 && !playlist {
        for file in &plan.files {
            app.engine.playlist_add(&file.to_string_lossy());
        }
    } else if playlist {
        app.engine.load_playlist(&plan.files[0].to_string_lossy());
        app.engine.play();
    } else {
        app.engine.playlist_clear();
        for file in &plan.files {
            app.engine.playlist_add(&file.to_string_lossy());
        }
        app.engine.play();
    }
    app.selected = app.engine.playlist_current().unwrap_or(0);
}

fn on_drop(hwnd: HWND, drop: HDROP) {
    let mut paths = Vec::new();
    unsafe {
        let count = DragQueryFileW(drop, 0xffff_ffff, None);
        for index in 0..count {
            let mut buf = vec![0u16; 1024];
            let n = DragQueryFileW(drop, index, Some(&mut buf));
            if n > 0 {
                let end = n.min(buf.len() as u32) as usize;
                paths.push(PathBuf::from(String::from_utf16_lossy(&buf[..end])));
            }
        }
        DragFinish(drop);
    }
    with_app(|app| open_paths(app, &paths, true));
    invalidate_all();
    let _ = hwnd;
}

fn on_timer(hwnd: HWND) {
    let mut dirty = false;
    with_app(|app| {
        while let Ok(track) = app.companion_rx.try_recv() {
            app.companion = track;
            dirty = true;
        }
        if app.engine.state() == PlayState::Playing {
            dirty = true;
        }
    });
    if dirty && kind_of(hwnd) == 0 {
        invalidate_all();
    }
}

fn on_dpi(hwnd: HWND, wparam: WPARAM) {
    let dpi = (wparam.0 >> 16) as u32;
    with_app(|app| {
        if !app.manual_scale {
            app.scale = IntegerScale::from_dpi(dpi);
            resize_all(app);
        }
    });
    place_from_lock();
    let _ = hwnd;
}

fn on_setting(lparam: LPARAM) {
    if lparam.0 == 0 {
        return;
    }
    let name = unsafe { PCWSTR(lparam.0 as *const u16).to_string() }.unwrap_or_default();
    if !is_theme_setting(&name) {
        return;
    }
    with_app(apply_auto_theme);
    invalidate_all();
}

fn on_media_button(button: i32) {
    let command = if button == SystemMediaTransportControlsButton::Play.0
        || button == SystemMediaTransportControlsButton::Pause.0
    {
        Some(Command::PlayPause)
    } else if button == SystemMediaTransportControlsButton::Next.0 {
        Some(Command::Next)
    } else if button == SystemMediaTransportControlsButton::Previous.0 {
        Some(Command::Previous)
    } else if button == SystemMediaTransportControlsButton::Stop.0 {
        Some(Command::Stop)
    } else {
        None
    };
    with_app(|app| dispatch(app, command));
    invalidate_all();
}

fn on_command(hwnd: HWND, id: u32) {
    with_app(|app| match id {
        1 => set_appearance(app, Appearance::Bone),
        2 => set_appearance(app, Appearance::Charcoal),
        3 => set_appearance(app, Appearance::Auto),
        4 => {
            let paths = pick_paths(hwnd, false);
            open_paths(app, &paths, true);
        }
        5 => app.follow = !app.follow,
        6 => {
            show_settings(app);
        }
        7 => {
            app.scale = app.scale.toggle();
            app.manual_scale = true;
            resize_all(app);
        }
        8 => unsafe { PostQuitMessage(0) },
        100..=109 => {
            let index = (id - 100) as usize;
            if let Some(name) = PRESETS.get(index) {
                app.engine.apply_preset(name);
            }
        }
        200 => app.engine.set_eq_enabled(!app.engine.eq_enabled()),
        _ => {}
    });
    invalidate_all();
    place_from_lock();
}

fn show_menu(hwnd: HWND) {
    let menu = unsafe { CreatePopupMenu() }.unwrap_or_default();
    if menu.0.is_null() {
        return;
    }
    let (appearance, follow, scale) = with_app(|app| (app.appearance, app.follow, app.scale))
        .unwrap_or((Appearance::Bone, true, IntegerScale::One));
    let mark = |selected: bool| {
        if selected {
            MF_STRING | MF_CHECKED
        } else {
            MF_STRING
        }
    };
    unsafe {
        let _ = AppendMenuW(
            menu,
            mark(appearance == Appearance::Bone),
            1,
            w!("Ulm Studio (Bone)"),
        );
        let _ = AppendMenuW(
            menu,
            mark(appearance == Appearance::Charcoal),
            2,
            w!("Ulm Studio (Charcoal)"),
        );
        let _ = AppendMenuW(
            menu,
            mark(appearance == Appearance::Auto),
            3,
            w!("Auto (Match Windows)"),
        );
        let _ = AppendMenuW(menu, MF_STRING, 4, w!("Load .wsz / ulm-skin…"));
        let _ = AppendMenuW(menu, MF_SEPARATOR, 0, PCWSTR::null());
        let _ = AppendMenuW(menu, mark(follow), 5, w!("Follow external media when idle"));
        let _ = AppendMenuW(menu, MF_STRING, 6, w!("Settings"));
        let scale_label = if scale == IntegerScale::Two {
            w!("Scale 1×")
        } else {
            w!("Scale 2×")
        };
        let _ = AppendMenuW(menu, MF_STRING, 7, scale_label);
        let _ = AppendMenuW(menu, MF_SEPARATOR, 0, PCWSTR::null());
        let _ = AppendMenuW(menu, MF_STRING, 8, w!("Quit Ulm"));
        let mut point = POINT::default();
        let _ = GetCursorPos(&mut point);
        let _ = TrackPopupMenu(
            menu,
            TPM_LEFTALIGN | TPM_RIGHTBUTTON,
            point.x,
            point.y,
            Some(0),
            hwnd,
            None,
        );
    }
}

fn show_preset_menu(hwnd: HWND) {
    let menu = unsafe { CreatePopupMenu() }.unwrap_or_default();
    if menu.0.is_null() {
        return;
    }
    unsafe {
        for (index, name) in PRESETS.iter().enumerate() {
            let wide: Vec<u16> = name.encode_utf16().chain(std::iter::once(0)).collect();
            let _ = AppendMenuW(menu, MF_STRING, 100 + index, PCWSTR(wide.as_ptr()));
        }
        let mut point = POINT::default();
        let _ = GetCursorPos(&mut point);
        let _ = TrackPopupMenu(
            menu,
            TPM_LEFTALIGN | TPM_RIGHTBUTTON,
            point.x,
            point.y,
            Some(0),
            hwnd,
            None,
        );
    }
}

fn show_settings(app: &App) {
    let s = app.scale.factor();
    unsafe {
        let _ = SetWindowPos(
            app.hwnds[3],
            None,
            80,
            80,
            (420.0 * s) as i32,
            (700.0 * s) as i32,
            SWP_NOZORDER,
        );
        let _ = ShowWindow(app.hwnds[3], SW_SHOW);
    }
}

fn set_appearance(app: &mut App, appearance: Appearance) {
    app.appearance = appearance;
    match appearance {
        Appearance::Bone => app.palette = SkinPalette::bone(),
        Appearance::Charcoal => app.palette = SkinPalette::charcoal(),
        Appearance::Auto => apply_auto_theme(app),
        Appearance::Custom => {}
    }
}

fn apply_auto_theme(app: &mut App) {
    if app.appearance != Appearance::Auto {
        return;
    }
    let light = read_apps_use_light_theme().unwrap_or(1);
    app.palette = match appearance_from_apps_use_light_theme(light) {
        Appearance::Charcoal => SkinPalette::charcoal(),
        _ => SkinPalette::bone(),
    };
}

fn read_apps_use_light_theme() -> Option<u32> {
    unsafe {
        let mut key = HKEY::default();
        let status = RegOpenKeyExW(
            HKEY_CURRENT_USER,
            w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"),
            Some(0),
            KEY_READ,
            &mut key,
        );
        if status.0 != 0 {
            return None;
        }
        let mut value = 1u32;
        let mut len = 4u32;
        let mut kind = REG_DWORD;
        let query = RegQueryValueExW(
            key,
            w!("AppsUseLightTheme"),
            None,
            Some(&mut kind),
            Some((&mut value as *mut u32).cast()),
            Some(&mut len),
        );
        let _ = RegCloseKey(key);
        if query.0 == 0 {
            Some(value)
        } else {
            None
        }
    }
}

fn toggle_shade(app: &mut App, id: CompactWindowId) {
    let index = index_of(id);
    app.shaded[index] = !app.shaded[index];
    let (w, h) = current_size(app, id);
    app.frames.resize(id, w, h, false);
}

fn toggle_visible(app: &mut App, index: usize) {
    app.frames.visible[index] = !app.frames.visible[index];
    let show = if app.frames.visible[index] {
        SW_SHOW
    } else {
        SW_HIDE
    };
    unsafe {
        let _ = ShowWindow(app.hwnds[index], show);
    }
    app.frames.rebuild_links();
}

fn hide_kind(kind: isize) {
    if !(1..=2).contains(&kind) {
        return;
    }
    with_app(|app| {
        app.frames.visible[kind as usize] = false;
        app.frames.rebuild_links();
        unsafe {
            let _ = ShowWindow(app.hwnds[kind as usize], SW_HIDE);
        }
    });
    invalidate_all();
}

fn resize_all(app: &mut App) {
    for id in CompactWindowId::ALL {
        let (w, h) = current_size(app, id);
        let rect = app.frames.rect(id);
        app.frames.resize(id, w, h, false);
        let _ = rect;
    }
}

fn current_size(app: &App, id: CompactWindowId) -> (f64, f64) {
    let shaded = app.shaded[index_of(id)];
    let (w, h) = scaled_window_size(
        shaded,
        app.playlist_w,
        app.playlist_h,
        id == CompactWindowId::Playlist,
        IntegerScale::One,
    );
    (w, h)
}

fn sync_scale_from_dpi(app: &mut App, hwnd: HWND) {
    let dpi = unsafe { GetDpiForWindow(hwnd) };
    if dpi > 0 {
        app.scale = IntegerScale::from_dpi(dpi);
        resize_all(app);
    }
}

struct Placement {
    hwnd: HWND,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    visible: bool,
}

fn placement(app: &App) -> Vec<Placement> {
    let s = app.scale.factor();
    CompactWindowId::ALL
        .into_iter()
        .map(|id| {
            let rect = app.frames.rect(id);
            let (w, h) = current_size(app, id);
            Placement {
                hwnd: app.hwnds[index_of(id)],
                x: (rect.x * s).round() as i32,
                y: (rect.y * s).round() as i32,
                w: (w * s).round() as i32,
                h: (h * s).round() as i32,
                visible: app.frames.visible[index_of(id)],
            }
        })
        .collect()
}

fn place_all(app: &App) {
    apply_placement(&placement(app));
}

fn place_from_lock() {
    if let Some(place) = with_app(|app| placement(app)) {
        apply_placement(&place);
    }
}

fn apply_placement(place: &[Placement]) {
    for item in place {
        unsafe {
            let _ = SetWindowPos(
                item.hwnd,
                None,
                item.x,
                item.y,
                item.w,
                item.h,
                SWP_NOZORDER | SWP_NOACTIVATE,
            );
            if !item.visible {
                let _ = ShowWindow(item.hwnd, SW_HIDE);
            }
        }
    }
}

fn work_area(hwnd: HWND, scale: f64) -> LogicalRect {
    unsafe {
        let monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
        let mut info = MONITORINFO {
            cbSize: std::mem::size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        if GetMonitorInfoW(monitor, &mut info).as_bool() {
            let rect = info.rcWork;
            return LogicalRect::new(
                rect.left as f64 / scale,
                rect.top as f64 / scale,
                (rect.right - rect.left) as f64 / scale,
                (rect.bottom - rect.top) as f64 / scale,
            );
        }
    }
    LogicalRect::new(0.0, 0.0, 1920.0, 1080.0)
}

fn refresh_after_input(hwnd: HWND) {
    let kind = kind_of(hwnd);
    if kind != 0 && kind != 3 {
        let hidden = with_app(|app| !app.frames.visible[kind as usize]).unwrap_or(false);
        if hidden {
            unsafe {
                let _ = ShowWindow(hwnd, SW_HIDE);
            }
        }
    }
    place_from_lock();
    invalidate_all();
}

fn invalidate_all() {
    with_app(|app| {
        for hwnd in app.hwnds {
            unsafe {
                let _ = InvalidateRect(Some(hwnd), None, false);
            }
        }
    });
}

fn client_point(hwnd: HWND, lparam: LPARAM) -> (f32, f32) {
    let x = (lparam.0 & 0xffff) as u16 as i16 as f32;
    let y = ((lparam.0 >> 16) & 0xffff) as u16 as i16 as f32;
    let scale = with_app(|app| app.scale.factor() as f32).unwrap_or(1.0);
    let _ = hwnd;
    (x / scale, y / scale)
}

fn screen_to_client_logical(app: &App, hwnd: HWND, mut point: POINT) -> (f32, f32) {
    unsafe {
        let _ = ScreenToClient(hwnd, &mut point);
    }
    let scale = app.scale.factor() as f32;
    (point.x as f32 / scale, point.y as f32 / scale)
}

fn logical_width(app: &App, hwnd: HWND) -> f32 {
    if hwnd == app.hwnds[2] {
        app.playlist_w as f32
    } else {
        CompactMetrics::WIDTH as f32
    }
}

fn focus_for(kind: isize) -> Focus {
    match kind {
        1 => Focus::Equalizer,
        2 => Focus::Playlist,
        3 => Focus::Settings,
        _ => Focus::Main,
    }
}

fn window_id(kind: isize) -> CompactWindowId {
    match kind {
        1 => CompactWindowId::Equalizer,
        2 => CompactWindowId::Playlist,
        _ => CompactWindowId::Main,
    }
}

fn index_of(id: CompactWindowId) -> usize {
    match id {
        CompactWindowId::Main => 0,
        CompactWindowId::Equalizer => 1,
        CompactWindowId::Playlist => 2,
    }
}

fn leak_id(id: &str) -> &'static str {
    match id {
        "play" => "play",
        "pause" => "pause",
        "stop" => "stop",
        "next" => "next",
        "prev" => "prev",
        "seek" => "seek",
        "volume" => "volume",
        "slider" => "slider",
        "eqon" => "eqon",
        "preset" => "preset",
        "shuffle" => "shuffle",
        "repeat" => "repeat",
        "open" => "open",
        "add" => "add",
        "rem" => "rem",
        "clear" => "clear",
        "eqwin" => "eqwin",
        "plwin" => "plwin",
        _ => "open",
    }
}

fn with_app<R>(f: impl FnOnce(&mut App) -> R) -> Option<R> {
    let mut guard = APP.lock().unwrap_or_else(|err| err.into_inner());
    guard.as_mut().map(f)
}

fn pick_paths(owner: HWND, folders: bool) -> Vec<PathBuf> {
    unsafe {
        let dialog: IFileOpenDialog =
            match CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER) {
                Ok(dialog) => dialog,
                Err(_) => return Vec::new(),
            };
        let mut flags = FOS_FORCEFILESYSTEM.0 | FOS_FILEMUSTEXIST.0;
        if folders {
            flags |= FOS_PICKFOLDERS.0;
        } else {
            flags |= FOS_ALLOWMULTISELECT.0;
        }
        if dialog
            .SetOptions(windows::Win32::UI::Shell::FILEOPENDIALOGOPTIONS(flags))
            .is_err()
        {
            return Vec::new();
        }
        if dialog.Show(Some(owner)).is_err() {
            return Vec::new();
        }
        if folders {
            return dialog
                .GetResult()
                .ok()
                .and_then(|item| shell_item_path(&item))
                .into_iter()
                .collect();
        }
        let Ok(items) = dialog.GetResults() else {
            return Vec::new();
        };
        let count = items.GetCount().unwrap_or(0);
        let mut paths = Vec::new();
        for index in 0..count {
            if let Ok(item) = items.GetItemAt(index) {
                if let Some(path) = shell_item_path(&item) {
                    paths.push(path);
                }
            }
        }
        paths
    }
}

unsafe fn shell_item_path(item: &IShellItem) -> Option<PathBuf> {
    let name = item.GetDisplayName(SIGDN_FILESYSPATH).ok()?;
    let text = name.to_string().ok()?;
    CoTaskMemFree(Some(name.as_ptr().cast()));
    Some(PathBuf::from(text))
}

fn attach_smtc(hwnd: HWND) -> Option<SystemMediaTransportControls> {
    unsafe {
        let interop: ISystemMediaTransportControlsInterop =
            factory::<SystemMediaTransportControls, ISystemMediaTransportControlsInterop>().ok()?;
        let controls: SystemMediaTransportControls = interop.GetForWindow(hwnd).ok()?;
        controls.SetIsEnabled(true).ok()?;
        controls.SetIsPlayEnabled(true).ok()?;
        controls.SetIsPauseEnabled(true).ok()?;
        controls.SetIsNextEnabled(true).ok()?;
        controls.SetIsPreviousEnabled(true).ok()?;
        controls.SetIsStopEnabled(true).ok()?;
        let handler = TypedEventHandler::<
            SystemMediaTransportControls,
            SystemMediaTransportControlsButtonPressedEventArgs,
        >::new(|_, args| {
            if let Some(args) = args.as_ref() {
                if let Ok(button) = args.Button() {
                    let raw = MAIN_HWND.load(Ordering::Relaxed);
                    if raw != 0 {
                        let hwnd = HWND(raw as *mut _);
                        let _ = PostMessageW(
                            Some(hwnd),
                            WM_APP_BUTTON,
                            WPARAM(button.0 as usize),
                            LPARAM(0),
                        );
                    }
                }
            }
            Ok(())
        });
        let _ = controls.ButtonPressed(&handler);
        Some(controls)
    }
}

fn publish_smtc(app: &App) {
    let Some(controls) = &app.smtc else {
        return;
    };
    let status = match app.engine.state() {
        PlayState::Playing => MediaPlaybackStatus::Playing,
        PlayState::Paused => MediaPlaybackStatus::Paused,
        PlayState::Stopped => MediaPlaybackStatus::Stopped,
    };
    let _ = controls.SetPlaybackStatus(status);
    if let Ok(updater) = controls.DisplayUpdater() {
        let _ = updater.SetType(MediaPlaybackType::Music);
        if let Ok(music) = updater.MusicProperties() {
            let _ = music.SetTitle(&HSTRING::from(app.engine.title()));
            let _ = music.SetArtist(&HSTRING::from(app.engine.artist()));
        }
        let _ = updater.Update();
    }
}

fn smtc_worker(tx: Sender<Option<ExternalTrack>>, rx: Receiver<TransportCmd>) {
    unsafe {
        let _ = RoInitialize(RO_INIT_MULTITHREADED);
    }
    loop {
        while let Ok(command) = rx.try_recv() {
            let _ = send_transport(command);
        }
        let _ = tx.send(poll_sessions());
        std::thread::sleep(Duration::from_millis(700));
    }
}

fn poll_sessions() -> Option<ExternalTrack> {
    let manager = GlobalSystemMediaTransportControlsSessionManager::RequestAsync()
        .ok()?
        .get()
        .ok()?;
    let sessions = manager.GetSessions().ok()?;
    let count = sessions.Size().unwrap_or(0);
    let mut tracks = Vec::new();
    for index in 0..count {
        if let Ok(session) = sessions.GetAt(index) {
            if let Some(track) = session_track(&session) {
                tracks.push(track);
            }
        }
    }
    crate::companion::pick_session(&tracks).cloned()
}

fn session_track(session: &GlobalSystemMediaTransportControlsSession) -> Option<ExternalTrack> {
    let aumid = session.SourceAppUserModelId().ok()?.to_string();
    let props = session.TryGetMediaPropertiesAsync().ok()?.get().ok()?;
    let title = props.Title().ok()?.to_string();
    let artist = props
        .Artist()
        .ok()
        .map(|value| value.to_string())
        .unwrap_or_default();
    let album = props
        .AlbumTitle()
        .ok()
        .map(|value| value.to_string())
        .unwrap_or_default();
    if title.trim().is_empty() {
        return None;
    }
    let timeline = session.GetTimelineProperties().ok();
    let position = timeline
        .as_ref()
        .and_then(|item| item.Position().ok())
        .map(|span| ticks_to_secs(span.Duration));
    let end = timeline
        .as_ref()
        .and_then(|item| item.EndTime().ok())
        .map(|span| ticks_to_secs(span.Duration));
    let start = timeline
        .as_ref()
        .and_then(|item| item.StartTime().ok())
        .map(|span| ticks_to_secs(span.Duration));
    let duration = match (start, end) {
        (Some(start), Some(end)) if end > start => Some(end - start),
        (_, Some(end)) if end > 0.0 => Some(end),
        _ => None,
    };
    let playing = session
        .GetPlaybackInfo()
        .ok()
        .and_then(|info| info.PlaybackStatus().ok())
        == Some(GlobalSystemMediaTransportControlsSessionPlaybackStatus::Playing);
    Some(ExternalTrack {
        source: classify_smtc_source(&aumid, &title, &artist, &album),
        title,
        artist,
        duration_secs: duration,
        position_secs: position,
        playing,
    })
}

fn send_transport(command: TransportCmd) -> windows::core::Result<()> {
    let manager = GlobalSystemMediaTransportControlsSessionManager::RequestAsync()?.get()?;
    let session = manager.GetCurrentSession().or_else(|_| {
        let sessions = manager.GetSessions()?;
        sessions.GetAt(0)
    })?;
    let op = match command {
        TransportCmd::Toggle => session.TryTogglePlayPauseAsync()?,
        TransportCmd::Next => session.TrySkipNextAsync()?,
        TransportCmd::Previous => session.TrySkipPreviousAsync()?,
    };
    let _ = op.get()?;
    Ok(())
}
