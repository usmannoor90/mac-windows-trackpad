import AppKit
import ApplicationServices
import Foundation

let DEVICE_WAIT_SECONDS = 30  // how long to wait for trackpad hardware per attempt
// A tap clicks when the finger lifts, so the two clicks of a double-tap land
// 0.15-0.25 s apart (measured), slower than a physical double-click. Finder
// ignores a double-click slower than the system "Double-click speed", and at
// the fastest setting (0.15 s) most double-taps on folders fail. The system
// setting is raised to at least this (Windows default: 0.5).
let MIN_DOUBLE_CLICK_TIME = 0.5
// Multitouch devices that are mice, not trackpads. Touching a Magic Mouse
// must never produce clicks.
let MOUSE_FAMILY_IDS: Set<Int32> = [112, 113]
// Seen in the wild: after macOS timed the tap out (an app such as Shortcuts
// opening), the process could no longer create a tap *or* post clicks, while
// a freshly started process could. If a tap that worked before can't be
// recreated this many times in a row, Tapwise relaunches itself.
let TAP_RECREATE_FAILURES_BEFORE_RESTART = 3
// After wake macOS sometimes resets the trackpad again a few seconds after we
// reattached, leaving us on a dead handle: no frames, no taps, no error. If the
// cursor moves or scrolls (HID: real hardware input) but no frame has arrived
// for this long, reattach. An external mouse also moves the cursor without
// frames, so repeat reattaches back off up to REATTACH_MAX_BACKOFF.
let NO_FRAMES_REATTACH_SECONDS = 3.0
let REATTACH_MAX_BACKOFF = 600.0
// No trackpad attached (only mice, which answer at once): look again this often,
// not every second. A Magic Trackpad switched on is found within this time.
let NO_TRACKPAD_RETRY_SECONDS = 5.0
// Two copies would double every click, so only the holder of this lock runs.
let LOCK_PATH = NSString(string: "~/Library/Caches/io.github.usmannoor90.Tapwise.lock").expandingTildeInPath

// ---------------------------------------------------------------------------
// MultitouchSupport (private framework, loaded at runtime)
// ---------------------------------------------------------------------------
typealias MTContactCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32  // fingers: MTFinger*

private let mtHandle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
private func mt<T>(_ name: String, _: T.Type) -> T { unsafeBitCast(dlsym(mtHandle, name)!, to: T.self) }
private let MTDeviceCreateList = mt("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self)
private let MTRegisterContactFrameCallback = mt("MTRegisterContactFrameCallback",
    (@convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void).self)
private let MTUnregisterContactFrameCallback = mt("MTUnregisterContactFrameCallback",
    (@convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void).self)
private let MTDeviceStart = mt("MTDeviceStart", (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self)
private let MTDeviceStop = mt("MTDeviceStop", (@convention(c) (UnsafeMutableRawPointer) -> Int32).self)
private let MTDeviceGetFamilyID = mt("MTDeviceGetFamilyID",
    (@convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>) -> Int32).self)
private let MTDeviceIsBuiltIn = mt("MTDeviceIsBuiltIn", (@convention(c) (UnsafeMutableRawPointer) -> Bool).self)

// Device pointer -> Gestures. Each trackpad gets its own state so two
// trackpads (built-in + Magic Trackpad) can't confuse each other.
var gestures: [UnsafeMutableRawPointer: Gestures] = [:]
let stateLock = NSLock()
var lastFrameAny = 0.0  // monotonic time of the latest frame from any device
var reattachRequested = false

private let touchCallback: MTContactCallback = { device, fingers, n, timestamp, _ in
    lastFrameAny = env.monotonic()
    // Ask the scheduler to treat this thread as user-interactive, so a busy
    // system (video call, build, browser) can't delay touch processing.
    if qos_class_self() != QOS_CLASS_USER_INTERACTIVE {
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
    }
    stateLock.lock()
    defer { stateLock.unlock() }
    if let device, let g = gestures[device] {
        let f = fingers?.assumingMemoryBound(to: MTFinger.self)
        g.onFrame(UnsafeBufferPointer(start: f, count: f == nil ? 0 : Int(n)), now: timestamp)
    }
    return 0
}

private var deviceList: CFArray?  // keeps the device refs alive
// Attaching runs on the supervisor thread, detaching also on the main thread at
// quit: one at a time, or the device list can be changed twice at once and crash.
private let deviceLock = NSRecursiveLock()
var builtInTrackpads = 0, externalTrackpads = 0
private var activeDevices: [UnsafeMutableRawPointer] = []

/// A fresh device list; the array owns the device refs, so keep it alive while using them.
func createDeviceList() -> CFArray? { MTDeviceCreateList()?.takeRetainedValue() }

func devices(in list: CFArray?) -> [UnsafeMutableRawPointer] {
    guard let list else { return [] }
    return (0..<CFArrayGetCount(list)).compactMap { UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(list, $0)) }
}

