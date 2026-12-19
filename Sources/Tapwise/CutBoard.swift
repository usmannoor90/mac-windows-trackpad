import AppKit
import Carbon.HIToolbox
import QuickLookThumbnailing
import SwiftUI
import TapwiseCore

/// What is cut, from ⌘X or the right-click menu's Cut. The files sit on the
/// clipboard (as with Copy), so ⌘V in Finder becomes its own Move Item Here, and
/// right-click Paste Here moves them too. Cut files get a scissors badge in Finder
/// and a pill at the top of the screen says what is waiting.
final class CutBoard: ObservableObject {
    static let shared = CutBoard()
    @Published private(set) var items: [URL] = []
    private var clipboardCount = 0
    private var watch: Timer?
    private let pill = CutPill()

    func start() {
        finderCutHandler = { [weak self] action in
            switch action {
            case .cut:
                // ⌘C is reaching Finder: wait for it to put the files on the clipboard.
                // shortcut: read here, just after the key; if Finder already copied by now the
                // cut is missed (the copy still happened), never the reverse. Poll from the tap if that shows up.
                self?.waitForFinderCopy(since: NSPasteboard.general.changeCount)
            case .copy:
                // ⌘C paused the cut: it ends if Finder copied something, else it's back on.
                self?.endCutIfFinderCopies()
            case .paste:
                // Finder is moving them now (with its own progress and Undo).
                self?.pasted()
            case .cancel:
                self?.clear()
            }
        }
        updateKeys()
        DistributedNotificationCenter.default().addObserver(
            forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { [weak self] _ in self?.updateKeys() }
        post()
    }

    /// Right-click Cut: put the files on the clipboard so ⌘V moves them as well.
    func cut(_ urls: [URL]) {
        guard !urls.isEmpty else { return clear() }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        set(urls)
    }

    /// Hands the cut items over for right-click Paste Here, and forgets them.
    func takeForPaste() -> [URL] {
        let all = items
        clear()
        return all
    }

    /// After ⌘V: Finder moves the files. Say so once they have left, or just
    /// fade out if Finder is still busy (a big copy, or asking about a name clash).
    private func pasted() {
        let moving = items
        items = []
        cutPending = false
        watch?.invalidate()
        post()
        var tries = 0
        watch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] t in
            tries += 1
            if !moving.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                t.invalidate(); self?.pill.moved(moving.count, byFinder: true)
            } else if tries > 20 {
                t.invalidate(); self?.pill.hide()
            }
        }
    }

    /// Right-click Paste Here finished. TouchSnap moved the files, so Finder's ⌘Z can't undo it.
    /// Not when something else was cut meanwhile: the pill is showing that.
    func movedByPasteHere(_ count: Int) { if count > 0, items.isEmpty { pill.moved(count, byFinder: false) } }

    /// The × on one file in the pill: the rest stay cut, and on the clipboard.
    func remove(_ url: URL) { cut(items.filter { $0 != url }) }

    func clear() {
        guard !items.isEmpty || cutPending else { return }
        set([])
    }

    private var copyWait: Timer?

    /// Takes the files once Finder put them on the clipboard; nothing if it never does.
    private func waitForFinderCopy(since count: Int) {
        copyWait?.invalidate()
        let start = Date()
        copyWait = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            switch cutClipboardStep(countAtCut: count, count: NSPasteboard.general.changeCount,
                                    waited: Date().timeIntervalSince(start)) {
            case .take: t.invalidate(); self?.takeFromClipboard()
            case .giveUp: t.invalidate()
            case .wait: break
            }
        }
    }

    private func endCutIfFinderCopies() {
        let count = clipboardCount, start = Date()
        copyWait?.invalidate()
        copyWait = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            switch cutClipboardStep(countAtCut: count, count: NSPasteboard.general.changeCount,
                                    waited: Date().timeIntervalSince(start)) {
            case .take: t.invalidate(); self.clear()
            case .giveUp: t.invalidate(); cutPending = !self.items.isEmpty
            case .wait: break
            }
        }
    }

    private func takeFromClipboard() {
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                    options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        set(urls)
    }

    private func set(_ urls: [URL]) {
        items = urls
        cutPending = !urls.isEmpty
        clipboardCount = NSPasteboard.general.changeCount
        post()
        watch?.invalidate()
        if urls.isEmpty {
            pill.hide()
        } else {
            if features.cutPill { pill.show(urls) }
            // Copying something else, or the files moving away, ends the cut.
            watch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.pill.updateHint()
                if NSPasteboard.general.changeCount != self.clipboardCount
                    || !self.items.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                    self.clear()
                }
            }
        }
    }

    /// Tells the Finder extension, for its badges and "Paste N Items Here". Every app
    /// hears the broadcast, so it carries the count; the paths go in a file only we
    /// and the extension can read.
    private func post() {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(RCNames.cutPath)
        try? Data(rcCutMessage(items).utf8).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        DistributedNotificationCenter.default().postNotificationName(
            .init(RCNames.cutChanged), object: rcCutBroadcast(items), userInfo: nil, deliverImmediately: true)
    }

    /// ⌘X sends ⌘C to Finder and Delete sends ⌘[: find those keys on the current keyboard layout.
    private func updateKeys() {
        if let c = currentKeycode(of: "c") { copyKeycode = c }
        backKeycode = currentKeycode(of: "[")
    }
}

