import AppKit
import SwiftUI
import UlmCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = PlayerController()
    var docking: DockingController!
    var mainWC: CompactWindowController!
    var eqWC: CompactWindowController!
    var playlistWC: CompactWindowController!
    var miniWC: MiniWindowController?
    let miniMorph = MiniMorph()
    var miniMorphEntering = false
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
    var pendingOpenURLs: [URL] = []
    var didFinishLaunching = false
    var lastSkinAlert: String?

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
        controller.onSkinLoadFailed = { [weak self] message in
            self?.presentSkinFailure(message)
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
            self.syncMenuBar()
        }
        hotkeys.onAction = { [weak self] action in
            self?.handleHotkey(action)
        }
        menuBar.onPlayPause = { [weak self] in self?.controller.playPause() }
        menuBar.onNext = { [weak self] in self?.controller.nextTrack() }
        menuBar.onPrevious = { [weak self] in self?.controller.previousTrack() }
        menuBar.onLike = { [weak self] in self?.controller.toggleLike() }
        menuBar.onShowUlm = { [weak self] in self?.showUlm() }
        menuBar.onSettings = { [weak self] in self?.openSettings() }
        menuBar.onQuit = { NSApp.terminate(nil) }

        placeWindows()
        docking.applyScaleAndShade()
        if controller.mini.active {
            enterMini(persist: false)
        } else {
            mainWC.showWindow(nil)
            eqWC.showWindow(nil)
            playlistWC.showWindow(nil)
            docking.rebuildLinks()
            docking.rebuildChildWindows()
            applyWindowLevels()
            NSApp.activate(ignoringOtherApps: true)
            mainWC.window?.makeKeyAndOrderFront(nil)
        }

        installMenu()
        installKeys()
        hotkeys.setEnabled(controller.globalHotkeysEnabled)
        menuBar.setEnabled(controller.menuBarEnabled)
        syncMenuBar()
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
            self.syncMenuBar()
        }
        controller.spotifySession.onUpdate = { [weak self] in
            self?.playlistWC.chrome.needsDisplay = true
            self?.settingsModel?.reload()
            self?.syncMenuBar()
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
        didFinishLaunching = true
        if !pendingOpenURLs.isEmpty {
            controller.openPaths(pendingOpenURLs, append: false)
            pendingOpenURLs.removeAll()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if didFinishLaunching {
            controller.openPaths(urls, append: controller.engine.playlistLength > 0)
        } else {
            pendingOpenURLs.append(contentsOf: urls)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        miniWC?.persistOrigin()
        controller.persistMini()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Compact chrome lives in NSPanels. Keep the player alive when an
        // NSOpenPanel closes; the main window close button still quits.
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if controller.mini.active {
            miniWC?.window?.makeKeyAndOrderFront(nil)
            return true
        }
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
        if controller.mini.active {
            controller.refreshMiniArt()
            miniWC?.chrome.art = controller.miniArtImage
            miniWC?.chrome.needsDisplay = true
        }
        nowPlaying.publish()
        syncMenuBar()
    }

    private func redraw() {
        docking.applyScaleAndShade()
        controller.syncCompanionCapture()
        mainWC.chrome.needsDisplay = true
        eqWC.chrome.needsDisplay = true
        playlistWC.chrome.needsDisplay = true
        if controller.mini.active {
            controller.refreshMiniArt()
            if !miniMorph.isRunning {
                miniWC?.applySize(animated: !MotionTokens.keyboardEvent)
            }
            miniWC?.chrome.art = controller.miniArtImage
            miniWC?.chrome.needsDisplay = true
            miniWC?.applyLevelAndSpaces()
        }
        settingsModel?.reload()
        applySettingsAppearance()
        applyWindowLevels()
        hotkeys.setEnabled(controller.globalHotkeysEnabled)
        menuBar.setEnabled(controller.menuBarEnabled)
        syncMenuBar()
        nowPlaying.publish()
    }

    private func presentSkinFailure(_ message: String) {
        lastSkinAlert = message
        let alert = NSAlert()
        alert.messageText = "Could not load skin"
        alert.informativeText = "Ulm restored Ulm Studio. Choose another .wsz archive or ulm-skin folder."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
        lastSkinAlert = nil
        controller.lastError = nil
    }

    private func handleMain(_ action: String) {
        switch action {
        case "shade":
            controller.mainShaded.toggle()
        case "mini":
            enterMini()
            return
        case "close":
            NSApp.terminate(nil)
        case "prev":
            controller.previousTrack()
        case "play":
            controller.playLocalOrCompanion()
        case "pause":
            controller.pauseLocalOrCompanion()
        case "stop":
            controller.stopPlayback()
            return
        case "next":
            controller.nextTrack()
        case "shuffle":
            controller.toggleShuffle()
            return
        case "repeat":
            controller.cycleRepeat()
            return
        case "eqwin":
            guard controller.controlMatrix.equalizer.enabled else { return }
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
            guard controller.controlMatrix.playlistAdd.enabled else { return }
            presentOpenPanel(append: true, controller: controller, restore: playlistWC.window)
        case "rem":
            guard controller.controlMatrix.playlistRemove.enabled else { return }
            if controller.model.rows.indices.contains(controller.selectedPlaylistIndex) {
                _ = controller.engine.playlistRemove(controller.selectedPlaylistIndex)
                controller.selectedPlaylistIndex = min(
                    controller.selectedPlaylistIndex,
                    max(controller.engine.playlistLength - 1, 0)
                )
            }
        case "clear":
            guard controller.controlMatrix.playlistClear.enabled else { return }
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
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "Services")
        servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem)
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide Ulm", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(
            title: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit Ulm", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        menu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open…", action: #selector(openFiles), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Load Skin…", action: #selector(loadSkin), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Jump to Track…", action: #selector(openJump), keyEquivalent: "j")
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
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
        let miniItem = NSMenuItem(title: "Mini Player", action: #selector(toggleMiniPlayer), keyEquivalent: "m")
        miniItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(miniItem)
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
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.zoom(_:)), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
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
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        let helpItem = NSMenuItem()
        menu.addItem(helpItem)
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Ulm Help", action: #selector(openHelp), keyEquivalent: "?")
        helpItem.submenu = helpMenu
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = menu

        appMenu.items.forEach { item in
            if item.action == #selector(openSettings) {
                item.target = self
            } else if item.submenu == nil {
                item.target = NSApp
            }
        }
        fileMenu.items.forEach { item in
            if item.action == #selector(NSWindow.performClose(_:)) {
                item.target = nil
            } else {
                item.target = self
            }
        }
        editMenu.items.forEach { menuItem in
            if menuItem.action == #selector(editCut)
                || menuItem.action == #selector(editCopy)
                || menuItem.action == #selector(editPaste) {
                menuItem.target = self
            } else {
                menuItem.target = nil
            }
        }
        viewMenu.items.forEach { item in
            item.target = self
            item.submenu?.items.forEach { $0.target = self }
        }
        windowMenu.items.forEach { item in
            if item.action == #selector(toggleAlwaysOnTop) {
                item.target = self
            } else {
                item.target = nil
            }
        }
        helpMenu.items.forEach { $0.target = self }
    }

    @objc func openHelp() {
        if let url = URL(string: "https://github.com/elibrumbaugh/ulm") {
            NSWorkspace.shared.open(url)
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
            flashMiniKey("play")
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
                if controller.controlMatrix.equalizer.enabled {
                    toggleWindow(.equalizer)
                    controller.refresh()
                }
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
            flashMiniKey("prev")
        case "x":
            controller.playLocalOrCompanion()
            flashMiniKey("play")
        case "c":
            controller.pauseLocalOrCompanion()
            flashMiniKey("play")
        case "v":
            controller.stopPlayback()
            flashMiniKey("play")
        case "b":
            controller.nextTrack()
            flashMiniKey("next")
        case "s":
            controller.toggleShuffle()
        case "r":
            controller.cycleRepeat()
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
        miniWC?.applyLevelAndSpaces()
        alwaysOnTopItem?.state = controller.alwaysOnTop ? .on : .off
        syncMenuBar()
    }

    private func syncMenuBar() {
        guard controller.menuBarEnabled else { return }
        let matrix = controller.controlMatrix
        menuBar.sync(
            nowPlaying: MenuBarNowPlaying(
                title: controller.displayTitle,
                artist: controller.displayArtist,
                sourceLabel: controller.menuBarSourceLabel,
                hasTrack: controller.menuBarHasTrack,
                playing: controller.menuBarIsPlaying,
                paused: controller.menuBarIsPaused,
                liked: controller.currentLiked,
                playEnabled: matrix.play.enabled || matrix.pause.enabled,
                nextEnabled: matrix.next.enabled,
                previousEnabled: matrix.previous.enabled,
                likeEnabled: matrix.like.enabled,
                likeTooltip: matrix.like.tooltip
            ),
            showTitle: controller.menuBarTitleEnabled,
            style: controller.menuBarTitleStyle
        )
    }

    @objc func openJump() {
        jumpWC?.toggle(relativeTo: mainWC.window)
    }

    private func handleHotkey(_ action: GlobalHotkeys.Action) {
        switch action {
        case .playPause:
            controller.playPause()
            flashMiniKey("play")
        case .next:
            controller.nextTrack()
            flashMiniKey("next")
        case .previous:
            controller.previousTrack()
            flashMiniKey("prev")
        case .toggleVisible:
            toggleUlmVisible()
        case .jump:
            openJump()
        }
    }

    private func toggleUlmVisible() {
        if ulmHidden {
            showUlm()
        } else {
            ulmHidden = true
            mainWC.window?.orderOut(nil)
            eqWC.window?.orderOut(nil)
            playlistWC.window?.orderOut(nil)
            miniWC?.window?.orderOut(nil)
            jumpWC?.closeJump()
        }
    }

    private func showUlm() {
        ulmHidden = false
        if controller.mini.active {
            miniWC?.window?.makeKeyAndOrderFront(nil)
        } else {
            mainWC.window?.makeKeyAndOrderFront(nil)
            if controller.eqVisible { eqWC.window?.orderFront(nil) }
            if controller.playlistVisible { playlistWC.window?.orderFront(nil) }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func toggleMiniPlayer() {
        toggleMini(keyboard: MotionTokens.keyboardEvent)
    }

    func toggleMini(keyboard: Bool) {
        if controller.mini.active {
            exitMini(keyboard: keyboard)
        } else {
            enterMini(keyboard: keyboard)
        }
    }

    func enterMini(persist: Bool = true, keyboard: Bool = false) {
        let firstUse = UserDefaults.standard.object(forKey: MiniDefaultsKey.alwaysOnTop) == nil
        controller.mini = miniEntering(controller.mini, firstUse: firstUse)
        if persist { controller.persistMini() }
        jumpWC?.closeJump()
        ensureMiniWindow()
        miniWC?.applyLevelAndSpaces()
        controller.refreshMiniArt()
        miniWC?.chrome.art = controller.miniArtImage
        miniMorph.onOverlayClick = { [weak self] in self?.toggleMini(keyboard: false) }

        let reduce = MotionTokens.reduceMotion
        let live = miniMorph.presentationScreenFrame()
        let towerShot = MiniCapture.composite(windows: [mainWC.window, eqWC.window, playlistWC.window])
        let start = live ?? towerShot?.frame ?? MiniCapture.unionFrame([mainWC.window, eqWC.window, playlistWC.window])
        let animated = persist && !keyboard && start != nil && (mainWC.window?.isVisible == true || miniMorph.isRunning)
        guard animated, let start, let miniWindow = miniWC?.window else {
            miniMorph.cancel()
            hideTower()
            miniWC?.restoreOrPlace()
            miniWC?.showWindow(nil)
            miniWC?.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            settingsModel?.reload()
            return
        }

        miniWC?.morph.cancel()
        miniWC?.restoreOrPlace(front: false)
        let end = miniWindow.frame
        miniWindow.orderOut(nil)
        let incoming = MiniCapture.image(of: miniWC?.chrome ?? miniWindow.contentView!)
        let outgoing = towerShot?.image ?? MiniCapture.image(of: miniWindow)
        hideTower()
        miniMorphEntering = true
        let duration = MotionTokens.towerDuration(enteringMini: true, keyboard: false, reduceMotion: reduce)
        miniMorph.run(
            from: start,
            to: end,
            startRadius: 0,
            endRadius: CGFloat(miniCornerRadius(size: controller.mini.size)),
            outgoingImage: outgoing,
            incomingImage: incoming,
            duration: duration,
            reduceMotion: reduce,
            reduceTransparency: MotionTokens.reduceTransparency
        ) { [weak self] in
            self?.settleMiniWindows()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsModel?.reload()
    }

    func exitMini(keyboard: Bool = false) {
        miniWC?.persistOrigin()
        miniWC?.morph.cancel()
        controller.mini = miniLeaving(controller.mini)
        controller.persistMini()
        let reduce = MotionTokens.reduceMotion
        let live = miniMorph.presentationScreenFrame()
        guard let miniWindow = miniWC?.window, miniWindow.isVisible || live != nil || miniMorph.isRunning else {
            finishExitMini()
            return
        }
        if keyboard {
            miniMorph.cancel()
            finishExitMini()
            return
        }
        let start = live ?? miniWindow.frame
        let outgoing = MiniCapture.image(of: miniWindow) ?? MiniCapture.image(of: miniWC?.chrome ?? miniWindow.contentView!)
        miniWindow.orderOut(nil)
        showTowerWindows()
        let towerShot = MiniCapture.composite(windows: [mainWC.window, eqWC.window, playlistWC.window])
        let end = towerShot?.frame ?? mainWC.window?.frame ?? start
        hideTower()
        miniMorphEntering = false
        miniMorph.onOverlayClick = { [weak self] in self?.toggleMini(keyboard: false) }
        let duration = MotionTokens.towerDuration(enteringMini: false, keyboard: false, reduceMotion: reduce)
        miniMorph.run(
            from: start,
            to: end,
            startRadius: CGFloat(miniCornerRadius(size: miniWC?.player.mini.size ?? .medium)),
            endRadius: 0,
            outgoingImage: outgoing,
            incomingImage: towerShot?.image,
            duration: duration,
            reduceMotion: reduce,
            reduceTransparency: MotionTokens.reduceTransparency
        ) { [weak self] in
            self?.settleMiniWindows()
        }
    }

    private func settleMiniWindows() {
        if controller.mini.active {
            finishEnterMini()
        } else {
            finishExitMini()
        }
    }

    private func finishEnterMini() {
        guard controller.mini.active else { return }
        hideTower()
        miniWC?.chrome.endMorphContent()
        miniWC?.applyCornerRadius()
        miniWC?.window?.makeKeyAndOrderFront(nil)
        miniWC?.window?.invalidateShadow()
        miniWC?.persistOrigin()
        NSApp.activate(ignoringOtherApps: true)
        settingsModel?.reload()
    }

    private func finishExitMini() {
        guard !controller.mini.active else { return }
        miniWC?.chrome.endMorphContent()
        miniWC?.window?.orderOut(nil)
        showTowerWindows()
        docking.rebuildLinks()
        docking.rebuildChildWindows()
        applyWindowLevels()
        mainWC.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsModel?.reload()
    }

    private func showTowerWindows() {
        mainWC.showWindow(nil)
        if controller.eqVisible { eqWC.showWindow(nil) }
        if controller.playlistVisible { playlistWC.showWindow(nil) }
    }

    private func flashMiniKey(_ id: String) {
        guard controller.mini.active else { return }
        miniWC?.chrome.flashKeyboardKey(id)
    }

    private func ensureMiniWindow() {
        if miniWC != nil { return }
        let mini = MiniWindowController(player: controller)
        mini.onExitMini = { [weak self] in self?.exitMini() }
        mini.onStateChange = { [weak self] in
            self?.settingsModel?.reload()
            self?.miniWC?.chrome.needsDisplay = true
        }
        mini.chrome.onAction = { [weak self] action in
            self?.handleMini(action)
        }
        miniWC = mini
    }

    private func hideTower(after delay: TimeInterval = 0) {
        let hide = { [weak self] in
            self?.mainWC.window?.orderOut(nil)
            self?.eqWC.window?.orderOut(nil)
            self?.playlistWC.window?.orderOut(nil)
        }
        if delay <= 0 {
            hide()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: hide)
        }
    }

    private func handleMini(_ action: String) {
        switch action {
        case "prev":
            controller.previousTrack()
        case "play":
            controller.playPause()
        case "next":
            controller.nextTrack()
        case "moved":
            miniWC?.snapToScreen()
            miniWC?.persistOrigin()
            miniWC?.keepVisible()
            return
        case "expand":
            exitMini()
            return
        default:
            break
        }
        controller.refresh()
        miniWC?.keepVisible()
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