func describe(_ dev: UnsafeMutableRawPointer) -> (family: Int32, builtIn: Bool, isMouse: Bool) {
    var family: Int32 = 0
    _ = MTDeviceGetFamilyID(dev, &family)
    return (family, MTDeviceIsBuiltIn(dev), MOUSE_FAMILY_IDS.contains(family))
}

func stopDevices() {
    deviceLock.lock()
    defer { deviceLock.unlock() }
    for dev in activeDevices {
        MTUnregisterContactFrameCallback(dev, touchCallback)
        _ = MTDeviceStop(dev)
    }
    activeDevices.removeAll()
    builtInTrackpads = 0
    externalTrackpads = 0
    stateLock.lock()
    gestures.values.forEach { $0.reset() }
    gestures.removeAll()
    stateLock.unlock()
}

/// (Re)attach to every trackpad. Waits for the hardware to show up (it can be
/// late at boot or after wake). `keepWaiting` lets pause/quit cut the wait short.
@discardableResult
func startDevices(keepWaiting: () -> Bool = { true }) -> Bool {
    stopDevices()
    for _ in 0..<DEVICE_WAIT_SECONDS {
        deviceLock.lock()
        deviceList = createDeviceList()
        let devices = devices(in: deviceList)
        if !devices.isEmpty {
            for dev in devices {
                let d = describe(dev)
                if d.isMouse {
                    log.info("skipping mouse (family \(d.family))")
                    continue
                }
                stateLock.lock()
                gestures[dev] = Gestures()
                stateLock.unlock()
                MTRegisterContactFrameCallback(dev, touchCallback)
                _ = MTDeviceStart(dev, 0)
                activeDevices.append(dev)
                if d.builtIn { builtInTrackpads += 1 } else { externalTrackpads += 1 }
                log.info("attached to \(d.builtIn ? "built-in" : "external", privacy: .public) trackpad (family \(d.family))")
            }
            defer { deviceLock.unlock() }
            return !activeDevices.isEmpty
        }
        deviceLock.unlock()  // not while sleeping: quit must not wait on it
        if !keepWaiting() { return false }
        Thread.sleep(forTimeInterval: 1)
    }
    log.warning("no multitouch device found after \(DEVICE_WAIT_SECONDS) s")
    return false
}

/// End touches whose frames stopped arriving (see STALE_TOUCH_SECONDS).
func endStaleTouches() {
    let now = env.monotonic()
    stateLock.lock()
    defer { stateLock.unlock() }
    for g in gestures.values where (g.touching || g.isDragging && g.carriedSince == nil) && now - g.lastFrameMono > STALE_TOUCH_SECONDS {
        log.warning("trackpad frames stopped mid-touch; ending the touch\(g.isDragging ? " and releasing the drag" : "", privacy: .public)")
        g.reset()
        g.forgetTaps()
        reattachRequested = true  // frames died mid-touch: handle is suspect
    }
}

