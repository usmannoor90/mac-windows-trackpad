import AppKit
import ApplicationServices
import CoreGraphics

// Finder, Windows style: Return opens the selection, Delete/Backspace goes back.
// Only when Finder is frontmost, no modifier is held, and keyboard focus is on
// a file view (never while renaming, in the search box, or in a dialog).
let KEY_RETURN: Int64 = 36
let KEY_DELETE: Int64 = 51  // the Mac "delete" key = Backspace
let KEY_DOWN_ARROW: Int64 = 125
let KEY_LEFT_BRACKET: Int64 = 33
let KEY_X: Int64 = 7, KEY_C: Int64 = 8, KEY_V: Int64 = 9  // ANSI positions
// AXDesktop: the Desktop, an AXGroup told apart by its subrole.
let FINDER_FILE_VIEW_ROLES: Set<String> = ["AXList", "AXOutline", "AXBrowser", "AXTable", "AXDesktop"]
// Every key press and click passes through our event tap before any app sees
// it, so the tap callback must never wait on anything. Whether Finder is
// frontmost with a file view focused is polled on a background thread this
// often; the callback only reads the result.
let FINDER_POLL_SECONDS = 0.1
// Launcher panels that take the keyboard while Finder stays frontmost (and its
// file view stays "focused" inside Finder). macOS won't say which app has
// keyboard focus, so the keys are left alone whenever one of these apps has a
// panel on screen. Names are window owner names; on macOS 26, Cmd+Space opens
// a panel owned by "Siri".
let LAUNCHER_PANEL_OWNERS: Set<String> = ["Spotlight", "Siri", "Raycast", "Alfred"]
let LAUNCHER_PANEL_MIN_HEIGHT = 40.0  // skips their menu bar icons
// If macOS reports the tap as too slow this many times within the window, we
// stop intercepting keys (and then clicks) instead of re-arming it, so it can
// never make the keyboard or trackpad laggy.
let TAP_TIMEOUT_LIMIT = 2
let TAP_TIMEOUT_WINDOW = 120.0
let PRESS_GUARD_RETRY_SECONDS = 600.0

/// What ⌘X / ⌘V become in Finder.
public struct CutRemap: Equatable {
    public enum Action { case cut, copy, paste, cancel }
    public let key: Int64
    public let flags: CGEventFlags
    public let action: Action
}

/// After ⌘X became ⌘C: what to do with the clipboard.
public enum CutClipboard: Equatable { case take, wait, giveUp }

/// Finder's files count as cut only once the clipboard changed after ⌘X. With
/// nothing selected Finder copies nothing, and an older copy must not become a
/// cut (⌘V would move it). Finder gets `limit` seconds to copy.
public func cutClipboardStep(countAtCut: Int, count: Int, waited: Double, limit: Double = 1) -> CutClipboard {
    if count != countAtCut { return .take }
    return waited >= limit ? .giveUp : .wait
}

/// Set by the app: something is cut, so ⌘V in Finder moves instead of copying.
public var cutPending = false
/// Keycode of C in the current keyboard layout (the app keeps it current).
public var copyKeycode: Int64 = KEY_C
/// Keycode of [ in the current layout: Finder's Back is ⌘[. nil when [ needs
/// another key held (German): Delete is then left alone.
public var backKeycode: Int64? = KEY_LEFT_BRACKET

