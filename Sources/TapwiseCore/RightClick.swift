import AppKit
import CryptoKit
import UniformTypeIdentifiers

/// Finder right-click menu: the pieces shared by the Finder extension and the app.

public enum RCAction: String, Codable, CaseIterable, CodingKeyRepresentable {
    case newFile, newFolder, copyPath, copyName
    /// Cut marks files; Paste Here moves them into the folder.
    case cut, paste
    /// Shows or hides hidden files in Finder, like ⌘⇧. (Command-Shift-period).
    case hiddenFiles
    /// Open in an app the user added; one menu item per app (see RCApp).
    case openIn

    /// The fixed rows of the menu layout, in default order.
    public static let builtIns: [RCAction] = [.newFile, .newFolder, .cut, .paste, .copyPath, .copyName, .hiddenFiles]

    /// Where the action makes sense at all.
    public var allowedPlaces: Set<RCPlace> {
        switch self {
        case .newFile, .newFolder, .paste, .hiddenFiles: return [.empty, .folder]
        case .cut: return [.folder, .file]
        case .copyPath, .openIn: return [.empty, .folder, .file]
        case .copyName: return [.folder, .file]
        }
    }
    public var title: String {
        switch self {
        case .newFile: return "New File"
        case .newFolder: return "New Folder"
        case .copyPath: return "Copy Path"
        case .copyName: return "Copy Name"
        case .cut: return "Cut"
        case .paste: return "Paste Here"
        case .hiddenFiles: return "Show Hidden Files"
        case .openIn: return "Open in"
        }
    }

    /// SF Symbol shown in Finder's menu and on the settings page.
    public var symbol: String {
        switch self {
        case .newFile: return "doc.badge.plus"
        case .newFolder: return "folder.badge.plus"
        case .copyPath: return "doc.on.clipboard"
        case .copyName: return "textformat"
        case .cut: return "scissors"
        case .paste: return "arrow.down.doc"
        case .hiddenFiles: return "eye"
        case .openIn: return "arrow.up.forward.app"
        }
    }
}

/// What was right-clicked: empty space in a window, a folder, or files.
public enum RCPlace: String, Codable, CaseIterable {
    case empty, folder, file
}

/// The user's choices for one action.
public struct RCActionRule: Encodable, Equatable {
    public var on: Bool
    public var places: Set<RCPlace>
    /// Lower-case extensions without the dot; empty means every file type.
    public var fileTypes: [String]

    public static func `default`(for a: RCAction) -> RCActionRule {
        // Show Hidden Files starts on empty space only, to keep folder menus short.
        RCActionRule(on: true, places: a == .hiddenFiles ? [.empty] : a.allowedPlaces, fileTypes: [])
    }

    public init(on: Bool, places: Set<RCPlace>, fileTypes: [String]) {
        self.on = on
        self.places = places
        self.fileTypes = fileTypes
    }
}

/// An app the user added: "Open in <name>" in Finder's menu.
public struct RCApp: Encodable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// The .app bundle; Tapwise launches only apps listed here.
    public var path: String
    public var rule: RCActionRule
    /// In Finder's main menu; otherwise under "Open in ▸".
    public var pinned: Bool
    /// Show only on items macOS says this app can open (see RCOpenCheck).
    public var smart: Bool = true

    public init(id: String, name: String, path: String, rule: RCActionRule, pinned: Bool, smart: Bool = true) {
        self.id = id
        self.name = name
        self.path = path
        self.rule = rule
        self.pinned = pinned
        self.smart = smart
    }
}

/// One row of the menu: a built-in action or an added app.
public enum RCItem: Equatable {
    case action(RCAction)
    case app(RCApp)

    /// Its key in `RCSettings.order`: the action's name, or "app:<id>".
    public var id: String {
        switch self {
        case .action(let a): return a.rawValue
        case .app(let app): return "app:" + app.id
        }
    }

    public var title: String {
        switch self {
        case .action(let a): return a.title
        case .app(let app): return "Open in \(app.name)"
        }
    }

