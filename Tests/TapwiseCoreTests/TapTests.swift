// Event-tap tests: Finder key remapping, the
// slow-tap cutoff, stuck-drag protection, dead-handle and dropped-click checks.
// Events are created but never posted.
import CoreGraphics
import Foundation
import Testing
@testable import TapwiseCore

private func key(_ code: Int64, down: Bool = true, flags: CGEventFlags = []) -> CGEvent {
    let ev = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)!
    if !flags.isEmpty { ev.flags = flags }
    return ev
}

private func code(_ ev: CGEvent) -> Int64 { ev.getIntegerValueField(.keyboardEventKeycode) }
private func hasCmd(_ ev: CGEvent) -> Bool { ev.flags.contains(.maskCommand) }

extension Engine_ {
    @Suite struct TapTests {
        init() {
            features = Features()
            env = Env()
        }

        @Test func finderKeys() {
            let fk = FinderKeys()
            fk.remapNow = false
            var ev = fk.handle(.keyDown, key(KEY_DELETE))
            #expect(code(ev) == KEY_DELETE && !hasCmd(ev), "Delete outside Finder untouched")

            fk.remapNow = true
            let start = DispatchTime.now().uptimeNanoseconds
            ev = fk.handle(.keyDown, key(KEY_RETURN))
            #expect(code(ev) == KEY_DOWN_ARROW && hasCmd(ev), "Return in Finder file view -> Cmd+Down")
            fk.remapNow = false  // focus moved mid-press: the key-up must still match
            ev = fk.handle(.keyUp, key(KEY_RETURN, down: false))
            #expect(code(ev) == KEY_DOWN_ARROW && hasCmd(ev), "matching key-up stays remapped")
            // 50 ms, not 5: shared CI Macs stall for several ms; a slow lookup in the key path takes 100+.
            #expect(DispatchTime.now().uptimeNanoseconds - start < 50_000_000, "callback is instant (<50 ms)")

            fk.remapNow = true
            ev = fk.handle(.keyDown, key(KEY_DELETE, flags: .maskCommand))
            #expect(code(ev) == KEY_DELETE, "Cmd+Delete (Move to Trash) untouched")
            backKeycode = nil
            defer { backKeycode = KEY_LEFT_BRACKET }
            ev = fk.handle(.keyDown, key(KEY_DELETE))
            #expect(code(ev) == KEY_DELETE && !hasCmd(ev), "no plain [ on this keyboard: Delete left alone")
            ev = fk.handle(.keyDown, key(0))
            #expect(code(ev) == 0 && !hasCmd(ev), "letters untouched")
        }

        // Cut A, then ⌘C on B and ⌘V at once: the ⌘C must pause the cut inside the
        // tap, before the ⌘V arrives, or the ⌘V moves B instead of copying it.
        @Test func commandCPausesTheCutBeforeCommandV() {
            let fk = FinderKeys()
            fk.remapNow = true
            cutPending = true
            defer { cutPending = false }
            var ev = fk.handle(.keyDown, key(KEY_C, flags: .maskCommand))
            #expect(code(ev) == KEY_C && hasCmd(ev), "⌘C reaches Finder as ⌘C")
            #expect(!cutPending, "the cut is paused at once")
            _ = fk.handle(.keyUp, key(KEY_C, down: false, flags: .maskCommand))
            ev = fk.handle(.keyDown, key(KEY_V, flags: .maskCommand))
            #expect(code(ev) == KEY_V && !ev.flags.contains(.maskAlternate), "the quick ⌘V stays a copy")
        }