/// The key that gives `c` with ⌘ held on a keyboard layout ('uchr' data). Urdu, Russian
/// and others type their own letters without ⌘, and US ones with it.
public func keycode(of c: Character, layout: Data, keyboardType: UInt32) -> Int64? {
    layout.withUnsafeBytes { buf in
        guard let keys = buf.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
        return (0..<UInt16(64)).first { code in  // the keypad, which has its own ".", comes after
            var dead: UInt32 = 0, length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            UCKeyTranslate(keys, code, UInt16(kUCKeyActionDown), 1, keyboardType,  // 1: ⌘ held
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
            return String(utf16CodeUnits: chars, count: length) == String(c)
        }.map(Int64.init)
    }
}
/// Called on the main thread after ⌘X became Copy, and after ⌘V became a move.
public var finderCutHandler: ((CutRemap.Action) -> Void)?

/// Windows-style keys in Finder: Return opens the selection (Cmd+Down),
/// Delete/Backspace goes back (Cmd+[). Decided on key-down and remembered
/// until the matching key-up, so an app never sees a mismatched up.
final class FinderKeys {
    var active: [Int64: Int64] = [:]  // original keycode -> remapped keycode, while held
    var cutActive: [Int64: (Int64, CGEventFlags)] = [:]  // ⌘X / ⌘V remaps, while held
    var remapNow = false  // written by the poll thread, read by the tap
    private var stopped = false
    private var app: AXUIElement?
    private var nextLookup = 0.0

    func start() {
        let t = Thread { [self] in
            while !stopped {
                remapNow = shouldRemap()
                Thread.sleep(forTimeInterval: FINDER_POLL_SECONDS)
            }
        }
        t.qualityOfService = .utility
        t.start()
    }

    func stop() {
        stopped = true
        remapNow = false
    }

    private func finder() -> AXUIElement? {
        if let app { return app }
        let now = env.monotonic()
        if now < nextLookup { return nil }
        nextLookup = now + 5
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
            .first?.processIdentifier else { return nil }
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 0.1)
        app = a
        return a
    }

    private func attr(_ el: AXUIElement, _ name: String) -> (AXError, CFTypeRef?) {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, name as CFString, &value)
        return (err, value)
    }

    func shouldRemap() -> Bool {
        // Free local check first, so Finder gets no AX messages while another app is in front.
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
              let app = finder() else { return false }
        return FinderKeys.decide(
            frontmost: {
                let (err, front) = attr(app, "AXFrontmost")
                if err != .success { self.app = nil }  // Finder restarted or is not answering
                return (front as? Bool) ?? false
            },
            launcherOpen: FinderKeys.launcherOpen,
            focusedRole: {
                let (err, focused) = attr(app, "AXFocusedUIElement")
                guard err == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
                let f = focused as! AXUIElement
                let role = attr(f, "AXRole").1 as? String
                if role == "AXGroup", attr(f, "AXSubrole").1 as? String == "AXDesktop" { return "AXDesktop" }
                return role
            })
    }

    /// The remap decision, evaluated lazily in order (cheapest first).
    static func decide(frontmost: () -> Bool, launcherOpen: () -> Bool, focusedRole: () -> String?) -> Bool {
        guard frontmost() else { return false }
        if launcherOpen() { return false }  // Spotlight or another panel has the keyboard
        guard let role = focusedRole() else { return false }
        return FINDER_FILE_VIEW_ROLES.contains(role)
    }

    /// True while Spotlight, Raycast, Alfred or a similar panel is on screen
    /// above normal windows.
    static func launcherOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return false }
        for info in list {
            guard let owner = info[kCGWindowOwnerName as String] as? String,
                  LAUNCHER_PANEL_OWNERS.contains(owner) else { continue }
            if (info[kCGWindowLayer as String] as? Int ?? 0) == 0 { continue }  // an ordinary app window
            if let b = info[kCGWindowBounds as String], let rect = CGRect(dictionaryRepresentation: b as! CFDictionary),
               rect.height < LAUNCHER_PANEL_MIN_HEIGHT { continue }
            return true
        }
        return false
    }

    /// ⌘X in a Finder file view becomes ⌘C and starts a cut; ⌘V while something
    /// is cut becomes ⌥⌘V, Finder's own Move Item Here (its progress, Undo and
    /// name-clash questions). Typing a name or searching keeps the normal keys.
    /// The letter is read from the event, so it follows the keyboard layout.
    static func cutPaste(letter: String, keycode: Int64, flags: CGEventFlags, fileView: Bool,
                         cutPending: Bool, copyKey: Int64) -> CutRemap? {
        guard fileView, flags.intersection(MODIFIER_MASK) == .maskCommand else { return nil }
        let l = letter.isEmpty ? (keycode == KEY_X ? "x" : keycode == KEY_V ? "v" : keycode == KEY_C ? "c" : "") : letter.lowercased()
        if l == "x" { return CutRemap(key: copyKey, flags: .maskCommand, action: .cut) }
        if l == "v", cutPending { return CutRemap(key: keycode, flags: [.maskCommand, .maskAlternate], action: .paste) }
        // ⌘C passes as is and pauses the cut, so a quick ⌘V copies (see CutBoard .copy).
        if l == "c", cutPending { return CutRemap(key: keycode, flags: .maskCommand, action: .copy) }
        return nil
    }

    /// Esc in a Finder file view while something is cut cancels the cut. Esc still
    /// reaches Finder; while renaming it ends the rename instead.
    static func cancelsCut(keycode: Int64, flags: CGEventFlags, fileView: Bool, cutPending: Bool) -> Bool {
        keycode == 53 && fileView && cutPending && flags.intersection(MODIFIER_MASK).isEmpty
    }

    private func handleCut(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let keycode = event.getIntegerValueField(.keyboardEventKeycode)
        if let (key, flags) = cutActive[keycode] {  // repeat or key-up of a remapped key
            if type == .keyUp { cutActive[keycode] = nil }
            event.setIntegerValueField(.keyboardEventKeycode, value: key)
            event.flags = flags
            return true
        }
        guard type == .keyDown, features.finderCut else { return false }
        if FinderKeys.cancelsCut(keycode: keycode, flags: event.flags, fileView: remapNow, cutPending: cutPending) {
            DispatchQueue.main.async { finderCutHandler?(.cancel) }
            return false
        }
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard let r = FinderKeys.cutPaste(letter: String(utf16CodeUnits: chars, count: length), keycode: keycode,
                                          flags: event.flags, fileView: remapNow, cutPending: cutPending,
                                          copyKey: copyKeycode) else { return false }
        cutActive[keycode] = (r.key, r.flags)
        event.setIntegerValueField(.keyboardEventKeycode, value: r.key)
        event.flags = r.flags
        if r.action == .copy { cutPending = false }  // before ⌘V can arrive
        DispatchQueue.main.async { finderCutHandler?(r.action) }
        return true
    }

    /// Remaps the event in place when appropriate. Runs inside the event tap:
    /// no I/O, no IPC, nothing that can wait.
    func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent {
        if handleCut(type, event) { return event }
        let keycode = event.getIntegerValueField(.keyboardEventKeycode)
        let target: Int64
        if type == .keyUp {
            guard let t = active.removeValue(forKey: keycode) else { return event }
            target = t
        } else if let t = active[keycode] {
            target = t  // key repeat keeps the decision
        } else {
            guard features.finderKeys, let t = keycode == KEY_RETURN ? KEY_DOWN_ARROW : keycode == KEY_DELETE ? backKeycode : nil,
                  event.flags.intersection(MODIFIER_MASK).isEmpty,  // Cmd+Delete etc. untouched
                  remapNow else { return event }
            target = t
            active[keycode] = t
        }
        event.setIntegerValueField(.keyboardEventKeycode, value: target)
        event.flags.insert(.maskCommand)
        return event
    }
}

