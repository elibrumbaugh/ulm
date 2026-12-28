import SwiftUI
import UlmCore

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: RamsTokens.grid12) {
            header
            section("WINDOW") {
                Picker("Scale", selection: $model.scale) {
                    Text("1×").tag(1)
                    Text("2×").tag(2)
                }
                .pickerStyle(.segmented)
                .onChange(of: model.scale) { _, value in
                    model.applyScale(value)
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
                        .foregroundStyle(RamsTokens.ink)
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
                        .foregroundStyle(RamsTokens.muted)
                }
                Text(model.outputInfo)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(RamsTokens.muted)
            }
            section("KEYBOARD") {
                VStack(alignment: .leading, spacing: RamsTokens.grid4) {
                    ForEach(SettingsModel.shortcuts, id: \.0) { row in
                        HStack {
                            Text(row.0)
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(RamsTokens.ink)
                                .frame(width: 92, alignment: .leading)
                            Text(row.1)
                                .font(.system(size: 12))
                                .foregroundStyle(RamsTokens.muted)
                            Spacer()
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(RamsTokens.grid12 * 2)
        .frame(width: 420, height: 700)
        .background(RamsTokens.boneSurface)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: RamsTokens.grid4) {
            Text("Ulm")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(RamsTokens.ink)
            Text("Compact local player")
                .font(.system(size: 12))
                .foregroundStyle(RamsTokens.tertiary)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: RamsTokens.grid8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .tracking(0.8)
                .foregroundStyle(RamsTokens.tertiary)
            VStack(alignment: .leading, spacing: RamsTokens.grid8) {
                content()
            }
            .padding(RamsTokens.grid12)
            .background(RamsTokens.boneRecessed)
            .overlay(
                RoundedRectangle(cornerRadius: RamsTokens.grid8, style: .continuous)
                    .stroke(RamsTokens.hairline, lineWidth: RamsTokens.hairlineWidth)
            )
        }
    }
}

final class SettingsModel: ObservableObject {
    @Published var scale: Int
    @Published var skinName: String
    @Published var appearance: String
    @Published var replayGain: Int
    @Published var gapless: Bool
    @Published var followExternal: Bool
    @Published var companionNote: String?
    @Published var outputInfo: String

    weak var player: PlayerController?
    var onScale: ((IntegerScale) -> Void)?

    static let shortcuts: [(String, String)] = [
        ("Space", "Play / pause"),
        ("Z X C V B", "Previous, play, pause, stop, next"),
        ("← →", "Seek ±5 seconds"),
        ("↑ ↓", "Volume"),
        ("S / R", "Shuffle / repeat"),
        ("⌘O", "Open files"),
        ("⌘1 ⌘2 ⌘3", "Main, EQ, playlist"),
        ("⌘D", "Toggle 2× scale"),
        ("⌘,", "Settings"),
    ]

    init(player: PlayerController) {
        self.player = player
        scale = player.scale.rawValue
        skinName = player.palette.name
        appearance = player.appearance.rawValue
        replayGain = Int(player.engine.replayGain)
        gapless = player.engine.gapless
        followExternal = player.followExternal
        companionNote = player.companionNote
        outputInfo = Self.describeOutput(player)
    }

    func reload() {
        guard let player else { return }
        scale = player.scale.rawValue
        skinName = player.palette.name
        appearance = player.appearance.rawValue
        replayGain = Int(player.engine.replayGain)
        gapless = player.engine.gapless
        followExternal = player.followExternal
        companionNote = player.companionNote
        outputInfo = Self.describeOutput(player)
    }

    func applyScale(_ value: Int) {
        let next: IntegerScale = value == 2 ? .two : .one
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