func currentKeycode(of c: Character) -> Int64? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    return keycode(of: c, layout: Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data, keyboardType: UInt32(LMGetKbdType()))
}

/// The pill at the top of the screen, hanging from the notch on Macs that have
/// one. In Finder it shows each cut file with its preview and its own ×; in other
/// apps it stays small, as a reminder.
final class CutPill {
    private let model = PillModel()
    private var panel: NSPanel?
    private var hideLater: DispatchWorkItem?
    private var settle: DispatchWorkItem?

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.update() }
        // The pill lives on one desktop at a time (macOS left an "every desktop" window behind):
        // once a switch has ended, bring it to the desktop now on screen.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if let p = self?.panel, self?.model.open == true { p.orderOut(nil); p.orderFrontRegardless() }
                self?.update()
            }
        }
    }

    func show(_ urls: [URL]) {
        hideLater?.cancel()
        // A new cut opens at the size chosen in settings; changes to this cut keep the user's size.
        if !model.open || model.moved != nil { model.small = !features.cutPillFull }
        model.moved = nil
        model.urls = urls
        updateHint()
        if urls.count <= PillModel.shown { model.expanded = false }
        for url in urls.prefix(PillModel.shown) where model.previews[url] == nil {
            model.previews[url] = NSWorkspace.shared.icon(forFile: url.path)
            // Real previews for photos, PDFs and the like.
            let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
                guard let image = rep?.nsImage else { return }
                DispatchQueue.main.async { self?.model.previews[url] = image }
            }
        }
        update()
    }

    /// ⌘V and Esc work on the cut only while the keys are on; Pause can change that at any time.
    func updateHint() {
        let on = features.finderCut && !Engine.shared.paused
        if model.keysOn != on { model.keysOn = on }
    }

    /// The paste finished: a green check, then the pill tucks away.
    func moved(_ count: Int, byFinder: Bool) {
        guard features.cutPill else { return hide() }
        model.canUndo = byFinder
        present(true) { self.model.moved = count }
        let w = DispatchWorkItem { [weak self] in self?.hide() }
        hideLater = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }

    func hide() {
        hideLater?.cancel()
        present(false) {
            self.model.urls = []
            self.model.moved = nil
            self.model.expanded = false
        }
        model.previews = [:]
    }

    private func update() {
        // Shown in every app while something is cut; outside Finder only small, as a
        // reminder, and not over a full-screen app such as a video.
        let front = NSWorkspace.shared.frontmostApplication
        let away = front?.bundleIdentifier != "com.apple.finder"
        let hidden = away && front.map { appIsFullScreen($0.processIdentifier) } == true
        present(model.moved != nil || (!model.urls.isEmpty && !hidden)) { self.model.away = away }
    }

    /// Grows out of the notch on a spring, and shrinks back into it, like the
    /// Dynamic Island. SwiftUI animates the shape; the clear window around it is
    /// made big enough at once and trimmed once the spring has settled.
    private func present(_ visible: Bool, _ change: () -> Void = {}) {
        guard let screen = NSScreen.main else { return }
        let notch = screen.safeAreaInsets.top
        let top = notch > 0 ? screen.frame.maxY : screen.visibleFrame.maxY - 6
        let m: CGFloat = 30  // room for the shadow
        func frame(_ s: CGSize) -> NSRect {
            NSRect(x: screen.frame.midX - s.width / 2 - m, y: top - s.height - m, width: s.width + 2 * m, height: s.height + m)
        }
        let p = panel ?? makePanel(frame(model.size))
        panel = p
        model.notch = notch
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            model.notchWidth = screen.frame.width - l.width - r.width
        }
        let before = model.size
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? .easeInOut(duration: 0.2)
                      : visible ? .spring(response: 0.45, dampingFraction: 0.74)
                      : .spring(response: 0.34, dampingFraction: 0.9)) {
            change()
            model.open = visible
        }
        let after = model.size
        p.setFrame(frame(CGSize(width: max(before.width, after.width), height: max(before.height, after.height))), display: true)
        if visible && !p.isVisible { p.orderFrontRegardless() }
        p.ignoresMouseEvents = !visible
        settle?.cancel()
        let w = DispatchWorkItem { [weak self, weak p] in
            guard let self, let p else { return }
            p.setFrame(frame(self.model.size), display: true)
        }
        settle = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    private func makePanel(_ frame: NSRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false  // the shape draws its own, so it follows the animation
        p.collectionBehavior = [.moveToActiveSpace, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.contentView = NSHostingView(rootView: CutPillView(model: model, onExpand: { [weak self] open in
            self?.present(true) { self?.model.expanded = open }
        }, onSmall: { [weak self] small in
            self?.present(true) { self?.model.small = small; self?.model.away = false }
        }))
        return p
    }
}

