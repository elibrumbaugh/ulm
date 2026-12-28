import AppKit
import SwiftUI
import UlmCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = PlayerController()
    var docking: DockingController!
    var mainWC: CompactWindowController!
    var eqWC: CompactWindowController!
    var playlistWC: CompactWindowController!
    var settingsWindow: NSWindow?
    var settingsModel: SettingsModel?
    var timer: Timer?
    var keyMonitor: Any?
    let nowPlaying = NowPlayingBridge()
    let companion = ExternalNowPlayingMonitor()
    var appearanceObserver: NSKeyValueObservation?
    var alwaysOnTopItem: NSMenuItem?
    var jumpWC: JumpToTrackController?
    let hotkeys = GlobalHotkeys()
    let menuBar = MenuBarController()
    var ulmHidden = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        docking = DockingController(controller: controller)

        let mainView = MainPlayerView(controller: controller)
        let eqView = EqualizerView(controller: controller)
        let playlistView = PlaylistView(controller: controller)

        mainWC = CompactWindowController(id: .main, chrome: mainView, docking: docking)
        eqWC = CompactWindowController(id: .equalizer, chrome: eqView, docking: docking)
        playlistWC = CompactWindowController(id: .playlist, chrome: playlistView, docking: docking)
        docking.register(mainWC)
        docking.register(eqWC)
        docking.register(playlistWC)

        mainView.onAction = { [weak self] action in self?.handleMain(action) }
        eqView.onAction = { [weak self] action in self?.handleEq(action) }
        playlistView.onAction = { [weak self] action in self?.handlePlaylist(action) }

        controller.onChange = { [weak self] in
            self?.redraw()
        }
        controller.onEqAutoHide = { [weak self] hide in
            guard let self else { return }
            if hide {
                self.docking.hide(.equalizer)
            } else {
                self.docking.show(.equalizer)
            }
            self.controller.eqVisible = self.eqWC.window?.isVisible ?? false
        }
        jumpWC = JumpToTrackController(player: controller)
        jumpWC?.onClose = { [weak self] in
            self?.mainWC.window?.makeKeyAndOrderFront(nil)
        }
        companion.ytmBridge = controller.ytmBridge
        controller.ytmBridge.onUpdate = { [weak self] in
            guard let self else { return }
            if let track = self.controller.ytmBridge.latestTrack,
               self.controller.preferredSource != .local,
               self.controller.preferredSource != .spotify {
                self.controller.companion = track
            }
            self.controller.syncCompanionCapture()
            self.playlistWC.chrome.needsDisplay = true
            self.settingsModel?.reload()
        }
        hotkeys.onAction = { [weak self] action in
            self?.handleHotkey(action)
        }
        menuBar.onPlayPause = { [weak self] in self?.controller.playPause() }
        menuBar.onNext = { [weak self] in self?.controller.nextTrack() }
        menuBar.onPrevious = { [weak self] in self?.controller.previousTrack() }
        menuBar.onToggleVisible = { [weak self] in self?.toggleUlmVisible() }
        menuBar.onAlwaysOnTop = { [weak self] in self?.controller.toggleAlwaysOnTop() }
        menuBar.onSettings = { [weak self] in self?.openSettings() }

        placeWindows()
        docking.applyScaleAndShade()
        mainWC.showWindow(nil)
        eqWC.showWindow(nil)
        playlistWC.showWindow(nil)
        docking.rebuildLinks()
        docking.rebuildChildWindows()
        applyWindowLevels()
        NSApp.activate(ignoringOtherApps: true)
        mainWC.window?.makeKeyAndOrderFront(nil)

        installMenu()
        installKeys()
        hotkeys.setEnabled(controller.globalHotkeysEnabled)
        menuBar.setEnabled(controller.menuBarEnabled)
        menuBar.alwaysOnTop = controller.alwaysOnTop
        menuBar.rebuildMenu()
        nowPlaying.install(controller: controller)
        controller.companionMonitor = companion
        companion.onUpdate = { [weak self] track in
            guard let self else { return }
            self.controller.companion = track
            self.controller.companionNote = self.companion.permissionNote
            self.controller.syncCompanionCapture()
            self.mainWC.chrome.needsDisplay = true
            self.playlistWC.chrome.needsDisplay = true
            self.settingsModel?.reload()
            self.nowPlaying.publish()
        }
        controller.spotifySession.onUpdate = { [weak self] in
            self?.playlistWC.chrome.needsDisplay = true
            self?.settingsModel?.reload()
        }
        if controller.followExternal {
            companion.start()
        }
        controller.syncCompanionCapture()
        appearanceObserver = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            self?.controller.applyAutoAppearanceIfNeeded()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
                self?.tick()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Compact chrome lives in NSPanels. Keep the player alive when an
        // NSOpenPanel closes; the main window close button still quits.
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWC?.showWindow(nil)
            eqWC?.showWindow(nil)
            playlistWC?.showWindow(nil)
        }
        mainWC?.window?.makeKeyAndOrderFront(nil)
        return true
    }

    private func placeWindows() {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let size = scaledWindowSize(shaded: false, scale: controller.scale)
        let w = CGFloat(size.width)
        let h = CGFloat(size.height)
        let origin = NSPoint(x: screen.midX - w / 2, y: screen.midY + 40)
        mainWC.window?.setFrame(NSRect(x: origin.x, y: origin.y, width: w, height: h), display: true)
        eqWC.window?.setFrame(NSRect(x: origin.x, y: origin.y - h, width: w, height: h), display: true)
        playlistWC.window?.setFrame(NSRect(x: origin.x, y: origin.y - h * 2, width: w, height: h), display: true)
        docking.rebuildLinks()
    }

    private func tick() {
        controller.syncCompanionCapture()
        mainWC.chrome.needsDisplay = true
        if controller.engine.state == .playing || controller.showingCompanion {
            playlistWC.chrome.needsDisplay = true
        }
        nowPlaying.publish()
    }

    private func redraw() {
        docking.applyScaleAndShade()
        controller.syncCompanionCapture()
        mainWC.chrome.needsDisplay = true
        eqWC.chrome.needsDisplay = true
        playlistWC.chrome.needsDisplay = true
        settingsModel?.reload()
        applySettingsAppearance()
        applyWindowLevels()
        hotkeys.setEnabled(controller.globalHotkeysEnabled)
        menuBar.setEnabled(controller.menuBarEnabled)
        nowPlaying.publish()
        if let error = controller.lastError {
            mainWC.window?.title = error
        }
    }

    private func handleMain(_ action: String) {
        switch action {
        case "shade":
            controller.mainShaded.toggle()
        case "close":
            NSApp.terminate(nil)
        case "prev":
            controller.previousTrack()
        case "play":
            controller.playLocalOrCompanion()
        case "pause":
            controller.pauseLocalOrCompanion()
        case "stop":
            if !controller.showingCompanion {
                _ = controller.engine.stop()
            }
        case "next":
            controller.nextTrack()
        case "shuffle":
            controller.engine.shuffle.toggle()
        case "repeat":
            _ = controller.engine.cycleRepeat()
        case "eqwin":
            toggleWindow(.equalizer)
        case "plwin":
            toggleWindow(.playlist)
        case "alwaysontop":
            controller.toggleAlwaysOnTop()
            return
        case "open":
            presentOpenPanel(append: false, controller: controller, restore: mainWC.window)
        case "source":
            controller.cycleSource()
        case "focus":
            controller.focusActiveSource()
            return
        case "like":
            controller.toggleLike()
            return
        default:
            break
        }
        controller.refresh()
    }

    private func handleEq(_ action: String) {
        switch action {
        case "shade":
            controller.eqShaded.toggle()
        case "close":
            toggleWindow(.equalizer)
        case "eqon":
            controller.engine.eqEnabled.toggle()
        default:
            break
        }
        controller.refresh()
    }

    private func handlePlaylist(_ action: String) {
        switch action {
        case "shade":
            controller.playlistShaded.toggle()
        case "close":
            toggleWindow(.playlist)
        case "add":
            presentOpenPanel(append: true, controller: controller, restore: playlistWC.window)
        case "rem":
            if controller.model.rows.indices.contains(controller.selectedPlaylistIndex) {
                _ = controller.engine.playlistRemove(controller.selectedPlaylistIndex)
                controller.selectedPlaylistIndex = min(
                    controller.selectedPlaylistIndex,
                    max(controller.engine.playlistLength - 1, 0)
                )
            }
        case "clear":
            _ = controller.engine.playlistClear()
            controller.selectedPlaylistIndex = 0
        default:
            break
        }
        controller.refresh()
    }

    private func toggleWindow(_ id: CompactWindowID) {
        docking.toggle(id)
        controller.eqVisible = eqWC.window?.isVisible ?? false
        controller.playlistVisible = playlistWC.window?.isVisible ?? false
    }

    private func installMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Ulm", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit Ulm", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        menu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open…", action: #selector(openFiles), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Load Skin…", action: #selector(loadSkin), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Jump to Track…", action: #selector(openJump), keyEquivalent: "j")
        fileItem.submenu = fileMenu

        let editItem = NSMenuItem()
        menu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(editCut), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(editCopy), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(editPaste), keyEquivalent: "v")
        let matchStyle = NSMenuItem(
            title: "Paste and Match Style",
            action: Selector(("pasteAndMatchStyle:")),
            keyEquivalent: "V"
        )
        matchStyle.keyEquivalentModifierMask = [.command, .option]
        editMenu.addItem(matchStyle)
        editMenu.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        menu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Main Window", action: #selector(toggleMain), keyEquivalent: "1")
        viewMenu.addItem(withTitle: "Equalizer", action: #selector(toggleEq), keyEquivalent: "2")
        viewMenu.addItem(withTitle: "Playlist", action: #selector(togglePlaylist), keyEquivalent: "3")
        viewMenu.addItem(withTitle: "Cycle Scale", action: #selector(toggleScale), keyEquivalent: "d")
        viewMenu.addItem(NSMenuItem.separator())
        let appearanceItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Appearance")
        appearanceMenu.addItem(withTitle: "Ulm Studio (Bone)", action: #selector(useBone), keyEquivalent: "")
        appearanceMenu.addItem(withTitle: "Ulm Studio (Charcoal)", action: #selector(useCharcoal), keyEquivalent: "")
        appearanceMenu.addItem(withTitle: "Auto (Match macOS)", action: #selector(useAutoAppearance), keyEquivalent: "")
        appearanceMenu.addItem(NSMenuItem.separator())
        appearanceMenu.addItem(withTitle: "Load .wsz / ulm-skin…", action: #selector(loadSkin), keyEquivalent: "")
        appearanceItem.submenu = appearanceMenu
        viewMenu.addItem(appearanceItem)
        viewItem.submenu = viewMenu

        let windowItem = NSMenuItem()
        menu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        let alwaysItem = NSMenuItem(
            title: "Always on Top",
            action: #selector(toggleAlwaysOnTop),
            keyEquivalent: "t"
        )
        alwaysItem.keyEquivalentModifierMask = [.command, .option]
        alwaysItem.state = controller.alwaysOnTop ? .on : .off
        alwaysOnTopItem = alwaysItem
        windowMenu.addItem(alwaysItem)
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = menu
        NSApp.mainMenu?.items.forEach { item in
            if item.submenu?.title == "Edit" {
                item.submenu?.items.forEach { menuItem in
                    if menuItem.action == #selector(editCut)
                        || menuItem.action == #selector(editCopy)
                        || menuItem.action == #selector(editPaste) {
                        menuItem.target = self
                    } else {
                        menuItem.target = nil
                    }
                }
                return
            }
            item.submenu?.items.forEach { menuItem in
                menuItem.target = self
                menuItem.submenu?.items.forEach { $0.target = self }
            }
        }
        appMenu.items.first?.target = NSApp
        appMenu.items.last?.target = NSApp
        windowMenu.items.last?.target = nil
        editMenu.items.forEach { menuItem in
            if menuItem.action == #selector(editCut)
                || menuItem.action == #selector(editCopy)
                || menuItem.action == #selector(editPaste) {
                menuItem.target = self
            } else {
                menuItem.target = nil
            }
        }
    }

    @objc func editCut() { sendEditAction(#selector(NSText.cut(_:))) }
    @objc func editCopy() { sendEditAction(#selector(NSText.copy(_:))) }
    @objc func editPaste() { sendEditAction(#selector(NSText.paste(_:))) }

    private func sendEditAction(_ action: Selector) {
        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.makeKeyAndOrderFront(nil)
        } else if let jump = jumpWC?.window, jump.isVisible {
            jump.makeKeyAndOrderFront(nil)
        }
        NSApp.sendAction(action, to: nil, from: nil)
    }

    private func installKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let commandHeld = event.modifierFlags.contains(.command)
            let textFocused = self.textInputIsFocused()
            // ⌘J is owned by File › Jump to Track so the monitor does not toggle twice.
            if chars == "j", !commandHeld, !textFocused {
                self.openJump()
                return nil
            }
            if !shouldHandlePlaybackShortcut(commandHeld: commandHeld, textInputFocused: textFocused) {
                return event
            }
            if self.playlistWC.window?.firstResponder is PlaylistView,
               [125, 126, 36, 51, 117].contains(event.keyCode) {
                return event
            }
            return self.handleKey(event) ? nil : event
        }
    }

    private func textInputIsFocused() -> Bool {
        guard let window = NSApp.keyWindow else { return false }
        return keyWindowOwnsTextInput(
            windowIsKey: window.isKeyWindow,
            windowIsVisible: window.isVisible,
            responderIsText: isTextInputResponder(window.firstResponder)
        )
    }

    private func isTextInputResponder(_ responder: NSResponder?) -> Bool {
        if responder is NSTextView || responder is NSTextField {
            return true
        }
        if let view = responder as? NSView, view is NSText {
            return true
        }
        return false
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch event.keyCode {
        case 49:
            controller.playPause()
            return true
        case 123:
            controller.seek(by: -5)
            return true
        case 124:
            controller.seek(by: 5)
            return true
        case 126:
            controller.nudgeVolume(0.05)
            return true
        case 125:
            controller.nudgeVolume(-0.05)
            return true
        default:
            break
        }
        if event.modifierFlags.contains(.option) {
            switch chars {
            case "g":
                toggleWindow(.equalizer)
                controller.refresh()
                return true
            case "e":
                toggleWindow(.playlist)
                controller.refresh()
                return true
            default:
                break
            }
        }
        switch chars {
        case "z":
            controller.previousTrack()
        case "x":
            controller.playLocalOrCompanion()
        case "c":
            controller.pauseLocalOrCompanion()
        case "v":
            if !controller.showingCompanion {
                _ = controller.engine.stop()
            }
        case "b":
            controller.nextTrack()
        case "s":
            controller.engine.shuffle.toggle()
        case "r":
            _ = controller.engine.cycleRepeat()
        case "l":
            controller.toggleLike()
            return true
        default:
            return false
        }
        controller.refresh()
        return true
    }

    @objc func openFiles() {
        presentOpenPanel(append: false, controller: controller, restore: mainWC.window)
    }

    @objc func loadSkin() {
        presentSkinPanel(controller: controller, restore: mainWC.window)
    }

    @objc func toggleMain() { toggleWindow(.main) }
    @objc func toggleEq() { toggleWindow(.equalizer) }
    @objc func togglePlaylist() { toggleWindow(.playlist) }

    @objc func toggleScale() {
        controller.toggleScale()
    }

    @objc func toggleAlwaysOnTop() {
        controller.toggleAlwaysOnTop()
    }

    private func applyWindowLevels() {
        let level: NSWindow.Level = controller.alwaysOnTop ? .floating : .normal
        mainWC.window?.level = level
        eqWC.window?.level = level
        playlistWC.window?.level = level
        settingsWindow?.level = level
        jumpWC?.window?.level = controller.alwaysOnTop ? .floating : .modalPanel
        alwaysOnTopItem?.state = controller.alwaysOnTop ? .on : .off
        menuBar.alwaysOnTop = controller.alwaysOnTop
        menuBar.rebuildMenu()
    }

    @objc func openJump() {
        jumpWC?.toggle(relativeTo: mainWC.window)
    }

    private func handleHotkey(_ action: GlobalHotkeys.Action) {
        switch action {
        case .playPause:
            controller.playPause()
        case .next:
            controller.nextTrack()
        case .previous:
            controller.previousTrack()
        case .toggleVisible:
            toggleUlmVisible()
        case .jump:
            openJump()
        }
    }

    private func toggleUlmVisible() {
        ulmHidden.toggle()
        if ulmHidden {
            mainWC.window?.orderOut(nil)
            eqWC.window?.orderOut(nil)
            playlistWC.window?.orderOut(nil)
            jumpWC?.closeJump()
        } else {
            mainWC.window?.makeKeyAndOrderFront(nil)
            if controller.eqVisible { eqWC.window?.orderFront(nil) }
            if controller.playlistVisible { playlistWC.window?.orderFront(nil) }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc func useBone() {
        controller.applyAppearance(.bone)
    }

    @objc func useCharcoal() {
        controller.applyAppearance(.charcoal)
    }

    @objc func useAutoAppearance() {
        controller.applyAppearance(.auto)
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let model = SettingsModel(player: controller)
            model.onScale = { [weak self] scale in
                self?.controller.scale = scale
                self?.controller.refresh()
            }
            settingsModel = model
            model.onChromeChange = { [weak self] in
                self?.applySettingsAppearance()
            }
            let host = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(contentViewController: host)
            window.title = "Settings"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 420, height: 640))
            window.minSize = NSSize(width: 420, height: 420)
            settingsWindow = window
        }
        applyWindowLevels()
        settingsModel?.reload()
        applySettingsAppearance()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func applySettingsAppearance() {
        guard let window = settingsWindow, let model = settingsModel else { return }
        window.appearance = model.nsAppearance
        window.backgroundColor = model.usesDarkChrome
            ? NSColor(srgbRed: 20 / 255, green: 20 / 255, blue: 20 / 255, alpha: 1)
            : NSColor(srgbRed: 243 / 255, green: 241 / 255, blue: 236 / 255, alpha: 1)
        window.titlebarAppearsTransparent = false
    }
}