    public var allowedPlaces: Set<RCPlace> {
        switch self {
        case .action(let a): return a.allowedPlaces
        case .app: return RCAction.openIn.allowedPlaces
        }
    }
}

/// The switches and menu layout. Stored as JSON at `RCNames.settingsPath`,
/// which the sandboxed extension may read.
public struct RCSettings: Codable, Equatable {
    public var enabled: Bool
    public var rules: [RCAction: RCActionRule]
    public var apps: [RCApp]
    /// Menu order by item id; always holds every built-in and app exactly once.
    public var order: [String]
    public var hiddenFileTypes: Set<RCFileType>
    /// Extensions the user added to New File ("yaml"), in order.
    public var customFileTypes: [String] = []
    /// "Choose App…" at the end of Open in.
    public var showChooseApp = true

    public static let `default` = RCSettings(
        enabled: false,
        rules: Dictionary(uniqueKeysWithValues: RCAction.builtIns.map { ($0, .default(for: $0)) }),
        apps: [], order: RCAction.builtIns.map(\.rawValue), hiddenFileTypes: [])

    public init(enabled: Bool, rules: [RCAction: RCActionRule], apps: [RCApp], order: [String], hiddenFileTypes: Set<RCFileType>) {
        self.enabled = enabled
        self.rules = rules
        self.apps = apps
        self.order = order
        self.hiddenFileTypes = hiddenFileTypes
    }

    /// Every row, in menu order.
    public var allItems: [RCItem] { order.compactMap(item) }

    public func item(_ id: String) -> RCItem? {
        if id.hasPrefix("app:") { return apps.first { "app:" + $0.id == id }.map(RCItem.app) }
        return RCAction(rawValue: id).flatMap { RCAction.builtIns.contains($0) ? .action($0) : nil }
    }

    public func rule(_ id: String) -> RCActionRule? {
        switch item(id) {
        case .action(let a)?: return rules[a] ?? .default(for: a)
        case .app(let app)?: return app.rule
        case nil: return nil
        }
    }

    public mutating func update(_ id: String, _ change: (inout RCActionRule) -> Void) {
        switch item(id) {
        case .action(let a)?:
            var r = rules[a] ?? .default(for: a)
            change(&r)
            rules[a] = r
        case .app(let app)?:
            if let i = apps.firstIndex(where: { $0.id == app.id }) { change(&apps[i].rule) }
        case nil: break
        }
    }

    /// Adds "Open in <name>" at the end of the menu; returns its id.
    @discardableResult
    public mutating func addApp(name: String, path: String) -> String {
        let id = UUID().uuidString
        // The first two go straight into the main menu; the rest under "Open in".
        apps.append(RCApp(id: id, name: name, path: path, rule: .default(for: .openIn), pinned: pinnedCount < 2))
        order.append("app:" + id)
        return id
    }

    /// An app picked with "Choose App…": added once, and shown everywhere again
    /// if it was taken off some menus. Returns its id.
    @discardableResult
    public mutating func rememberApp(name: String, path: String) -> String {
        guard let app = apps.first(where: { $0.path == path }) else { return addApp(name: name, path: path) }
        for p in RCAction.openIn.allowedPlaces { show("app:" + app.id, at: p) }
        return app.id
    }

    public mutating func removeApp(_ id: String) {
        apps.removeAll { $0.id == id }
        order.removeAll { $0 == "app:" + id }
    }

    public static let maxPinned = 3
    public var pinnedCount: Int { apps.filter(\.pinned).count }

    /// false when it would pin more than `maxPinned`.
    @discardableResult
    public mutating func setPinned(_ id: String, _ on: Bool) -> Bool {
        guard let i = apps.firstIndex(where: { $0.id == id }) else { return false }
        if on, !apps[i].pinned, pinnedCount >= Self.maxPinned { return false }
        apps[i].pinned = on
        return true
    }

    /// Takes an item off the menu at one place. An app left on no place is removed.
    public mutating func hide(_ id: String, at place: RCPlace) {
        update(id) { $0.places.remove(place) }
        if id.hasPrefix("app:"), rule(id)?.places.isEmpty == true { removeApp(String(id.dropFirst(4))) }
    }

