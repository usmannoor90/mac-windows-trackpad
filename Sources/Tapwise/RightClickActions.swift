import AppKit
import TapwiseCore
import os

private let rcLog = Logger(subsystem: "io.github.usmannoor90.Tapwise", category: "finder")

/// Does the file work for Tapwise's Finder right-click menu. The sandboxed
/// extension can't change files, so it posts each click here.
final class RightClickActions {
    static let shared = RightClickActions()
    private let queue = DispatchQueue(label: "Tapwise.rightClick")
    /// Whether Finder shows hidden files. Read from Finder's setting when it has one.
    private(set) var showingHidden = RightClickActions.finderShowsHidden() ?? false

    /// Requests must be signed with the secret only the extension can read (see RCVerifier).
    private var verifier = RCVerifier(secret: nil)

    func start() {
        verifier = RCVerifier(secret: Self.loadOrCreateSecret())
        // Never stop the extension after an update: macOS has already swapped in the new one,
        // and Finder doesn't start a killed one again (the menu was gone until Finder restarted).
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init(RCNames.request), object: nil, queue: .main) { [weak self] n in
            // Any local program can post this: decode strictly, act only on known actions.
            guard let self, let s = n.object as? String, let req = RCRequest.decode(s) else { return }
            guard self.verifier.accept(req) else { rcLog.debug("request \(req.action.rawValue, privacy: .public): refused"); return }
            rcLog.debug("request \(req.action.rawValue, privacy: .public): ok")
            self.handle(req)
        }
        // The extension holds clicks made while Tapwise was starting until it hears this.
        dnc.postNotificationName(.init(RCNames.ready), object: nil, userInfo: nil, deliverImmediately: true)
        postHidden()
    }

    /// The secret on file, or a new random one, readable only by this user (and so
    /// by the extension, which reads it again for each request).
    private static func loadOrCreateSecret() -> String? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(RCNames.tokenPath)
        if let s = try? String(contentsOf: url, encoding: .utf8), s.count >= 64 { return s }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let secret = bytes.map { String(format: "%02x", $0) }.joined()
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(secret.utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            return nil  // no secret on file: every request is refused rather than trusted
        }
        return secret
    }

    func handle(_ req: RCRequest) {
        // Clicks come from Finder or from another app's file picker (an upload or
        // save window), signed by the extension, or from our own menu (CloudMenu).
        // Never in system or Library folders.
        let home = String(cString: getpwuid(getuid())!.pointee.pw_dir)
        guard rcRequestAllowed(req, home: home) else {
            // Say so: a silent refusal looks like a broken menu.
            if [.newFile, .newFolder, .paste].contains(req.action) {
                Self.alert("TouchSnap can\u{2019}t do that here", "TouchSnap doesn\u{2019}t create or move files in system folders like Library.")
            }
            return
        }
        let inFinder = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        switch req.action {
        case .newFile, .newFolder:
            queue.async {
                let result = Result { try rcCreate(req) }
                DispatchQueue.main.async {
                    switch result {
                    // A file picker shows the new item itself: don't pull Finder forward.
                    case .success(let url): if inFinder && rcRevealInWindow(url.deletingLastPathComponent(), home: home) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    case .failure(let e): Self.alert("Couldn't create the item", e.localizedDescription)
                    }
                }
            }
        case .openIn where req.option == RCNames.chooseApp:
            chooseApp(for: rcOpenURLs(req))
        case .openIn:
            // Only apps the user added on the Right-Click Menu page, looked up by id.
            let isTerminal = { (app: URL) in Bundle(url: app)?.bundleIdentifier.map(RCOpenCheck.terminals.contains) ?? false }
            guard let plan = rcOpenPlan(req, RCStore.load(), isTerminal: isTerminal) else { return }
            guard plan.app.pathExtension == "app", FileManager.default.fileExists(atPath: plan.app.path) else {
                Self.alert("Couldn\u{2019}t open the app", "\u{201C}\(plan.app.path)\u{201D} is gone. Remove it on TouchSnap\u{2019}s Right-Click Menu page or add it again.")
                return
            }
            NSWorkspace.shared.open(plan.urls, withApplicationAt: plan.app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                guard let error else { return }
                DispatchQueue.main.async { Self.alert("Couldn\u{2019}t open in \(plan.app.deletingPathExtension().lastPathComponent)", error.localizedDescription) }
            }
        case .cut, .paste:
            if req.action == .cut {
                CutBoard.shared.cut(req.items.map { URL(fileURLWithPath: $0) })
            } else {
                paste(into: URL(fileURLWithPath: req.target, isDirectory: true))
            }
        case .hiddenFiles:
            toggleHiddenFiles()
        case .copyPath, .copyName:
            break  // done by the extension itself
        }
    }

    /// Show Hidden Files: presses ⌘⇧. for the window whose menu was just
    /// clicked (Finder or a file picker), so it switches at once without restarting Finder.
    private func toggleHiddenFiles() {
        let before = Self.finderShowsHidden()
        let src = CGEventSource(stateID: .hidSystemState)
        let key = currentKeycode(of: ".") ?? 47  // 47: its place on a US keyboard
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(key), keyDown: down)
            e?.flags = [.maskCommand, .maskShift]
            e?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let after = Self.finderShowsHidden()
            // Use Finder's own setting when it changed; otherwise count the toggle.
            self.showingHidden = after != nil && after != before ? after! : !self.showingHidden
            self.postHidden()
        }
    }

    private func postHidden() {
        DistributedNotificationCenter.default().postNotificationName(
            .init(RCNames.hiddenChanged), object: showingHidden ? "1" : "0", userInfo: nil, deliverImmediately: true)
    }

    /// Finder's "AppleShowAllFiles" setting (a bool, or "YES"/"TRUE"/"1"), nil when unset.
    private static func finderShowsHidden() -> Bool? {
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        let v = CFPreferencesCopyAppValue("AppleShowAllFiles" as CFString, "com.apple.finder" as CFString)
        if let b = v as? Bool { return b }
        if let s = v as? String { return ["1", "yes", "true"].contains(s.lowercased()) }
        return nil
    }

    /// "Choose App…": pick any app, open the items in it, and (ticked by default)
    /// keep it in Open in for next time.
    private func chooseApp(for urls: [URL]) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Open"
        let what = urls.count == 1 ? "\u{201C}\(urls[0].lastPathComponent)\u{201D}" : "\(urls.count) items"
        panel.message = "Choose an app to open \(what)."
        let keep = NSButton(checkboxWithTitle: "Add to the \u{201C}Open in\u{201D} menu", target: nil, action: nil)
        keep.state = .on
        panel.accessoryView = keep
        panel.isAccessoryViewDisclosed = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let app = panel.url else { return }
        if keep.state == .on {
            var s = RCStore.load()
            s.rememberApp(name: (FileManager.default.displayName(atPath: app.path) as NSString).deletingPathExtension, path: app.path)
            RCStore.save(s)
        }
        let terminal = Bundle(url: app)?.bundleIdentifier.map(RCOpenCheck.terminals.contains) ?? false
        NSWorkspace.shared.open(terminal ? rcFoldersOnly(urls) : urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { Self.alert("Couldn\u{2019}t open in \(app.deletingPathExtension().lastPathComponent)", error.localizedDescription) }
        }
    }

    /// Before quitting: a move cut short between drives leaves half a file under its real name.
    /// shortcut: the app doesn't respond meanwhile; show progress if long moves turn out common.
    func finishMoves() { queue.sync {} }

    private func paste(into dir: URL) {
        let items = CutBoard.shared.takeForPaste()
        guard !items.isEmpty else { return }
        queue.async {
            // Across drives this copies then deletes, so it can take a while: off the main thread.
            let r = rcMove(items, into: dir)
            DispatchQueue.main.async {
                if !r.moved.isEmpty && rcRevealInWindow(dir, home: String(cString: getpwuid(getuid())!.pointee.pw_dir)) { NSWorkspace.shared.activateFileViewerSelecting(r.moved) }
                CutBoard.shared.movedByPasteHere(r.moved.count)
                guard !r.failed.isEmpty else { return }
                let lines = r.failed.prefix(5).map { "\u{2022} \($0.0.lastPathComponent): \($0.1.localizedDescription)" }
                Self.alert(r.failed.count == 1 ? "Couldn\u{2019}t move 1 item" : "Couldn\u{2019}t move \(r.failed.count) items",
                           lines.joined(separator: "\n") + (r.failed.count > 5 ? "\n\u{2026}" : ""))
            }
        }
    }

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