final class PillModel: ObservableObject {
    static let shown = 4  // files with their own card; the rest count as "+N"
    @Published var urls: [URL] = []
    @Published var previews: [URL: NSImage] = [:]
    @Published var moved: Int?
    @Published var canUndo = false  // Finder moved them, so its ⌘Z puts them back
    @Published var keysOn = true
    @Published var expanded = false  // "+N" clicked: every cut file in a list
    @Published var small = false  // just the count, so it hides less of the window below
    @Published var away = false  // another app is in front: small, as a reminder
    var isSmall: Bool { small || away }
    @Published var notch: CGFloat = 0  // the top edge meets the notch when > 0
    @Published var open = false  // false: tucked into the notch (or gone, without one)

    /// The shape's size when open, for what it shows now.
    var openSize: CGSize {
        if moved != nil { return CGSize(width: 460, height: notch + 60) }
        if isSmall { return CGSize(width: 280, height: notch + 42) }
        return CGSize(width: 460, height: notch + (expanded ? 330 : 118))
    }
    @Published var notchWidth: CGFloat = 190
    var size: CGSize { open ? openSize : CGSize(width: notch > 0 ? notchWidth : 160, height: notch) }
    var radius: CGFloat { !open ? min(10, notch / 2) : isSmall && moved == nil ? 18 : 24 }
}