    public mutating func show(_ id: String, at place: RCPlace) {
        update(id) { $0.on = true; $0.places.insert(place) }
    }

    /// Finder's menu: main items in order, then unpinned apps for "Open in ▸".
    public func menu(at place: RCPlace, extensions: [String] = [], canOpen: (RCApp) -> Bool = { _ in true }) -> (main: [RCItem], more: [RCApp]) {
        var main: [RCItem] = [], more: [RCApp] = []
        for item in items(at: place, extensions: extensions, canOpen: canOpen) {
            if case .app(let a) = item, !a.pinned { more.append(a) } else { main.append(item) }
        }
        return (main, more)
    }

    /// The menu for a right-click, in order. `extensions`: one per selected
    /// file (only used at `.file`); every one must be in the item's list.
    /// `canOpen`: whether an app can open what was right-clicked, for apps with
    /// `smart` on; file types the user typed win over it.
    public func items(at place: RCPlace, extensions: [String] = [], canOpen: (RCApp) -> Bool = { _ in true }) -> [RCItem] {
        guard enabled else { return [] }
        return allItems.filter { item in
            guard let r = rule(item.id), r.on, item.allowedPlaces.contains(place), r.places.contains(place) else { return false }
            if case .app(let app) = item, app.smart, place != .file || r.fileTypes.isEmpty, !canOpen(app) { return false }
            guard place == .file, !r.fileTypes.isEmpty else { return true }
            let wanted = Set(r.fileTypes.map { $0.lowercased() })
            return extensions.allSatisfy { wanted.contains($0.lowercased()) }
        }
    }

    /// false if the text isn't one plain extension, or New File already offers it.
    @discardableResult
    public mutating func addCustomType(_ text: String) -> Bool {
        guard let e = rcValidExtension(text), RCFileType(rawValue: e) == nil, !customFileTypes.contains(e) else { return false }
        customFileTypes.append(e)
        return true
    }

    public mutating func removeCustomType(_ ext: String) {
        customFileTypes.removeAll { $0 == ext }
    }

    public func newFileTypes(in group: RCFileGroup) -> [RCFileType] {
        group.types.filter { !hiddenFileTypes.contains($0) }
    }

    // Files from older or newer Tapwise versions may lack keys or name unknown
    // items: keep what is understood, default the rest.
    private enum CodingKeys: String, CodingKey { case enabled, rules, apps, order, hiddenFileTypes, customFileTypes, showChooseApp }
    private struct LooseRule: Decodable { var on: Bool?; var places: [String]?; var fileTypes: [String]? }
    private struct LooseApp: Decodable { var id, name, path: String?; var rule: LooseRule?; var pinned, smart: Bool? }
    private struct Maybe<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        let raw = (try? c.decodeIfPresent([String: LooseRule].self, forKey: .rules)) ?? [:]
        rules = Dictionary(uniqueKeysWithValues: RCAction.builtIns.map { a in
            let d = RCActionRule.default(for: a)
            guard let r = raw[a.rawValue] else { return (a, d) }
            return (a, RCActionRule(on: r.on ?? d.on,
                                    places: r.places.map { Set($0.compactMap(RCPlace.init(rawValue:))) } ?? d.places,
                                    fileTypes: r.fileTypes ?? d.fileTypes))
        })
        // One app at a time: a damaged or newer entry mustn't take the others with it.
        apps = ((try? c.decodeIfPresent([Maybe<LooseApp>].self, forKey: .apps)) ?? []).compactMap { m in
            guard let a = m.value, let id = a.id, let name = a.name, let path = a.path else { return nil }
            let d = RCActionRule.default(for: .openIn)
            let rule = RCActionRule(on: a.rule?.on ?? d.on,
                                    places: a.rule?.places.map { Set($0.compactMap(RCPlace.init(rawValue:))) } ?? d.places,
                                    fileTypes: a.rule?.fileTypes ?? d.fileTypes)
            return RCApp(id: id, name: name, path: path, rule: rule, pinned: a.pinned ?? false, smart: a.smart ?? true)
        }
        hiddenFileTypes = Set(((try? c.decodeIfPresent([String].self, forKey: .hiddenFileTypes)) ?? []).compactMap(RCFileType.init(rawValue:)))
        customFileTypes = []
        showChooseApp = (try? c.decodeIfPresent(Bool.self, forKey: .showChooseApp)) ?? true
        for e in ((try? c.decodeIfPresent([String].self, forKey: .customFileTypes)) ?? []).compactMap(rcValidExtension)
        where !customFileTypes.contains(e) { customFileTypes.append(e) }
        order = []
        let all = RCAction.builtIns.map(\.rawValue) + apps.map { "app:" + $0.id }
        for id in (try? c.decodeIfPresent([String].self, forKey: .order)) ?? [] where all.contains(id) && !order.contains(id) {
            order.append(id)
        }
        order += all.filter { !order.contains($0) }
    }
}

