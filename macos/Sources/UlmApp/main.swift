import AppKit
import UlmCore

let args = CommandLine.arguments
if let index = args.firstIndex(of: "--snapshot"), args.indices.contains(index + 1) {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    UlmPreferences.isolateSnapshotStore()
    let controller = PlayerController(headless: true, snapshot: true)
    let out = URL(fileURLWithPath: args[index + 1], isDirectory: true)
    let mode = Snapshot.mode(from: args)
    let skin = Snapshot.skin(from: args)
    do {
        try Snapshot.captureAll(controller: controller, to: out, mode: mode, skin: skin)
        exit(0)
    } catch {
        fputs("snapshot failed: \(error)\n", stderr)
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
