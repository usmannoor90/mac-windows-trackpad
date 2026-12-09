#!/usr/bin/env python3
"""Event-tap tests for instant_release.py: Finder key remapping and the
slow-tap cutoff. Events are created but never posted. Run:
    python3 tests/test_tap.py"""
import ctypes
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import instant_release as m  # noqa: E402

cg = m.cg
cg.CGEventCreateKeyboardEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_bool]
cg.CGEventCreateKeyboardEvent.restype = ctypes.c_void_p
failures = []


def check(name, ok):
    print(("PASS " if ok else "FAIL ") + name)
    if not ok:
        failures.append(name)


def key(code, down=True, flags=0):
    ev = cg.CGEventCreateKeyboardEvent(None, code, down)
    if flags:
        cg.CGEventSetFlags(ev, flags)
    return ev


def code_of(ev):
    return cg.CGEventGetIntegerValueField(ev, m.kCGKeyboardEventKeycode)


def has_cmd(ev):
    return bool(cg.CGEventGetFlags(ev) & m.kCGEventFlagMaskCommand)


# The tap callback must never call into Finder or spawn anything.
fk = m.FinderKeys()
fk.should_remap = lambda: (_ for _ in ()).throw(AssertionError("IPC in tap"))
m.subprocess.run = lambda *a, **k: (_ for _ in ()).throw(AssertionError("subprocess in tap"))

fk.remap_now = False
ev = fk.handle(m.kCGEventKeyDown, key(m.KEY_DELETE))
check("Delete outside Finder untouched", code_of(ev) == m.KEY_DELETE and not has_cmd(ev))

fk.remap_now = True
start = time.perf_counter()
ev = fk.handle(m.kCGEventKeyDown, key(m.KEY_RETURN))
check("Return in Finder file view -> Cmd+Down", code_of(ev) == m.KEY_DOWN_ARROW and has_cmd(ev))
fk.remap_now = False  # focus moved mid-press: the key-up must still match
ev = fk.handle(m.kCGEventKeyUp, key(m.KEY_RETURN, down=False))
check("matching key-up stays remapped", code_of(ev) == m.KEY_DOWN_ARROW and has_cmd(ev))
check("callback is instant (<5 ms)", time.perf_counter() - start < 0.005)

fk.remap_now = True
ev = fk.handle(m.kCGEventKeyDown, key(m.KEY_DELETE, flags=m.kCGEventFlagMaskCommand))
check("Cmd+Delete (Move to Trash) untouched", code_of(ev) == m.KEY_DELETE)
ev = fk.handle(m.kCGEventKeyDown, key(0))
check("letters untouched", code_of(ev) == 0 and not has_cmd(ev))

# Spotlight (or any panel) holding keyboard focus while Finder stays frontmost.
true_ref = ctypes.c_void_p.in_dll(m.cf, "kCFBooleanTrue").value
fk2 = m.FinderKeys()
fk2.app = 1
fk2._attr = lambda el, name: (0, true_ref) if name == "AXFrontmost" else (0, 2)
fk2._role = lambda el: "AXList"
real_release = m.cf.CFRelease
m.cf.CFRelease = lambda ref: None
fk2.launcher_open = lambda: False
check("Finder file view focused -> remap", fk2.should_remap())
fk2.launcher_open = lambda: True
check("Spotlight over Finder -> no remap", not fk2.should_remap())
m.cf.CFRelease = real_release
# The real window-list check runs and, with no launcher open, says so quickly.
start = time.perf_counter()
check("launcher check: nothing open", m.FinderKeys().launcher_open() is False)
check("launcher check is fast (<50 ms)", time.perf_counter() - start < 0.05)

# Slow-tap cutoff: one timeout re-arms, a second within the window gives up.
pg = m.PressGuard()
pg.port = None
enabled = []
m.cg.CGEventTapEnable = lambda port, on: enabled.append(on)
pg._callback(None, m.kCGEventTapDisabledByTimeout, None, None)
check("first timeout re-enables the tap", enabled == [True] and not pg.failed)
pg._callback(None, m.kCGEventTapDisabledByTimeout, None, None)
check("second timeout leaves it off", enabled == [True] and pg.failed)
pg.recover()
check("recover turns Finder keys off first", pg.finder_keys is None and pg.port is None and not pg.failed)
pg.failed = True
pg.recover()
check("then pauses the press guard", pg.retry_at > time.time() + 60)