/// Open in: which app, and what to open. nil unless the request names an app
/// the user added (requests can come from any local program).
public func rcOpenPlan(_ req: RCRequest, _ settings: RCSettings,
                       isTerminal: (URL) -> Bool = { _ in false },
                       isFolder: (String) -> Bool = rcIsFolder) -> (app: URL, urls: [URL])? {
    guard req.action == .openIn, let id = req.option, let app = settings.apps.first(where: { $0.id == id }) else { return nil }
    let appURL = URL(fileURLWithPath: app.path)
    var urls = rcOpenURLs(req)
    // A terminal runs a file it opens (.command, .sh): give it only folders.
    if isTerminal(appURL) { urls = rcFoldersOnly(urls, isFolder: isFolder) }
    return (appURL, urls)
}

/// Files become the folder they're in, once each: what a terminal may be given.
public func rcFoldersOnly(_ urls: [URL], isFolder: (String) -> Bool = rcIsFolder) -> [URL] {
    var seen = Set<String>()
    return urls.map { isFolder($0.path) ? $0 : $0.deletingLastPathComponent() }.filter { seen.insert($0.path).inserted }
}

public func rcIsFolder(_ path: String) -> Bool {
    var d: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &d) && d.boolValue
}

/// Requests come over a channel any local program can post to. Refuse any that
/// touch system or Library folders (login items, app containers), after
/// resolving ".." and symlinks. The user's cloud files live in Library too: those are fine.
public func rcRequestAllowed(_ req: RCRequest, home: String) -> Bool {
    let blocked = [home + "/Library", "/Library", "/System", "/usr", "/bin", "/sbin", "/private", "/etc", "/var", "/cores", "/opt"]
    let cloud = [home + "/Library/Mobile Documents/", home + "/Library/CloudStorage/"]  // iCloud Drive; Dropbox, OneDrive…
    if req.action == .cut, req.items.contains(where: { rcIsCloudAppFolder($0, home: home) }) { return false }
    return ([req.target] + req.items).allSatisfy { p in
        let r = URL(fileURLWithPath: p).standardizedFileURL.resolvingSymlinksInPath().path
        return cloud.contains(where: r.hasPrefix) || !blocked.contains { r == $0 || r.hasPrefix($0 + "/") }
    }
}

/// An app's own folder in iCloud Drive ("TextEdit" is com~apple~TextEdit/Documents),
/// or iCloud Drive itself: moving one away would take the app's files from it.
public func rcIsCloudAppFolder(_ path: String, home: String) -> Bool {
    let root = home + "/Library/Mobile Documents/"
    guard path.hasPrefix(root) else { return false }
    let parts = path.dropFirst(root.count).split(separator: "/")
    return parts.count == 1 || parts.count == 2 && parts[0] != "com~apple~CloudDocs" && parts[1] == "Documents"
}

/// App bundles, Photos libraries and other packages look like folders but must
/// not get files put inside them.
func rcIsPackage(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
}

/// What Open in opens: the selection, or the window's folder when nothing is selected.
public func rcOpenURLs(_ req: RCRequest) -> [URL] {
    (req.items.isEmpty ? [req.target] : req.items).map { URL(fileURLWithPath: $0) }
}