        @Test func spotlightOverFinder() {
            #expect(FinderKeys.decide(frontmost: { true }, launcherOpen: { false }, focusedRole: { "AXList" }),
                    "Finder file view focused -> remap")
            #expect(!FinderKeys.decide(frontmost: { true }, launcherOpen: { true }, focusedRole: { "AXList" }),
                    "Spotlight over Finder -> no remap")
            #expect(!FinderKeys.decide(frontmost: { true }, launcherOpen: { false }, focusedRole: { "AXTextField" }),
                    "renaming / search box -> no remap")
            // The Desktop is an AXGroup whose subrole is AXDesktop (seen on macOS 27).
            #expect(FinderKeys.decide(frontmost: { true }, launcherOpen: { false }, focusedRole: { "AXDesktop" }),
                    "Desktop focused -> remap")
            #expect(!FinderKeys.decide(frontmost: { true }, launcherOpen: { false }, focusedRole: { "AXGroup" }),
                    "any other group -> no remap")
            // The real window-list check runs and, with no launcher open, says so quickly.
            let start = DispatchTime.now().uptimeNanoseconds
            #expect(FinderKeys.launcherOpen() == false, "launcher check: nothing open")
            #expect(DispatchTime.now().uptimeNanoseconds - start < 50_000_000, "launcher check is fast (<50 ms)")
        }

        @Test func slowTapCutoff() {
            // One timeout re-arms, a second within the window gives up.
            let pg = PressGuard()
            pg.finderKeys = FinderKeys()
            var enabled: [Bool] = []
            env.tapEnable = { _, on in enabled.append(on) }
            let dummy = CGEvent(source: nil)!
            _ = pg.handle(.tapDisabledByTimeout, dummy)
            #expect(enabled == [true] && !pg.failed, "first timeout re-enables the tap")
            _ = pg.handle(.tapDisabledByTimeout, dummy)
            #expect(enabled == [true] && pg.failed, "second timeout leaves it off")
            pg.recover()
            #expect(pg.finderKeys == nil && pg.port == nil && !pg.failed && !features.finderKeys,
                    "recover turns Finder keys off first")
            #expect(pg.keysPaused, "and says so, for the menu")
            pg.failed = true
            pg.recover()
            #expect(pg.retryAt > env.monotonic() + 60, "then pauses the press guard")
        }

        @Test func failedRecreationsAreCounted() {
            // Tap can't be recreated: counted, so the supervisor can relaunch.
            let pg = PressGuard()
            env.tapCreate = { _, _ in nil }
            pg.everWorked = true
            for _ in 0..<TAP_RECREATE_FAILURES_BEFORE_RESTART { pg.start() }
            #expect(pg.createFailures == TAP_RECREATE_FAILURES_BEFORE_RESTART && pg.everWorked)
        }

        // A selection tool holds the tap's press; a firm press right after landing
        // again must not add a second button-down (users press 80-150 ms in).
        @Test func pressGuardDuringHeldTap() {
            let f = Fake()
            let g = f.install()
            f.overlay = true
            f.frames(g, 1, 0.08); f.btn = true; f.gap(0.1)
            f.raw(g, [ONE, ONE])  // finger back down, not moved yet
            #expect(g.heldTapPos != nil)
            let pg = PressGuard()
            let realDown = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                   mouseCursorPosition: .zero, mouseButton: .left)!
            #expect(anyDragActive(), "press guard active while a tap is held")
            #expect(pg.handle(.leftMouseDown, realDown) == nil, "physical press during a held tap swallowed")
            g.reset()
            #expect(!anyDragActive(), "clicks pass again once the hold ends")
        }
        @Test func heldTapReleasedByTimerFreesThePressGuard() {
            let f = Fake()
            let g = f.install()
            f.overlay = true
            f.frames(g, 1, 0.08); f.gap(0.3); f.fireTimers()
            #expect(f.ev == ["Ldown1", "Lup1"])
            #expect(!anyDragActive(), "a real click right after must pass")
        }
        @Test func pressGuardDuringDrag() {
            let f = Fake()
            let g = f.install()
            f.frames(g, 1, 0.08); f.gap(0.1)
            f.raw(g, Array(repeating: ONE, count: 14))
            f.cur.x += 30
            f.raw(g, [ONE])  // drag in progress, finger still down
            #expect(g.isDragging)
            let pg = PressGuard()
            let realDown = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                   mouseCursorPosition: .zero, mouseButton: .left)!
            let realUp = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                                 mouseCursorPosition: .zero, mouseButton: .left)!
            #expect(anyDragActive(), "press guard active during a live drag")
            #expect(pg.handle(.leftMouseDown, realDown) == nil, "physical press during tap-drag swallowed")
            #expect(pg.handle(.leftMouseUp, realUp) == nil, "and its release")
            realDown.setIntegerValueField(.eventSourceUserData, value: SYNTHETIC_TAG)
            #expect(pg.handle(.leftMouseDown, realDown) != nil, "our own clicks always pass")

            // The tap must never take the state lock (deadlock with the touch thread).
            stateLock.lock()
            let done = DispatchSemaphore(value: 0)
            DispatchQueue.global().async { _ = anyDragActive(); done.signal() }
            #expect(done.wait(timeout: .now() + 1) == .success, "press guard check takes no lock")
            stateLock.unlock()

            let real = env.monotonic
            env.monotonic = { real() + 0.5 }
            #expect(!anyDragActive(), "press guard lets clicks through once frames stop")
            g.reset()
        }

        @Test func staleDragReleased() {
            let f = Fake()
            let g = f.install()
            f.frames(g, 1, 0.08); f.gap(0.1)
            f.raw(g, Array(repeating: ONE, count: 40))  // held still = press
            #expect(g.isDragging)
            f.ev.removeAll()
            stateLock.lock(); gestures = [UnsafeMutableRawPointer(bitPattern: 1)!: g]; stateLock.unlock()
            reattachRequested = false
            let real = env.monotonic
            env.monotonic = { real() + 0.5 }
            endStaleTouches()
            #expect(g.isDragging && f.ev.isEmpty, "touch not ended while frames are only briefly late")
            env.monotonic = { real() + 2 }
            endStaleTouches()
            #expect(!g.isDragging && !g.touching && f.ev == ["Lup1"], "stale drag released (button up posted)")
            #expect(reattachRequested)
            reattachRequested = false
            stateLock.lock(); gestures = [:]; stateLock.unlock()
        }

        @Test func deadHandleDetection() {
            let mono = env.monotonic()
            reattachRequested = false
            lastFrameAny = mono
            env.secondsSincePointerInput = { 0.1 }
            #expect(needsReattach(mono, 0) == nil, "frames flowing = no reattach")
            lastFrameAny = mono - 5
            #expect(needsReattach(mono, 0) != nil, "cursor moving, no frames = reattach")
            #expect(needsReattach(mono, mono + 30) == nil, "backoff respected")
            env.secondsSincePointerInput = { 60 }
            #expect(needsReattach(mono, 0) == nil, "idle, no frames = no reattach")
            reattachRequested = true
            #expect(needsReattach(mono, mono + 30) != nil, "frames died mid-touch = reattach")
            reattachRequested = false
        }

        @Test func droppedPostDetection() {
            let pc = PostCheck()
            let t0 = env.monotonic()
            pc.posted = t0; pc.seen = t0 + 0.01
            #expect(!pc.dropped(now: t0 + 1) && pc.misses == 0, "click seen by the tap = fine")
            pc.posted = t0 + 2
            #expect(!pc.dropped(now: t0 + 3) && pc.misses == 1, "one missed click = not yet")
            pc.posted = t0 + 4
            #expect(pc.dropped(now: t0 + 5), "two missed in a row = restart")
            pc.posted = t0 + 6; pc.seen = t0 + 6.01; pc.misses = 1
            #expect(!pc.dropped(now: t0 + 7) && pc.misses == 0, "a seen click resets the count")
            pc.posted = t0 + 8
            #expect(!pc.dropped(now: t0 + 8.2) && pc.posted == t0 + 8, "not judged before 0.5 s")
        }

        @Test func clickSeenWhilePostingIsNotAMiss() {
            // Race: the tap can see our click before CGEventPost returns. That is
            // a hit, not a miss (this false alarm once caused a needless restart every few minutes).
            postCheck.posted = 0; postCheck.seen = 0; postCheck.misses = 0
            env.cgPost = { _ in postCheck.seen = env.monotonic() }
            for _ in 0..<3 {
                postMouseEvent(.leftMouseDown, .zero)
                _ = postCheck.dropped(now: env.monotonic() + 1)
            }
            #expect(postCheck.misses == 0)
        }
    }
}
