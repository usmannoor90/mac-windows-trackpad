import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import TapwiseCore

/// ⌘X / ⌘V in Finder: ⌘X becomes Copy and starts a cut; ⌘V after a cut becomes
/// ⌥⌘V (Finder's own Move Item Here). Only in a file view, never while typing.
struct CutKeysTests {
    private func r(_ letter: String, _ key: Int64, _ flags: CGEventFlags = .maskCommand,
                   fileView: Bool = true, pending: Bool = false, copyKey: Int64 = 8) -> CutRemap? {
        FinderKeys.cutPaste(letter: letter, keycode: key, flags: flags, fileView: fileView, cutPending: pending, copyKey: copyKey)
    }

    @Test func commandXCopiesAndStartsACut() {
        #expect(r("x", 7) == CutRemap(key: 8, flags: .maskCommand, action: .cut))
    }

    @Test func commandVMovesOnlyAfterACut() {
        #expect(r("v", 9, pending: true) == CutRemap(key: 9, flags: [.maskCommand, .maskAlternate], action: .paste))
        #expect(r("v", 9, pending: false) == nil, "a plain copy-paste stays a copy")
    }

    // Cut A, then ⌘C on B and ⌘V at once (duplicating B): the ⌘V must copy B, so
    // ⌘C pauses the cut right away. It ends only if ⌘C copied something (a stray
    // ⌘C with nothing selected keeps it; see CutClipboardTests).
    @Test func commandCPausesACut() {
        #expect(r("c", 8, pending: true) == CutRemap(key: 8, flags: .maskCommand, action: .copy))
        #expect(r("c", 34, pending: true, copyKey: 34)?.action == .copy, "Dvorak")
        #expect(r("c", 8, pending: false) == nil, "nothing cut: a plain copy")
        #expect(r("c", 8, fileView: false, pending: true) == nil, "renaming: text copy")
    }

    @Test func leftAloneWhileTypingOrWithOtherModifiers() {
        #expect(r("x", 7, fileView: false) == nil, "renaming or searching: normal text cut")
        #expect(r("v", 9, fileView: false, pending: true) == nil)
        #expect(r("x", 7, [.maskCommand, .maskShift]) == nil)
        #expect(r("v", 9, [.maskCommand, .maskAlternate], pending: true) == nil, "⌥⌘V is already a move")
        #expect(r("x", 7, []) == nil)
        #expect(r("c", 8) == nil)
    }

    @Test func followsTheKeyboardLayout() {
        // Dvorak: the X key is keycode 11 and C is keycode 34.
        #expect(r("x", 11, copyKey: 34) == CutRemap(key: 34, flags: .maskCommand, action: .cut))
        // No letter reported: fall back to the ANSI X and V positions.
        #expect(r("", 7)?.action == .cut)
        #expect(r("", 9, pending: true)?.action == .paste)
        #expect(r("", 8, pending: true)?.action == .copy)
    }
}

/// ⌘X became ⌘C: the files count as cut only once Finder has put something new
/// on the clipboard. With nothing selected Finder copies nothing, and an older
/// copy must never turn into a cut (⌘V would move it).
struct CutClipboardTests {
    @Test func takesTheFilesOnlyAfterTheClipboardChanged() {
        #expect(cutClipboardStep(countAtCut: 5, count: 6, waited: 0.05) == .take)
        #expect(cutClipboardStep(countAtCut: 5, count: 5, waited: 0.05) == .wait, "Finder may still be copying")
    }

    @Test func givesUpWhenFinderCopiedNothing() {
        #expect(cutClipboardStep(countAtCut: 5, count: 5, waited: 1.0) == .giveUp, "nothing selected: no cut")
        #expect(cutClipboardStep(countAtCut: 5, count: 6, waited: 1.0) == .take, "a late copy still counts")
    }
}

/// The keys TouchSnap presses sit in other places on other keyboards.
struct KeyPositionTests {
    @MainActor @Test func findsKeysOnTheLayout() throws {
        let sources = try #require(TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource])
        func key(_ c: Character, _ id: String) throws -> Int64? {
            let s = try #require(sources.first {
                TISGetInputSourceProperty($0, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } == "com.apple.keylayout." + id
            })
            let raw = try #require(TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData))
            return keycode(of: c, layout: Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data, keyboardType: 40)
        }
        #expect(try key("c", "US") == 8 && key("[", "US") == 33 && key(".", "US") == 47)
        #expect(try key("c", "Dvorak") == 34 && key("[", "Dvorak") == 27 && key(".", "Dvorak") == 14)
        #expect(try key("[", "German") == nil, "needs Option there")
        // These type other letters without ⌘, and US ones with it.
        for id in ["Urdu", "Russian", "DVORAK-QWERTYCMD"] {
            #expect(try key("c", id) == 8 && key("[", id) == 33 && key(".", id) == 47, "\(id)")
        }
    }
}

struct CutEscTests {
    @Test func escCancelsACutInTheFileView() {
        #expect(FinderKeys.cancelsCut(keycode: 53, flags: [], fileView: true, cutPending: true))
        #expect(!FinderKeys.cancelsCut(keycode: 53, flags: [], fileView: true, cutPending: false), "nothing cut")
        #expect(!FinderKeys.cancelsCut(keycode: 53, flags: [], fileView: false, cutPending: true), "renaming: Esc ends the rename")
        #expect(!FinderKeys.cancelsCut(keycode: 53, flags: .maskCommand, fileView: true, cutPending: true))
        #expect(!FinderKeys.cancelsCut(keycode: 7, flags: [], fileView: true, cutPending: true))
    }
}