struct CutPillView: View {
    @ObservedObject var model: PillModel
    var onExpand: (Bool) -> Void = { _ in }
    var onSmall: (Bool) -> Void = { _ in }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: model.notch > 0 ? 0 : model.radius, bottomLeadingRadius: model.radius,
                                           bottomTrailingRadius: model.radius, topTrailingRadius: model.notch > 0 ? 0 : model.radius)
        // The content keeps its open layout and fades; only the black shape changes size.
        content
            .frame(width: model.openSize.width, height: model.openSize.height, alignment: .top)
            .modifier(BlurFade(on: model.open))
            .frame(width: model.size.width, height: model.size.height, alignment: .top)
            .clipShape(shape)
            .background(shape.fill(.black).shadow(color: .black.opacity(model.open ? 0.35 : 0), radius: 14, y: 6))
            .opacity(model.notch > 0 || model.open ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let n = model.moved {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white, .green)
                    Text(n == 1 ? "Moved 1 item" : "Moved \(n) items").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if model.canUndo {
                        Text("\u{2318}Z in Finder to undo").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .transition(.blurFade)
            } else if model.isSmall {
                HStack(spacing: 8) {
                    Image(systemName: "scissors").font(.system(size: 12, weight: .bold)).foregroundStyle(.orange)
                    Text(model.urls.count == 1 ? "1 item cut" : "\(model.urls.count) items cut")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    sizeButton
                    cancelButton
                }
                .contentShape(Rectangle())
                .onTapGesture { onSmall(false) }
                .transition(.blurFade)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "scissors").font(.system(size: 12, weight: .bold)).foregroundStyle(.orange)
                    Text(model.urls.count == 1 ? "1 item cut" : "\(model.urls.count) items cut")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(model.keysOn ? "\u{2318}V to move here \u{00B7} esc to cancel" : "\u{2318}V only copies now \u{00B7} \u{00D7} to cancel").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    sizeButton
                    cancelButton
                }
                HStack(spacing: 8) {
                    ForEach(model.urls.prefix(PillModel.shown), id: \.self) { FileCard(url: $0, preview: model.previews[$0]) }
                    if model.urls.count > PillModel.shown {
                        Button { onExpand(!model.expanded) } label: {
                            VStack(spacing: 2) {
                                Text(model.expanded ? "Less" : "+\(model.urls.count - PillModel.shown)")
                                    .font(.system(size: 13, weight: .semibold))
                                Image(systemName: model.expanded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: 44, height: 58)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.12)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(model.expanded ? "Show less" : "Show all \(model.urls.count) cut items")
                        .accessibilityLabel(model.expanded ? "Show less" : "Show all \(model.urls.count) cut items")
                    }
                }
                .transition(.blurFade)
                if model.expanded {
                    // Lazy: only the rows on screen are drawn, so thousands of files stay quick.
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(model.urls.dropFirst(PillModel.shown), id: \.self) { FileRow(url: $0) }
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .transition(.blurFade)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, model.notch + 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.urls)
    }

    /// Makes the pill small, or full size again.
    private var sizeButton: some View {
        let label = model.isSmall ? "Show the cut files" : "Make the pill small"
        return Button { onSmall(!model.isSmall) } label: {
            Image(systemName: model.isSmall ? "chevron.down.circle.fill" : "chevron.up.circle.fill")
                .font(.system(size: 15)).foregroundStyle(.white.opacity(0.5))
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private var cancelButton: some View {
        Button { CutBoard.shared.clear() } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.white.opacity(0.5))
        }
        .buttonStyle(.plain).help("Cancel the cut").accessibilityLabel("Cancel the cut")
    }
}

/// Apple's soft hand-off: content blurs, fades and settles in as the shape changes.
private struct BlurFade: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content.blur(radius: on ? 0 : 8).opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.94, anchor: .top)
    }
}

extension AnyTransition {
    static let blurFade = AnyTransition.modifier(active: BlurFade(on: false), identity: BlurFade(on: true))
}

/// One cut file: its preview, its name, and an × that takes it out of the cut.
private struct FileCard: View {
    let url: URL
    let preview: NSImage?
    @StateObject private var hover = Box(false)

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: preview ?? NSWorkspace.shared.icon(forFile: url.path))
                .resizable().aspectRatio(contentMode: .fit).frame(width: 32, height: 32)
            Text(url.lastPathComponent).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(.white.opacity(0.85))
        }
        .frame(width: 86, height: 58)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(hover.value ? 0.14 : 0.08)))
        .overlay(alignment: .topTrailing) {
            Button { CutBoard.shared.remove(url) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                    .foregroundStyle(.white, Color(white: 0.35))
            }
            .buttonStyle(.plain).offset(x: 5, y: -5)
            .help("Don\u{2019}t move \u{201C}\(url.lastPathComponent)\u{201D}")
            .accessibilityLabel("Remove \(url.lastPathComponent) from the cut")
        }
        .onHover { hover.value = $0 }
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// One cut file in the full list, with its own ×.
private struct FileRow: View {
    let url: URL
    @StateObject private var hover = Box(false)

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
            Text(url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button { CutBoard.shared.remove(url) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(hover.value ? 0.8 : 0.4))
            }
            .buttonStyle(.plain)
            .help("Don\u{2019}t move \u{201C}\(url.lastPathComponent)\u{201D}")
            .accessibilityLabel("Remove \(url.lastPathComponent) from the cut")
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hover.value ? 0.1 : 0)))
        .onHover { hover.value = $0 }
    }
}
