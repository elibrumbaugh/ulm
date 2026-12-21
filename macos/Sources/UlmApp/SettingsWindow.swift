import SwiftUI
import UlmCore

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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
            section("SKIN") {
                HStack {
                    Text(model.skinName)
                        .font(.system(size: 13))
                    Spacer()
                    Button("Ulm Studio") { model.loadStudio() }
                    Button("Choose…") { model.chooseSkin() }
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
                Text(model.outputInfo)
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Color(white: 0.35))
            }
            section("KEYBOARD") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(SettingsModel.shortcuts, id: \.0) { row in
                        HStack {
                            Text(row.0)
                                .font(.system(size: 12).monospacedDigit())
                                .frame(width: 92, alignment: .leading)
                            Text(row.1)
                                .font(.system(size: 12))
                                .foregroundStyle(Color(white: 0.28))
                            Spacer()
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 420, height: 560)
        .background(Color(red: 243 / 255, green: 241 / 255, blue: 236 / 255))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ulm")
                .font(.system(size: 20, weight: .semibold))
            Text("Compact local player")
                .font(.system(size: 12))
                .foregroundStyle(Color(white: 0.38))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(white: 0.42))
            content()
        }
        .padding(12)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.black.opacity(0.18), lineWidth: 0.5)
        )
    }
}

final class SettingsModel: ObservableObject {
    @Published var scale: Int
    @Published var skinName: String
    @Published var replayGain: Int
    @Published var gapless: Bool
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
        replayGain = Int(player.engine.replayGain)
        gapless = player.engine.gapless
        outputInfo = Self.describeOutput(player)
    }

    func reload() {
        guard let player else { return }
        scale = player.scale.rawValue
        skinName = player.palette.name
        replayGain = Int(player.engine.replayGain)
        gapless = player.engine.gapless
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

    func loadStudio() {
        _ = player?.loadSkin(path: defaultStudioSkinPath())
        reload()
    }

    func chooseSkin() {
        guard let player else { return }
        presentSkinPanel(controller: player)
        reload()
    }

    private static func describeOutput(_ player: PlayerController) -> String {
        let device = player.engine.deviceActive ? "Default output device" : "Headless sink"
        let rate = player.engine.sampleRate
        return "\(device)  ·  \(rate) Hz"
    }
}