/// "png, .JPG heic" -> ["png", "jpg", "heic"]: what the user types in a file-types box.
public func rcParseExtensions(_ text: String) -> [String] {
    var out: [String] = []
    for part in text.split(whereSeparator: { ", ;\n\t".contains($0) }) {
        let e = part.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        if !e.isEmpty, !out.contains(e) { out.append(e) }
    }
    return out
}

public enum RCFileType: String, Codable, CaseIterable {
    case txt, rtf, md, html, css, js, py, swift, sh

    public var title: String {
        switch self {
        case .txt: return "Text (.txt)"
        case .rtf: return "Rich Text (.rtf)"
        case .md: return "Markdown (.md)"
        case .html: return "HTML (.html)"
        case .css: return "CSS (.css)"
        case .js: return "JavaScript (.js)"
        case .py: return "Python (.py)"
        case .swift: return "Swift (.swift)"
        case .sh: return "Shell (.sh)"
        }
    }

    public var symbol: String {
        switch self {
        case .txt: return "doc.text"
        case .rtf: return "doc.richtext"
        case .md: return "list.bullet.rectangle"
        case .html: return "globe"
        case .css: return "paintbrush"
        case .js: return "curlybraces"
        case .py: return "chevron.left.forwardslash.chevron.right"
        case .swift: return "swift"
        case .sh: return "terminal"
        }
    }

    /// What a new file starts with: empty, except Rich Text, which needs a
    /// header for TextEdit to open it as RTF.
    public var initialContents: Data {
        self == .rtf ? Data(#"{\rtf1\ansi\deff0 }"#.utf8) : Data()
    }
}

/// The headed sections of the New File submenu, in menu order.
public enum RCFileGroup: CaseIterable {
    case text, code

    public var title: String {
        switch self {
        case .text: return "Text Documents"
        case .code: return "Programming & Development"
        }
    }

    public var types: [RCFileType] {
        switch self {
        case .text: return [.txt, .rtf, .md]
        case .code: return [.html, .css, .js, .py, .swift, .sh]
        }
    }
}

/// One click in the Finder menu, sent from the extension to the app as a
/// distributed notification's `object` string (the sandbox forbids `userInfo`).
public struct RCRequest: Codable, Equatable {
    public static let maxItems = 1000

    public var action: RCAction
    public var target: String
    public var items: [String]
    public var option: String?
    /// Signature over everything else, made with the secret (see `rcSign`).
    public var token: String?
    /// When it was signed (seconds since 1970), and a value used only once.
    public var time: Int?
    public var nonce: String?

    public init(action: RCAction, target: String, items: [String], option: String?) {
        self.action = action
        self.target = target
        self.items = items
        self.option = option
    }

    /// nil when there are too many items to send.
    public func encoded() -> String? {
        guard items.count <= Self.maxItems, let d = try? JSONEncoder().encode(self) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    public static func decode(_ s: String) -> RCRequest? {
        guard let r = try? JSONDecoder().decode(RCRequest.self, from: Data(s.utf8)), r.items.count <= maxItems else { return nil }
        return r
    }
}

/// Requests travel over a channel any local program can post to and listen to,
/// sandboxed apps included. Only the extension can read the secret file (its
/// sandbox allows the app's settings folder), so the secret never travels: the
/// extension signs each request with it (HMAC-SHA256), with the time and a
/// one-time value, and the app checks all three.
public let RC_REQUEST_MAX_AGE = 10.0  // seconds; Finder starting TouchSnap takes about 1-2

private func rcSigned(_ req: RCRequest) -> Data {
    var r = req
    r.token = nil
    let e = JSONEncoder()
    e.outputFormatting = .sortedKeys  // same bytes on both sides
    return (try? e.encode(r)) ?? Data()
}

public func rcSign(_ req: RCRequest, secret: String, now: Date = Date(), nonce: String = UUID().uuidString) -> RCRequest {
    var r = req
    r.time = Int(now.timeIntervalSince1970)
    r.nonce = nonce
    let mac = HMAC<SHA256>.authenticationCode(for: rcSigned(r), using: SymmetricKey(data: Data(secret.utf8)))
    r.token = Data(mac).base64EncodedString()
    return r
}

/// The app's side: right signature, recent, and not seen before.
public final class RCVerifier {
    private let key: SymmetricKey?
    private var seen: [String: Date] = [:]

