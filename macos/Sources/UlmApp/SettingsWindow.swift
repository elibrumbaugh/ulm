import AppKit
import SwiftUI
import UlmCore

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RamsTokens.grid12) {
                header
                section("WINDOW") {
                    Picker("Scale", selection: $model.scale) {
                        Text("1×").tag(1.0)
                        Text("1.25×").tag(1.25)
                        Text("1.5×").tag(1.5)
                        Text("2×").tag(2.0)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.scale) { _, value in
                        model.applyScale(value)
                    }
                    Toggle("Always on top", isOn: $model.alwaysOnTop)
                        .onChange(of: model.alwaysOnTop) { _, value in
                            model.applyAlwaysOnTop(value)
                        }
                    Toggle("Show menu bar icon", isOn: $model.menuBar)
                        .onChange(of: model.menuBar) { _, value in
                            model.applyMenuBar(value)
                        }
                    Toggle("Show song title in menu bar", isOn: $model.menuBarTitle)
                        .disabled(!model.menuBar)
                        .onChange(of: model.menuBarTitle) { _, value in
                            model.applyMenuBarTitle(value)
                        }
                    Picker("Title style", selection: $model.menuBarTitleStyle) {
                        Text("Title").tag(MenuBarTitleStyle.title.rawValue)
                        Text("Artist – Title").tag(MenuBarTitleStyle.artistTitle.rawValue)
                        Text("Title – Artist").tag(MenuBarTitleStyle.titleArtist.rawValue)
                    }
                    .disabled(!model.menuBar || !model.menuBarTitle)
                    .onChange(of: model.menuBarTitleStyle) { _, value in
                        model.applyMenuBarTitleStyle(value)
                    }
                    Toggle("Auto-hide EQ during companion playback", isOn: $model.autoHideEq)
                        .onChange(of: model.autoHideEq) { _, value in
                            model.applyAutoHideEq(value)
                        }
                    Picker("Mini layout", selection: $model.miniLayout) {
                        Text("Tile").tag("tile")
                        Text("Deck").tag("deck")
                        Text("Strip").tag("strip")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.miniLayout) { _, value in
                        model.applyMiniLayout(value)
                    }
                    Picker("Mini size", selection: $model.miniSize) {
                        Text("S").tag("small")
                        Text("M").tag("medium")
                        Text("L").tag("large")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.miniSize) { _, value in
                        model.applyMiniSize(value)
                    }
                    Toggle("Mini always on top", isOn: $model.miniAlwaysOnTop)
                        .onChange(of: model.miniAlwaysOnTop) { _, value in
                            model.applyMiniAlwaysOnTop(value)
                        }
                    Toggle("Mini on all Spaces", isOn: $model.miniAllSpaces)
                        .onChange(of: model.miniAllSpaces) { _, value in
                            model.applyMiniAllSpaces(value)
                        }
                }
                section("APPEARANCE") {
                    Picker("Skin", selection: $model.appearance) {
                        Text("Ulm Studio (Bone)").tag("bone")
                        Text("Ulm Studio (Charcoal)").tag("charcoal")
                        Text("Auto (Match macOS)").tag("auto")
                        Text("Custom").tag("custom")
                    }
                    .onChange(of: model.appearance) { _, value in
                        model.applyAppearance(value)
                    }
                    HStack(spacing: RamsTokens.grid8) {
                        Text(model.skinName)
                            .font(.system(size: 13))
                            .foregroundStyle(model.ink)
                        Spacer()
                        Button("Load .wsz / ulm-skin…") { model.chooseSkin() }
                    }
                }
                section("PLAYBACK") {
                    Picker("ReplayGain", selection: $model.replayGain) {
                        Text("Off").tag(0)
                        Text("Track").tag(1)
                        Text("Album").tag(2)
                    }
                    .onChange(of: model.replayGain) { _, value in
                        model.applyReplayGain(value)
                    }
                    Toggle("Gapless playback", isOn: $model.gapless)
                        .onChange(of: model.gapless) { _, value in
                            model.applyGapless(value)
                        }
                    Toggle("Follow Spotify & YouTube Music when idle", isOn: $model.followExternal)
                        .onChange(of: model.followExternal) { _, value in
                            model.applyFollowExternal(value)
                        }
                    if let note = model.companionNote {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(model.muted)
                    }
                    Toggle("Live visualizer for Spotify & YouTube Music", isOn: $model.liveVisualizer)
                        .onChange(of: model.liveVisualizer) { _, value in
                            model.applyLiveVisualizer(value)
                        }
                    Text(model.liveVisualizerNote)
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                    Text(model.outputInfo)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(model.muted)
                }
                section("SPOTIFY QUEUE") {
                    Text("Optional. Spotify’s local API does not expose Up Next, so Ulm can read the queue with your own Spotify Developer Client ID.")
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                    TextField("Spotify Client ID", text: $model.spotifyClientID)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: model.spotifyClientID) { _, value in
                            model.applySpotifyClientID(value)
                        }
                    Text("Redirect URI: \(spotifyRedirectURI)")
                        .font(.system(size: 12).monospaced())
                        .foregroundStyle(model.muted)
                        .textSelection(.enabled)
                    HStack(spacing: RamsTokens.grid8) {
                        Button(model.spotifyConnected ? "Reconnect Spotify" : "Connect Spotify") {
                            model.connectSpotify()
                        }
                        if model.spotifyConnected {
                            Button("Disconnect") { model.disconnectSpotify() }
                        }
                    }
                    Text(model.spotifyNote)
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                    if model.spotifyNeedsReconnect {
                        Text("Reconnect Spotify to enable search, queue & likes.")
                            .font(.system(size: 12))
                            .foregroundStyle(model.ink)
                    }
                }
                section("YOUTUBE MUSIC BRIDGE") {
                    Text(model.ytmBridgeNote)
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                    Text("1. Reveal the extension folder.\n2. Open chrome://extensions, arc://extensions, brave://extensions, or edge://extensions.\n3. Turn on Developer mode.\n4. Choose Load unpacked and select the revealed ytm-bridge folder.\n5. Open music.youtube.com.")
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                    HStack(spacing: RamsTokens.grid8) {
                        Button("Reveal Extension Folder") { model.revealYtmBridgeFolder() }
                        Button("Copy Path") { model.copyYtmBridgePath() }
                    }
                    Text(model.ytmBridgePath)
                        .font(.system(size: 11).monospaced())
                        .foregroundStyle(model.muted)
                        .textSelection(.enabled)
                    Text("If the extension is not installed, Ulm keeps the existing AppleScript fallback.")
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                }
                section("KEYBOARD") {
                    Toggle("Global hotkeys", isOn: $model.globalHotkeys)
                        .onChange(of: model.globalHotkeys) { _, value in
                            model.applyGlobalHotkeys(value)
                        }
                    Text("⌃⌥Space play/pause, ⌃⌥← previous, ⌃⌥→ next, ⌃⌥U show/hide, ⌃⌥J jump. No Accessibility permission.")
                        .font(.system(size: 12))
                        .foregroundStyle(model.muted)
                    VStack(alignment: .leading, spacing: RamsTokens.grid4) {
                        ForEach(SettingsModel.shortcuts, id: \.0) { row in
                            HStack {
                                Text(row.0)
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(model.ink)
                                    .frame(width: 92, alignment: .leading)
                                Text(row.1)
                                    .font(.system(size: 12))
                                    .foregroundStyle(model.muted)
                                Spacer()
                            }
                        }
                    }
                }
            }
            .padding(RamsTokens.grid12 * 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 420, minHeight: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(model.surface)
        .preferredColorScheme(model.preferredColorScheme)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: RamsTokens.grid4) {
            Text("Ulm")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(model.ink)
            Text("Compact music player")
                .font(.system(size: 12))
                .foregroundStyle(model.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: RamsTokens.grid8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .tracking(0.8)
                .foregroundStyle(model.tertiary)
            VStack(alignment: .leading, spacing: RamsTokens.grid8) {
                content()
            }
            .padding(RamsTokens.grid12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(model.recessed)
            .overlay(
                RoundedRectangle(cornerRadius: RamsTokens.grid8, style: .continuous)
                    .stroke(model.hairline, lineWidth: RamsTokens.hairlineWidth)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

final class SettingsModel: ObservableObject {
    @Published var scale: Double
    @Published var skinName: String
    @Published var appearance: String
    @Published var replayGain: Int
    @Published var gapless: Bool
    @Published var followExternal: Bool
    @Published var companionNote: String?
    @Published var outputInfo: String
    @Published var liveVisualizer: Bool
    @Published var liveVisualizerNote: String
    @Published var spotifyClientID: String
    @Published var spotifyConnected: Bool
    @Published var spotifyNote: String
    @Published var usesDarkChrome: Bool
    @Published var alwaysOnTop: Bool
    @Published var menuBar: Bool
    @Published var menuBarTitle: Bool
    @Published var menuBarTitleStyle: String
    @Published var autoHideEq: Bool
    @Published var globalHotkeys: Bool
    @Published var miniLayout: String
    @Published var miniSize: String
    @Published var miniAlwaysOnTop: Bool
    @Published var miniAllSpaces: Bool
    @Published var ytmBridgeNote: String
    @Published var ytmBridgePath: String
    @Published var spotifyNeedsReconnect: Bool

    weak var player: PlayerController?
    var onScale: ((IntegerScale) -> Void)?
    var onChromeChange: (() -> Void)?

    static let shortcuts: [(String, String)] = [
        ("Space", "Play / pause"),
        ("Z X C V B", "Previous, play, pause, stop, next"),
        ("← →", "Seek ±5 seconds"),
        ("↑ ↓", "Volume"),
        ("S / R", "Shuffle / repeat"),
        ("⌥G / ⌥E", "Equalizer / playlist"),
        ("J / ⌘J", "Jump to track"),
        ("L", "Like / save current companion track"),
        ("⌘C ⌘V ⌘X ⌘A", "Copy, paste, cut, select all in text fields"),
        ("⌘O", "Open files"),
        ("⌘1 ⌘2 ⌘3", "Main, EQ, playlist"),
        ("⌘D", "Cycle 1×, 1.25×, 1.5×, 2× scale"),
        ("⌥⌘T", "Always on top"),
        ("⇧⌘M", "Mini player"),
        ("⌘,", "Settings"),
    ]

    init(player: PlayerController) {
        self.player = player
        scale = player.scale.factor
        skinName = player.palette.name
        appearance = player.appearance.rawValue
        replayGain = Int(player.engine.replayGain)
        gapless = player.engine.gapless
        followExternal = player.followExternal
        companionNote = player.companionNote
        outputInfo = Self.describeOutput(player)
        liveVisualizer = player.liveVisualizerEnabled
        liveVisualizerNote = player.liveVisualizerNote
        spotifyClientID = player.spotifySession.clientID
        spotifyConnected = player.spotifySession.connected
        spotifyNote = player.spotifySession.statusNote
        usesDarkChrome = player.settingsUsesDarkChrome
        alwaysOnTop = player.alwaysOnTop
        menuBar = player.menuBarEnabled
        menuBarTitle = player.menuBarTitleEnabled
        menuBarTitleStyle = player.menuBarTitleStyle.rawValue
        autoHideEq = player.autoHideEqInCompanion
        globalHotkeys = player.globalHotkeysEnabled
        miniLayout = player.mini.layout.rawValue
        miniSize = player.mini.size.rawValue
        miniAlwaysOnTop = player.mini.alwaysOnTop
        miniAllSpaces = player.mini.allSpaces
        ytmBridgeNote = player.ytmBridgeNote
        ytmBridgePath = Self.ytmBridgeFolderPath()
        spotifyNeedsReconnect = player.spotifySession.needsReconnect
    }

    var preferredColorScheme: ColorScheme? {
        if appearance == StudioAppearance.auto.rawValue {
            return nil
        }
        return usesDarkChrome ? .dark : .light
    }

    var nsAppearance: NSAppearance? {
        if appearance == StudioAppearance.auto.rawValue {
            return nil
        }
        return NSAppearance(named: usesDarkChrome ? .darkAqua : .aqua)
    }

    var surface: Color { usesDarkChrome ? RamsTokens.charcoalSurface : RamsTokens.boneSurface }
    var recessed: Color { usesDarkChrome ? RamsTokens.charcoalRecessed : RamsTokens.boneRecessed }
    var ink: Color { usesDarkChrome ? RamsTokens.charcoalInk : RamsTokens.ink }
    var muted: Color { usesDarkChrome ? RamsTokens.charcoalMuted : RamsTokens.muted }
    var tertiary: Color { usesDarkChrome ? RamsTokens.charcoalTertiary : RamsTokens.tertiary }
    var hairline: Color { usesDarkChrome ? RamsTokens.charcoalHairline : RamsTokens.hairline }

    func reload() {
        guard let player else { return }
        scale = player.scale.factor
        skinName = player.palette.name
        appearance = player.appearance.rawValue
        replayGain = Int(player.engine.replayGain)
        gapless = player.engine.gapless
        followExternal = player.followExternal
        companionNote = player.companionNote
        outputInfo = Self.describeOutput(player)
        liveVisualizer = player.liveVisualizerEnabled
        liveVisualizerNote = player.liveVisualizerNote
        spotifyClientID = player.spotifySession.clientID
        spotifyConnected = player.spotifySession.connected
        spotifyNote = player.spotifySession.statusNote
        usesDarkChrome = player.settingsUsesDarkChrome
        alwaysOnTop = player.alwaysOnTop
        menuBar = player.menuBarEnabled
        menuBarTitle = player.menuBarTitleEnabled
        menuBarTitleStyle = player.menuBarTitleStyle.rawValue
        autoHideEq = player.autoHideEqInCompanion
        globalHotkeys = player.globalHotkeysEnabled
        miniLayout = player.mini.layout.rawValue
        miniSize = player.mini.size.rawValue
        miniAlwaysOnTop = player.mini.alwaysOnTop
        miniAllSpaces = player.mini.allSpaces
        ytmBridgeNote = player.ytmBridgeNote
        ytmBridgePath = Self.ytmBridgeFolderPath()
        spotifyNeedsReconnect = player.spotifySession.needsReconnect
        onChromeChange?()
    }

    func revealYtmBridgeFolder() {
        let path = Self.ytmBridgeFolderPath()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func copyYtmBridgePath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.ytmBridgeFolderPath(), forType: .string)
    }

    static func ytmBridgeFolderPath() -> String {
        if playerSnapshotPath {
            return "Ulm.app/Contents/Resources/extensions/ytm-bridge"
        }
        let candidates = ytmBridgeFolderCandidates(
            bundleResourcePath: Bundle.main.resourceURL?.path,
            bundleParentPath: Bundle.main.bundleURL.deletingLastPathComponent().path,
            currentDirectory: FileManager.default.currentDirectoryPath
        )
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return path
        }
        return candidates.first ?? "extensions/ytm-bridge"
    }

    static var playerSnapshotPath = false

    func applyMenuBar(_ value: Bool) {
        player?.setMenuBar(value)
        reload()
    }

    func applyMenuBarTitle(_ value: Bool) {
        player?.setMenuBarTitle(value)
        reload()
    }

    func applyMenuBarTitleStyle(_ value: String) {
        guard let style = MenuBarTitleStyle(rawValue: value) else { return }
        player?.setMenuBarTitleStyle(style)
        reload()
    }

    func applyAutoHideEq(_ value: Bool) {
        player?.setAutoHideEqInCompanion(value)
        reload()
    }

    func applyGlobalHotkeys(_ value: Bool) {
        player?.setGlobalHotkeys(value)
        reload()
    }

    func applyAlwaysOnTop(_ value: Bool) {
        player?.setAlwaysOnTop(value)
        reload()
    }

    func applyMiniLayout(_ value: String) {
        guard let layout = MiniLayout(rawValue: value) else { return }
        player?.mini = miniApplyingLayout(player?.mini ?? .default, layout: layout)
        player?.persistMini()
        player?.refresh()
        reload()
    }

    func applyMiniSize(_ value: String) {
        guard let size = MiniSize(rawValue: value) else { return }
        player?.mini = miniApplyingSize(player?.mini ?? .default, size: size)
        player?.persistMini()
        player?.refresh()
        reload()
    }

    func applyMiniAlwaysOnTop(_ value: Bool) {
        player?.mini.alwaysOnTop = value
        player?.persistMini()
        player?.refresh()
        reload()
    }

    func applyMiniAllSpaces(_ value: Bool) {
        player?.mini.allSpaces = value
        player?.persistMini()
        player?.refresh()
        reload()
    }

    func applyScale(_ value: Double) {
        let next = IntegerScale.from(factor: value)
        player?.scale = next
        onScale?(next)
        player?.refresh()
    }

    func applyReplayGain(_ value: Int) {
        player?.engine.replayGain = Int32(value)
    }

    func applyGapless(_ value: Bool) {
        player?.engine.gapless = value
    }

    func applyFollowExternal(_ value: Bool) {
        player?.setFollowExternal(value)
        reload()
    }

    func applyLiveVisualizer(_ value: Bool) {
        player?.setLiveVisualizer(value)
        reload()
    }

    func applySpotifyClientID(_ value: String) {
        player?.spotifySession.setClientID(value)
    }

    func connectSpotify() {
        player?.spotifySession.connect()
        reload()
    }

    func disconnectSpotify() {
        player?.spotifySession.disconnect()
        reload()
    }

    func applyAppearance(_ value: String) {
        guard let mode = StudioAppearance(rawValue: value) else { return }
        player?.applyAppearance(mode)
        reload()
    }

    func chooseSkin() {
        guard let player else { return }
        presentSkinPanel(controller: player, restore: NSApp.keyWindow)
        reload()
    }

    private static func describeOutput(_ player: PlayerController) -> String {
        let device = player.engine.deviceActive ? "Default output device" : "Headless sink"
        let rate = player.engine.sampleRate
        return "\(device)  ·  \(rate) Hz"
    }
}