/// A drag is kept going with no finger down: no frames is normal, and reattaching would drop the item.
private func carryingDrag() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return gestures.values.contains { $0.carriedSince != nil }
}

/// Why the trackpad handle looks dead, or nil if it looks fine.
func needsReattach(_ mono: Double, _ nextReattach: Double) -> String? {
    if reattachRequested { return "touch data stopped mid-touch" }
    if mono - lastFrameAny > NO_FRAMES_REATTACH_SECONDS && mono >= nextReattach
        && env.secondsSincePointerInput() < 0.5 && !carryingDrag() {
        return "no touch data from the trackpad while the cursor moves"
    }
    return nil
}

// ---------------------------------------------------------------------------
// System double-click speed (HIDClickTime, what apps actually use)
// ---------------------------------------------------------------------------
private let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
private func io<T>(_ name: String, _: T.Type) -> T? { dlsym(iokit, name).map { unsafeBitCast($0, to: T.self) } }

/// Reads (or, with `setNanoseconds`, sets) the live system double-click time
/// in seconds. Uses a monitor-type (1) IOHIDEventSystemClient.
func hidClickTime(setNanoseconds: Int64? = nil) -> Double? {
    typealias Create = @convention(c) (CFAllocator?, Int32, CFDictionary?) -> Unmanaged<CFTypeRef>?
    typealias Copy = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    typealias Set_ = @convention(c) (CFTypeRef, CFString, CFTypeRef) -> Bool
    guard let create = io("IOHIDEventSystemClientCreateWithType", Create.self),
          let copy = io("IOHIDEventSystemClientCopyProperty", Copy.self),
          let set = io("IOHIDEventSystemClientSetProperty", Set_.self),
          let client = create(nil, 1, nil)?.takeRetainedValue() else { return nil }
    let key = "HIDClickTime" as CFString
    if let ns = setNanoseconds { _ = set(client, key, ns as CFNumber) }
    guard let value = copy(client, key)?.takeRetainedValue() as? NSNumber else { return nil }
    return value.doubleValue / 1e9
}

/// Raise the system double-click speed to MIN_DOUBLE_CLICK_TIME if it is
/// faster, both live (HID system) and saved (so it survives a restart).
func ensureDoubleClickTime() {
    guard let current = hidClickTime(), current < MIN_DOUBLE_CLICK_TIME - 0.001 else { return }
    let new = hidClickTime(setNanoseconds: Int64(MIN_DOUBLE_CLICK_TIME * 1e9))
    let key = "com.apple.mouse.doubleClickThreshold" as CFString
    CFPreferencesSetAppValue(key, MIN_DOUBLE_CLICK_TIME as CFNumber, kCFPreferencesAnyApplication)
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
    log.info("double-click speed was \(current) s, too fast for double-taps; set it to \(new ?? MIN_DOUBLE_CLICK_TIME) s (apps already open, like Finder, use it after they restart)")
}

// ---------------------------------------------------------------------------
// Supervisor: device and event-tap health checks, once a second, on its own thread
// ---------------------------------------------------------------------------
/// Opens `app` once this copy has quit, however long that takes.
public func openAfterQuit(_ app: URL) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "while kill -0 $1 2>/dev/null; do sleep 0.2; done; sleep 1; /usr/bin/open \"$0\"", app.path, "\(getpid())"]
    try? p.run()
}

public final class Engine {
    public static let shared = Engine()

    public enum Status: Equatable { case starting, running, paused, needsAccessibility, otherCopyRunning, noTrackpad }

    /// Set from the menu; the supervisor applies it within a second.
    public var paused = false
    public private(set) var status = Status.starting
    private var pressGuardRestart = false
    private var doubleClickCheck = false
    private var wakeRequested = false
    private var lockFD: Int32 = -1
    private var running = false
    private let pressGuard = PressGuard()