    public init(secret: String?) {
        key = secret.flatMap { $0.isEmpty ? nil : SymmetricKey(data: Data($0.utf8)) }
    }

    public func accept(_ req: RCRequest, now: Date = Date()) -> Bool {
        guard let key, let token = req.token, let mac = Data(base64Encoded: token),
              let time = req.time, let nonce = req.nonce,
              abs(now.timeIntervalSince1970 - Double(time)) <= RC_REQUEST_MAX_AGE,
              HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: rcSigned(req), using: key)
        else { return false }
        seen = seen.filter { now.timeIntervalSince($0.value) <= 2 * RC_REQUEST_MAX_AGE }  // older ones fail the time check anyway
        guard seen[nonce] == nil else { return false }
        seen[nonce] = now
        return true
    }
}

public enum RCNames {
    public static let request = "io.github.usmannoor90.Tapwise.rc.request"
    public static let ready = "io.github.usmannoor90.Tapwise.rc.ready"
    public static let settingsChanged = "io.github.usmannoor90.Tapwise.rc.settingsChanged"
    /// Open in's option for "Choose App…": Tapwise asks which app.
    public static let chooseApp = "choose"
    /// Tapwise to extension: how many items are cut (object: the count as text).
    public static let cutChanged = "io.github.usmannoor90.Tapwise.rc.cutChanged"
    /// Tapwise → extension: object "1" when Finder shows hidden files, "0" when not.
    public static let hiddenChanged = "io.github.usmannoor90.Tapwise.rc.hiddenChanged"
    /// Relative to the user's real home folder (not the extension's container).
    public static let settingsPath = "Library/Application Support/Tapwise/right-click.json"
    /// The secret requests are signed with; made once by the app.
    public static let tokenPath = "Library/Application Support/Tapwise/request-token"
    /// Which files are cut, for the extension's badges: a file only it can read,
    /// because the cutChanged broadcast reaches every app.
    public static let cutPath = "Library/Application Support/Tapwise/cut.json"
    public static let extensionID = "io.github.usmannoor90.Tapwise.FinderExtension"
    public static let appID = "io.github.usmannoor90.Tapwise"
}

/// Finder-style free name: "base.ext", then "base 2.ext", "base 3.ext"…
public func rcUniqueURL(in dir: URL, base: String, ext: String?, exists: (URL) -> Bool) -> URL {
    func url(_ n: Int) -> URL {
        let name = n == 1 ? base : "\(base) \(n)"
        return dir.appendingPathComponent(ext.map { "\(name).\($0)" } ?? name)
    }
    var n = 1
    while exists(url(n)) { n += 1 }
    return url(n)
}

public enum RCError: LocalizedError {
    case notAFolder(String), intoItself(String), appFolder, unsupported
    public var errorDescription: String? {
        switch self {
        case .notAFolder(let p): return "\u{201C}\(p)\u{201D} is not a folder that exists."
        case .intoItself(let p): return "\u{201C}\((p as NSString).lastPathComponent)\u{201D} can\u{2019}t go inside itself."
        case .appFolder: return "This iCloud folder belongs to an app, which would lose its files."
        case .unsupported: return "TouchSnap can't do that here."
        }
    }
}

/// New File / New Folder: an empty item with a free Finder-style name in the
/// request's folder. Never replaces anything.
public func rcCreate(_ req: RCRequest, fm: FileManager = .default) throws -> URL {
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: req.target, isDirectory: &isDir), isDir.boolValue else { throw RCError.notAFolder(req.target) }
    let dir = URL(fileURLWithPath: req.target, isDirectory: true)
    guard !rcIsPackage(dir) else { throw RCError.notAFolder(req.target) }
    let exists = { (u: URL) in fm.fileExists(atPath: u.path) }
    switch req.action {
    case .newFile:
        // "ext:yaml": an empty file of a type the user added.
        if let o = req.option, o.hasPrefix("ext:") {
            guard let e = rcValidExtension(String(o.dropFirst(4))) else { throw RCError.unsupported }
            let url = rcUniqueURL(in: dir, base: "untitled", ext: e, exists: exists)
            try Data().write(to: url, options: .withoutOverwriting)
            return url
        }
        guard let t = req.option.flatMap(RCFileType.init(rawValue:)) else { throw RCError.unsupported }
        let url = rcUniqueURL(in: dir, base: "untitled", ext: t.rawValue, exists: exists)
        // withoutOverwriting: if something appeared since the name was picked, fail instead of replacing it.
        try t.initialContents.write(to: url, options: .withoutOverwriting)
        return url
    case .newFolder:
        let url = rcUniqueURL(in: dir, base: "untitled folder", ext: nil, exists: exists)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    case .copyPath, .copyName, .openIn, .cut, .paste, .hiddenFiles:
        throw RCError.unsupported
    }
}

