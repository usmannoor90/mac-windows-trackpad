import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI
import TapwiseCore

// Child-process trust check used by the engine (see trustedInFreshProcess).
if CommandLine.arguments.contains("--ax-trusted") { exit(AXIsProcessTrusted() ? 0 : 1) }

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var iconSymbol = ""
    private let engine = Engine.shared
    private var window: NSWindow?
    private static let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)

    func applicationDidFinishLaunching(_ note: Notification) {
        if Self.takeNewName() { return }
        Self.retireOldCopy()
        Self.finishLoginMove()
        Prefs.load()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        updateIcon()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.updateIcon() }
        engine.beforeExit = { RightClickActions.shared.finishMoves() }
        engine.start()
        // killall sends SIGTERM, which skips applicationWillTerminate: let go of a
        // tap-drag's mouse button first, or it would stay down after we're gone.
        signal(SIGTERM, SIG_IGN)
        Self.termSource.setEventHandler { [engine] in engine.shutdown(); RightClickActions.shared.finishMoves(); exit(0) }
        Self.termSource.resume()
        RightClickActions.shared.start()
        CutBoard.shared.start()
        CloudMenu.shared.start()
        // First launch, or something still needs doing: open General (setup).
        if !UserDefaults.standard.bool(forKey: "welcomed") || !SetupCheck.allGood {
            UserDefaults.standard.set(true, forKey: "welcomed")
            open(SetupCheck.allGood ? nil : .general)
        }
    }

    /// The app's earlier names: Tapwise until 2.2.0, LiftDrop until 2.8.0.
    private static let oldNames = ["Tapwise.app", "LiftDrop.app"]

    /// Older copies update themselves in place, so after updating from LiftDrop this
    /// app still sits in LiftDrop.app. Move it to TouchSnap.app next to it and start
    /// again from there. True when it did (this copy is quitting).
    private static func takeNewName() -> Bool {
        let me = Bundle.main.bundleURL
        let new = me.deletingLastPathComponent().appendingPathComponent("TouchSnap.app")
        // shortcut: if a TouchSnap.app is already there, keep the old name; retireOldCopy cleans up next time.
        guard oldNames.contains(me.lastPathComponent),
              !FileManager.default.fileExists(atPath: new.path) else { return false }
        // The login item remembers the path: drop it here, add it back from the new path.
        let login = SMAppService.mainApp.status == .enabled
        if login { try? SMAppService.mainApp.unregister() }
        guard (try? FileManager.default.moveItem(at: me, to: new)) != nil else {
            if login { try? SMAppService.mainApp.register() }
            return false
        }
        UserDefaults.standard.set(login, forKey: "loginAfterRename")
        openAfterQuit(new)
        NSApp.terminate(nil)
        return true
    }

    private static func finishLoginMove() {
        guard UserDefaults.standard.bool(forKey: "loginAfterRename") else { return }
        UserDefaults.standard.removeObject(forKey: "loginAfterRename")
        try? SMAppService.mainApp.register()
    }

    /// A copy under an old name (same app id) would still launch at login and keep its
    /// Finder extension registered, so quit it and move it to the Trash (recoverable).
    /// Settings and permissions belong to the app id and stay.
    private static func retireOldCopy() {
        let me = Bundle.main.bundleURL.standardizedFileURL
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        where app.bundleURL?.standardizedFileURL != me && oldNames.contains(app.bundleURL?.lastPathComponent ?? "") {
            app.terminate()
        }
        for dir in ["/Applications", NSHomeDirectory() + "/Applications"] { for name in oldNames {
            let old = URL(fileURLWithPath: dir).appendingPathComponent(name)
            // A shortcut to this app (the README's Start at Login fix) is not an old copy.
            // Paths, not URLs: the app's own URL ends in "/", so the URLs never compare equal.
            guard old.resolvingSymlinksInPath().path != me.resolvingSymlinksInPath().path,
                  Bundle(url: old)?.bundleIdentifier == Bundle.main.bundleIdentifier else { continue }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
            p.arguments = ["-r", old.appendingPathComponent("Contents/PlugIns/TapwiseFinder.appex").path]
            try? p.run(); p.waitUntilExit()
            NSWorkspace.shared.recycle([old]) { _, _ in }
        } }
    }

    // Opening the app again from Finder or Launchpad shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        open(nil)
        return false
    }

    func applicationWillTerminate(_ note: Notification) {
        engine.shutdown()
        RightClickActions.shared.finishMoves()
    }

    private func updateIcon() {
        let symbol = engine.paused ? "hand.raised.slash" : StatusInfo.needsAttention ? "exclamationmark.triangle" : "hand.tap"
        let tip = "TouchSnap: \(StatusInfo.current.title)"
        if tip != statusItem.button?.toolTip { statusItem.button?.toolTip = tip }
        // A new image makes macOS redraw the icon on every screen, so only set one when it changes.
        guard symbol != iconSymbol else { return }
        iconSymbol = symbol
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "TouchSnap")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    // MARK: Window

    private func open(_ page: SettingsPage?) {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: RootView(page: page)))
            w.identifier = SettingsPage.windowID
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 820, height: 640))
            w.isReleasedWhenClosed = false
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) {
                [weak self] _ in
                self?.window = nil  // frees the SwiftUI views and their animations
                NSApp.setActivationPolicy(.accessory)  // back to menu-bar only
            }
            w.center()
            window = w
        } else {
            window?.contentViewController = NSHostingController(rootView: RootView(page: page))
        }
        window?.title = (page ?? .last).rawValue  // the page's name, as Apple's guidelines ask
        NSApp.setActivationPolicy(.regular)  // Dock icon and Cmd-Tab while the window is open
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        actions.removeAll()
        let header = NSMenuItem()
        header.view = headerView(StatusInfo.current)
        menu.addItem(header)

        var fixes: [NSMenuItem] = []
        if !SetupCheck.accessibilityGranted {
            fixes.append(item("Allow TouchSnap in \(SetupCheck.permissionName)\u{2026}", "Required to send clicks", "lock.shield") {
                SetupCheck.open(SetupCheck.accessibilityPane)
            })
        }
        if SetupCheck.macTapToClickOn {
            fixes.append(item("Turn Off macOS Tap to Click\u{2026}", "Otherwise every tap clicks twice", "exclamationmark.triangle") {
                SetupCheck.open(SetupCheck.trackpadPane)
            })
        }
        if SetupCheck.macDraggingOn {
            fixes.append(item("Turn Off \u{201C}Use Trackpad for Dragging\u{201D}\u{2026}", "It delays every tap", "exclamationmark.triangle") {
                SetupCheck.open(SetupCheck.pointerControlPane)
            })
        }
        if !fixes.isEmpty {
            menu.addItem(.separator())
            menu.addItem(sectionHeader("Needs Your Attention"))
            fixes.forEach(menu.addItem)
        }

        menu.addItem(.separator())
        let openItem = item("Open TouchSnap\u{2026}", nil, "macwindow") { [weak self] in self?.open(nil) }
        openItem.keyEquivalent = ","
        menu.addItem(openItem)
        menu.addItem(item("Try Your Gestures\u{2026}", nil, "sparkles") { [weak self] in self?.open(.tryIt) })

        menu.addItem(.separator())
        menu.addItem(sectionHeader("Quick Switches"))
        for t in Prefs.all where !t.key.hasPrefix("cutPill") {
            let it = item(t.title, nil, t.symbol) { Prefs.set(t, !UserDefaults.standard.bool(forKey: t.key)) }
            it.state = UserDefaults.standard.bool(forKey: t.key) ? .on : .off
            it.isEnabled = !engine.paused
            menu.addItem(it)
        }

        menu.addItem(.separator())
        menu.addItem(item(engine.paused ? "Resume TouchSnap" : "Pause TouchSnap", nil,
                          engine.paused ? "play.circle" : "pause.circle") { [weak self] in
            self?.engine.paused.toggle()
            self?.updateIcon()
        })
        let login = item("Start at Login", nil, "power") { Prefs.setStartAtLogin(!Prefs.startAtLogin) }
        login.state = Prefs.startAtLogin ? .on : .off
        menu.addItem(login)
        menu.addItem(item("About TouchSnap", nil, "info.circle") { [weak self] in self?.open(.about) })
        menu.addItem(.separator())
        let quit = item("Quit TouchSnap", nil, nil) { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    /// Status block at the top: colored dot, headline, one line of detail.
    private func headerView(_ s: StatusInfo) -> NSView {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = s.color.cgColor
        dot.layer?.cornerRadius = 5
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 10),
                                     dot.heightAnchor.constraint(equalToConstant: 10)])
        let title = NSTextField(labelWithString: s.title)
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let detail = NSTextField(labelWithString: s.detail)
        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [dot, text])
        row.alignment = .centerY
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        row.frame.size = NSSize(width: max(row.fittingSize.width, 300), height: row.fittingSize.height)
        return row
    }

    private func sectionHeader(_ title: String) -> NSMenuItem {
        if #available(macOS 14, *) { return .sectionHeader(title: title) }
        let it = NSMenuItem(title: title.uppercased(), action: nil, keyEquivalent: "")
        it.isEnabled = false
        return it
    }

    private var actions: [() -> Void] = []

    private func item(_ title: String, _ detail: String?, _ symbol: String?, _ action: @escaping () -> Void) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
        it.target = self
        it.tag = actions.count
        actions.append(action)
        if let symbol { it.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        if let detail {
            if #available(macOS 14.4, *) { it.subtitle = detail } else { it.toolTip = detail }
        }
        return it
    }

    @objc private func run(_ sender: NSMenuItem) { actions[sender.tag]() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