# Tap can't be recreated: counted once logged, so the main loop can restart.
pg2 = m.PressGuard()
pg2.finder_keys = None
real_create = m.cg.CGEventTapCreate
m.cg.CGEventTapCreate = lambda *a: None
pg2.ever_worked = True
for _ in range(m.TAP_RECREATE_FAILURES_BEFORE_RESTART):
    pg2.start()
check("failed recreations are counted for the restart",
      pg2.create_failures == m.TAP_RECREATE_FAILURES_BEFORE_RESTART and pg2.ever_worked)
m.cg.CGEventTapCreate = real_create

# Stuck-drag protection.
posted = []
m.post_mouse_event = lambda t, loc, **k: posted.append(t)
m.get_cursor_pos = lambda: m.CGPoint(0, 0)
g = m.Gestures()
m.gestures.clear()
m.gestures["dev"] = g
g.is_dragging = True
g.touching = True
g.last_frame_mono = time.monotonic()
check("press guard active during a live drag", m.any_drag_active())
g.last_frame_mono = time.monotonic() - 0.5
check("press guard lets clicks through once frames stop", not m.any_drag_active())


class NoLock:
    def __enter__(self):
        raise AssertionError("lock taken in tap path")

    def __exit__(self, *a):
        pass


real_lock = m.state_lock
m.state_lock = NoLock()
try:
    m.any_drag_active()
    check("press guard check takes no lock", True)
except AssertionError:
    check("press guard check takes no lock", False)
m.state_lock = real_lock

g.last_frame_mono = time.monotonic() - 0.5
m.end_stale_touches()
check("touch not ended while frames are only briefly late", g.is_dragging and not posted)
g.last_frame_mono = time.monotonic() - 2.0
m.end_stale_touches()
check("stale drag released (button up posted)", not g.is_dragging and not g.touching and posted == [m.kCGEventLeftMouseUp])

# Dead-handle detection.
mono = time.monotonic()
m.reattach_requested[0] = False
m.last_frame_any[0] = mono
m.seconds_since_pointer_input = lambda: 0.1
check("frames flowing = no reattach", m.needs_reattach(mono, 0) is None)
m.last_frame_any[0] = mono - 5
check("cursor moving, no frames = reattach", m.needs_reattach(mono, 0) is not None)
check("backoff respected", m.needs_reattach(mono, mono + 30) is None)
m.seconds_since_pointer_input = lambda: 60
check("idle, no frames = no reattach", m.needs_reattach(mono, 0) is None)
m.reattach_requested[0] = True
check("frames died mid-touch = reattach", m.needs_reattach(mono, mono + 30) is not None)
m.reattach_requested[0] = False

# Dropped-post detection.
pc = m.post_check
pc.update(posted=0.0, seen=0.0, misses=0)
t0 = time.monotonic()
pc.update(posted=t0, seen=t0 + 0.01)
check("click seen by the tap = fine", not m.posts_dropped(t0 + 1) and pc["misses"] == 0)
pc["posted"] = t0 + 2
check("one missed click = not yet", not m.posts_dropped(t0 + 3) and pc["misses"] == 1)
pc["posted"] = t0 + 4
check("two missed in a row = restart", m.posts_dropped(t0 + 5))
pc.update(posted=t0 + 6, seen=t0 + 6.01, misses=1)
check("a seen click resets the count", not m.posts_dropped(t0 + 7) and pc["misses"] == 0)
pc.update(posted=t0 + 8)
check("not judged before 0.5 s", not m.posts_dropped(t0 + 8.2) and pc["posted"] == t0 + 8)

print()
if failures:
    print("%d FAILED: %s" % (len(failures), ", ".join(failures)))
    sys.exit(1)
print("All tap tests passed.")