/// Reads `pluginkit -m -i <id>`: "+" on, "-" or blank off, nil when the
/// extension isn't registered (Tapwise not in a real folder yet).
public func rcPluginkitIsOn(_ output: String) -> Bool? {
    guard let line = output.split(separator: "\n").first(where: { $0.contains(RCNames.extensionID) }) else { return nil }
    return line.first == "+"
}

/// Windows-style form of a path: backslashes, and a drive's name as its letter
/// ("/Volumes/USB/a" -> "USB:\a").
public func rcWindowsPath(_ posix: String) -> String {
    let parts = posix.split(separator: "/").map(String.init)
    if parts.count >= 2, parts[0] == "Volumes" {
        return parts[1] + ":\\" + parts.dropFirst(2).joined(separator: "\\")
    }
    return "\\" + parts.joined(separator: "\\")
}

/// New and pasted items are shown in a Finder window, except on the Desktop,
/// where they are already in view (a window would open the Desktop folder).
public func rcRevealInWindow(_ dir: URL, home: String) -> Bool {
    dir.standardizedFileURL.path != URL(fileURLWithPath: home).appendingPathComponent("Desktop").path
}

/// Paste Here: moves items into `dir` the way Finder does. A taken name gets a
/// free one ("x 2.txt"); nothing is ever replaced. Items already in `dir` stay
/// put. One failure doesn't stop the rest.
public func rcMove(_ items: [URL], into dir: URL, home: String = NSHomeDirectory(), fm: FileManager = .default) -> (moved: [URL], failed: [(URL, Error)]) {
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue, !rcIsPackage(dir) else {
        return ([], items.map { ($0, RCError.notAFolder(dir.path)) })
    }
    let to = dir.resolvingSymlinksInPath().path
    var moved: [URL] = [], failed: [(URL, Error)] = []
    for item in items {
        // Resolve the folder it's in, not the item: a symlink moves as itself.
        let from = item.deletingLastPathComponent().resolvingSymlinksInPath().path + "/" + item.lastPathComponent
        if (from as NSString).deletingLastPathComponent == to { moved.append(item); continue }
        if rcIsCloudAppFolder(from, home: home) { failed.append((item, RCError.appFolder)); continue }
        if to == from || to.hasPrefix(from + "/") { failed.append((item, RCError.intoItself(item.path))); continue }
        // attributesOfItem doesn't follow links, so a dangling link still counts.
        guard let attrs = try? fm.attributesOfItem(atPath: item.path) else {
            failed.append((item, CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: item.path]))); continue
        }
        // An app or other package is a folder too, but its extension must stay last.
        let plainFolder = attrs[.type] as? FileAttributeType == .typeDirectory && !rcIsPackage(item)
        let ext = plainFolder || item.pathExtension.isEmpty ? nil : item.pathExtension
        let base = ext == nil ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
        let dest = rcUniqueURL(in: dir, base: base, ext: ext) { fm.fileExists(atPath: $0.path) }
        // moveItem refuses an existing destination, so a race can't replace anything.
        do { try fm.moveItem(at: item, to: dest); moved.append(dest) } catch { failed.append((item, error)) }
    }
    return (moved, failed)
}