    public func start() {
        if !AXIsProcessTrusted() {
            // Shows macOS's "allow accessibility" dialog and adds us to the list.
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) {
            [weak self] _ in self?.wakeRequested = true
        }
        let t = Thread { [self] in loop() }
        t.qualityOfService = .userInteractive
        t.start()
        let watchdog = Thread {
            while true {
                Thread.sleep(forTimeInterval: 0.2)
                endStaleTouches()
            }
        }
        watchdog.qualityOfService = .userInteractive
        watchdog.start()
    }

    /// "built-in trackpad", "built-in + 1 external trackpad", or nil when none.
    public var trackpads: String? {
        switch (builtInTrackpads, externalTrackpads) {
        case (0, 0): return nil
        case (_, 0): return "Built-in trackpad"
        case (0, let e): return e == 1 ? "Magic Trackpad" : "\(e) external trackpads"
        case (_, let e): return "Built-in + \(e) external trackpad\(e == 1 ? "" : "s")"
        }
    }

    /// True for clicks Tapwise posted (lets the Try It board say "tap" vs "press").
    public static func isTapwiseEvent(_ e: CGEvent) -> Bool {
        e.getIntegerValueField(.eventSourceUserData) == SYNTHETIC_TAG
    }

    /// Permission, devices and settings: one "label: value" per line.
    public func diagnostics() -> [(String, String)] {
        var rows: [(String, String)] = [
            ("Version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"),
            ("macOS", ProcessInfo.processInfo.operatingSystemVersionString),
            ("Accessibility", AXIsProcessTrusted() ? "granted" : "NOT granted"),
            ("Press guard", pressGuard.port != nil ? "active" : "off"),
            ("Click path", postCheck.verified ? "verified (macOS accepts TouchSnap clicks)" : "not verified yet (tap once)"),
        ]
        if pressGuard.keysPaused {
            rows.append(("Finder keys", "paused: macOS said they were slowing typing; back after TouchSnap restarts"))
        }
        let list = createDeviceList()
        let devices = withExtendedLifetime(list) { TapwiseCore.devices(in: list).map(describe) }
        for d in devices {
            rows.append(("Device", "\(d.isMouse ? "mouse (ignored)" : d.builtIn ? "built-in trackpad" : "external trackpad"), family \(d.family)"))
        }
        if devices.allSatisfy(\.isMouse) { rows.append(("Device", "no trackpad found")) }
        for c in Choice.all where c.current != c.standard {
            rows.append((c.title, c.options.first { $0.value == c.current }?.label ?? "\(c.current)"))
        }
        if let dct = hidClickTime() {
            rows.append(("Double-click speed", String(format: "%.2f s%@", dct,
                dct < MIN_DOUBLE_CLICK_TIME - 0.001 ? " (too fast for double-taps)" : "")))
        }
        return rows
    }

    /// The last gesture and how long ago it happened, for the menu.
    public var lastGesture: (kind: GestureKind, secondsAgo: Double)? {
        let kind = lastGestureKind
        return kind == .none ? nil : (kind, env.monotonic() - lastGestureMono)
    }

    /// macOS found the key tap too slow, so Finder keys and cut and paste are off until a restart.
    public var finderKeysPaused: Bool { pressGuard.keysPaused }

    /// Finder keys were switched: the tap's event mask must change.
    public func restartPressGuard() { pressGuardRestart = true }
    public func raiseDoubleClickNow() { doubleClickCheck = true }

    /// Release everything before quitting, so no button is left down.
    public func shutdown() {
        paused = true
        stopDevices()
        pressGuard.stop()
    }