let pressGuardCallback: CGEventTapCallBack = { _, type, event, refcon in
    let guard_ = Unmanaged<PressGuard>.fromOpaque(refcon!).takeUnretainedValue()
    return guard_.handle(type, event).map { Unmanaged.passUnretained($0) }
}

/// Event tap that swallows a real trackpad press (and its release) while a
/// synthetic tap-drag is in progress. Measured on a real user: when dragging a
/// window they often press the trackpad 80-150 ms after landing, i.e. after
/// the synthetic drag has already started. Without this, macOS sees two
/// button-downs and the real release ends the drag while the finger is still
/// down. Events we post are tagged and always pass through. The same tap does
/// the Finder keys and sees our own clicks for the dropped-click check.
final class PressGuard {
    var port: CFMachPort?
    var finderKeys: FinderKeys?
    var swallowUp = false
    var timeouts: [Double] = []
    var failed = false  // set by the tap thread, handled by the supervisor
    var retryAt = 0.0
    var createFailures = 0
    var everWorked = false
    /// Finder keys turned themselves off because macOS found the tap too slow.
    var keysPaused = false

    @discardableResult
    func start() -> Bool {
        var mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.leftMouseUp.rawValue)
        if features.finderKeys || features.finderCut {
            mask |= CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
        }
        guard let port = env.tapCreate(mask, Unmanaged.passUnretained(self).toOpaque()) else {
            createFailures += 1
            if createFailures == 1 { log.warning("press guard unavailable (event tap could not be created)") }
            return false
        }
        self.port = port
        createFailures = 0
        everWorked = true
        failed = false
        timeouts = []
        let t = Thread {
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()  // returns once the port is invalidated (no sources left)
        }
        t.qualityOfService = .userInteractive
        t.start()
        if features.finderKeys || features.finderCut {
            keysPaused = false
            finderKeys = FinderKeys()
            finderKeys?.start()
        }
        log.info("press guard active\(features.finderKeys ? " (+ Finder keys)" : "", privacy: .public)")
        return true
    }

    /// Tears the tap down (pause, quit, feature change).
    func stop() {
        if let port { CFMachPortInvalidate(port) }
        port = nil
        finderKeys?.stop()
        finderKeys = nil
        swallowUp = false
    }

    /// Called by the supervisor after repeated tap timeouts: tear the tap down
    /// and come back with less (keys off first, then clicks paused).
    func recover() {
        if finderKeys != nil {
            stop()
            features.finderKeys = false
            features.finderCut = false
            keysPaused = true
            log.warning("macOS reported the event tap as too slow; Finder keys are off until TouchSnap restarts so typing can't lag")
        } else {
            stop()
            retryAt = env.monotonic() + PRESS_GUARD_RETRY_SECONDS
            log.warning("macOS reported the event tap as too slow; press guard paused for 10 minutes")
        }
        failed = false
    }

    /// The tap callback. Returns nil to drop the event.
    func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        switch type {
        case .tapDisabledByTimeout:
            // macOS turned the tap off because we answered too slowly.
            let now = env.monotonic()
            timeouts = timeouts.filter { now - $0 < TAP_TIMEOUT_WINDOW } + [now]
            if timeouts.count >= TAP_TIMEOUT_LIMIT {
                failed = true  // leave it off; the supervisor scales back
            } else {
                env.tapEnable(port, true)
            }
            return event
        case .tapDisabledByUserInput:
            env.tapEnable(port, true)
            return event
        case .keyDown, .keyUp:
            return finderKeys?.handle(type, event) ?? event
        default:
            break
        }
        if event.getIntegerValueField(.eventSourceUserData) == SYNTHETIC_TAG {
            if type == .leftMouseDown { postCheck.seen = env.monotonic() }
            return event  // one of ours
        }
        if type == .leftMouseDown {
            if anyDragActive() {
                swallowUp = true
                log.debug("physical press during tap-drag swallowed")
                return nil
            }
            swallowUp = false  // a real down means any earlier press has ended
        } else if type == .leftMouseUp && swallowUp {
            swallowUp = false
            log.debug("physical release swallowed")
            return nil
        }
        return event
    }
}