/// " .YAML " -> "yaml". nil unless it is one plain extension: letters and
/// digits only (no dots or slashes, so it can't name another folder), 1-16 long.
public func rcValidExtension(_ text: String) -> String? {
    var e = text.trimmingCharacters(in: .whitespaces).lowercased()
    if e.hasPrefix(".") { e.removeFirst() }
    guard (1...16).contains(e.count), e.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
    return e
}

/// Which apps can open what: macOS's own list (the apps' declared document
/// types), plus terminals for folders, which open them but don't declare it.
/// Answers are cached by app and kind: Finder waits for its menu.
public final class RCOpenCheck {
    /// The kind for a folder; files use their extension.
    public static let folder = "/"
    public static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "org.alacritty", "co.zeit.hyper", "com.github.wez.wezterm",
    ]
    private var cache: [String: Bool] = [:]

    public init() {}

    /// true when the app can open every kind ("txt", `folder`).
    public func canOpen(_ app: RCApp, kinds: [String]) -> Bool {
        Set(kinds).allSatisfy { one(app.path, $0.lowercased()) }
    }

    private func one(_ path: String, _ kind: String) -> Bool {
        if kind.isEmpty { return true }  // Makefile, .gitignore: no type to ask about
        let key = path + "\u{0}" + kind
        if let v = cache[key] { return v }
        let app = URL(fileURLWithPath: path).standardizedFileURL
        var v: Bool
        if kind == Self.folder, let id = Bundle(url: app)?.bundleIdentifier, Self.terminals.contains(id) {
            v = true
        } else {
            let type = kind == Self.folder ? UTType.folder : (UTType(filenameExtension: kind) ?? .data)
            let apps = NSWorkspace.shared.urlsForApplications(toOpen: type)
            // No app claims it (an odd extension, or no answer): can't tell, so show.
            v = apps.isEmpty || apps.contains { $0.standardizedFileURL.path == app.path }
        }
        cache[key] = v
        return v
    }

    /// Apps can be installed or removed while this runs.
    public func clear() { cache.removeAll() }
}

/// The menu item's title: what clicking it will do.
public func rcHiddenFilesTitle(showing: Bool) -> String { showing ? "Hide Hidden Files" : "Show Hidden Files" }

/// Tapwise → extension on cutChanged: how many items are cut, and the paths to
/// badge (the first 500, to keep the notification small).
public struct RCCut: Codable, Equatable {
    public var count: Int
    public var paths: [String]
    public init(count: Int, paths: [String]) { self.count = count; self.paths = paths }
}

/// What cutChanged broadcasts: the count only. The paths go in `RCNames.cutPath`.
public func rcCutBroadcast(_ items: [URL]) -> String { String(items.count) }

public func rcCutMessage(_ items: [URL]) -> String {
    let cut = RCCut(count: items.count, paths: items.prefix(500).map(\.path))
    return String(data: (try? JSONEncoder().encode(cut)) ?? Data(), encoding: .utf8) ?? "0"
}

/// Accepts the old plain count ("3") too; anything else means nothing is cut.
public func rcCutDecode(_ s: String?) -> RCCut {
    guard let s else { return RCCut(count: 0, paths: []) }
    if let n = Int(s) { return RCCut(count: n, paths: []) }
    return (try? JSONDecoder().decode(RCCut.self, from: Data(s.utf8))) ?? RCCut(count: 0, paths: [])
}

/// Finder sometimes runs two copies of the extension and merges their menus,
/// asking both within milliseconds of one right-click. Each file picker runs its
/// own copy too, which must answer. So the first copy to claim a right-click
/// answers it and others stay quiet for that moment. `last` is the previous
/// claim, "<time> <pid>".
public let RC_MENU_CLAIM_WINDOW = 0.5  // seconds; far below the time between two right-clicks
public func rcClaimMenu(last: String?, now: Double, pid: Int32) -> Bool {
    guard let parts = last?.split(separator: " "), parts.count == 2,
          let t = Double(parts[0]), let p = Int32(parts[1]) else { return true }
    return p == pid || now - t > RC_MENU_CLAIM_WINDOW
}