    /// Two copies would double every click, so only the lock holder runs.
    private func acquireLock() -> Bool {
        if lockFD >= 0 { return true }
        try? FileManager.default.createDirectory(atPath: (LOCK_PATH as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        let fd = open(LOCK_PATH, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return false }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return false
        }
        ftruncate(fd, 0)
        let pid = "\(getpid())"
        _ = pid.withCString { write(fd, $0, strlen($0)) }
        lockFD = fd
        return true
    }

    /// AXIsProcessTrusted can keep a stale answer for the life of a process
    /// (seen at login: denied for 11 minutes although granted). A child
    /// process asks macOS anew.
    private func trustedInFreshProcess() -> Bool {
        guard let exe = Bundle.main.executablePath else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["--ax-trusted"]
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Start a fresh copy of the app and quit this one.
    private func relaunch(_ why: String) -> Never {
        log.warning("\(why, privacy: .public); relaunching")
        shutdown()
        beforeExit()
        if Bundle.main.bundlePath.hasSuffix(".app") { openAfterQuit(Bundle.main.bundleURL) }
        exit(0)
    }

    /// Set by the app: work to finish before the engine restarts it.
    public var beforeExit: () -> Void = {}

    private func loop() {
        var reattachBackoff = 30.0
        var nextReattach = 0.0
        var nextTrustCheck = env.monotonic() + 10
        var nextDeviceSearch = 0.0
        while true {
            Thread.sleep(forTimeInterval: running ? 1 : 0.25)
            if paused || !acquireLock() {
                if running {
                    stopDevices()
                    pressGuard.stop()
                    running = false
                    log.info("paused")
                }
                status = paused ? .paused : .otherCopyRunning
                continue
            }
            if !running {
                running = true
                log.info("TouchSnap engine started (pid \(getpid()))")
                if features.raiseDoubleClick { ensureDoubleClickTime() }
                startDevices { !self.paused }
                if AXIsProcessTrusted() { pressGuard.start() }
                lastFrameAny = env.monotonic()
                continue
            }
            let mono = env.monotonic()
            if wakeRequested {
                wakeRequested = false
                log.info("wake from sleep, reattaching")
                Thread.sleep(forTimeInterval: 1.5)
                startDevices { !self.paused }
            } else if activeDevices.isEmpty {
                if mono >= nextDeviceSearch {
                    startDevices { !self.paused }
                    nextDeviceSearch = env.monotonic() + NO_TRACKPAD_RETRY_SECONDS
                }
            } else if let why = needsReattach(mono, nextReattach) {
                log.warning("\(why, privacy: .public); reattaching")
                reattachRequested = false
                startDevices { !self.paused }
                lastFrameAny = env.monotonic()
                nextReattach = env.monotonic() + reattachBackoff
                reattachBackoff = min(reattachBackoff * 2, REATTACH_MAX_BACKOFF)
            }
            if mono - lastFrameAny < 1 { reattachBackoff = 30 }  // frames flow: the handle is healthy
            if doubleClickCheck {
                doubleClickCheck = false
                ensureDoubleClickTime()
            }
            if pressGuardRestart {
                pressGuardRestart = false
                pressGuard.stop()  // restarted below with the new event mask
            }
            if pressGuard.port != nil && postCheck.dropped(now: mono) {
                relaunch("macOS is dropping the clicks TouchSnap posts")
            } else if pressGuard.port == nil {
                postCheck.posted = 0  // can't verify without the tap
            }
            let trusted = AXIsProcessTrusted()
            if mono >= nextTrustCheck && !trusted {
                nextTrustCheck = mono + 10
                if trustedInFreshProcess() { relaunch("Accessibility is granted but this process can't see it") }
            }
            if pressGuard.failed { pressGuard.recover() }
            if pressGuard.port == nil && mono >= pressGuard.retryAt && trusted {
                pressGuard.start()
                if pressGuard.everWorked && pressGuard.createFailures >= TAP_RECREATE_FAILURES_BEFORE_RESTART {
                    relaunch("event tap can't be recreated after macOS turned it off")
                }
            }
            status = !trusted ? .needsAccessibility : activeDevices.isEmpty ? .noTrackpad : .running
        }
    }
}
