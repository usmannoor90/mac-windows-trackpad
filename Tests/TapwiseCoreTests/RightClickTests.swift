// Finder right-click menu: settings, requests, naming and path rules.
import AppKit
import Foundation
import Testing
@testable import TapwiseCore

@Suite struct RightClickTests {
    private func ids(_ s: RCSettings, _ place: RCPlace, _ ext: [String] = []) -> [String] {
        s.items(at: place, extensions: ext).map(\.id)
    }

    private func on() -> RCSettings { var s = RCSettings.default; s.enabled = true; return s }

    @Test func desktopItemsAreNotShownInAWindow() {
        #expect(!rcRevealInWindow(URL(fileURLWithPath: "/Users/a/Desktop"), home: "/Users/a"))
        #expect(!rcRevealInWindow(URL(fileURLWithPath: "/Users/a/Desktop/"), home: "/Users/a"))
        #expect(rcRevealInWindow(URL(fileURLWithPath: "/Users/a/Desktop/Folder"), home: "/Users/a"))
        #expect(rcRevealInWindow(URL(fileURLWithPath: "/Users/a/Documents"), home: "/Users/a"))
    }

    @Test func defaultsAreOffWithAllActions() {
        var s = RCSettings.default
        #expect(s.enabled == false)
        #expect(s.items(at: .empty).isEmpty, "main switch off hides everything")
        s.enabled = true
        #expect(ids(s, .empty) == ["newFile", "newFolder", "paste", "copyPath", "hiddenFiles"])
        #expect(ids(s, .folder) == ["newFile", "newFolder", "cut", "paste", "copyPath", "copyName"])
        #expect(ids(s, .file, ["txt"]) == ["cut", "copyPath", "copyName"])
        #expect(!RCAction.builtIns.contains(.openIn), "Open in is per app, not a built-in row")
    }

    @Test func placesOnlyWhereTheActionMakesSense() {
        #expect(RCAction.copyName.allowedPlaces == [.folder, .file])
        #expect(RCAction.newFile.allowedPlaces == [.empty, .folder])
        var s = on()
        s.rules[.copyName]!.places.insert(.empty)  // not allowed: ignored
        #expect(!ids(s, .empty).contains("copyName"))
    }

    @Test func actionSwitchedOffOrUntickedPlaceIsHidden() {
        var s = on()
        s.rules[.copyName]!.on = false
        s.rules[.copyPath]!.places.remove(.empty)
        #expect(!ids(s, .file, ["md"]).contains("copyName"))
        #expect(!ids(s, .empty).contains("copyPath"))
        #expect(ids(s, .folder).contains("copyPath"))
    }

    @Test func fileTypesFilterFiles() {
        var s = on()
        s.rules[.copyName]!.fileTypes = ["png", "JPG"]
        #expect(ids(s, .file, ["png"]).contains("copyName"))
        #expect(ids(s, .file, ["jpg", "PNG"]).contains("copyName"), "case-insensitive")
        #expect(!ids(s, .file, ["png", "txt"]).contains("copyName"), "every file must match")
        #expect(!ids(s, .file, [""]).contains("copyName"), "no extension does not match a list")
        #expect(ids(s, .folder).contains("copyName"), "folders ignore the file-type list")
    }

    @Test func fileTypesParsedFromText() {
        #expect(rcParseExtensions(" .png, jpg  heic;PNG ") == ["png", "jpg", "heic"])
        #expect(rcParseExtensions("   ") == [])
    }

    @Test func orderIsFollowed() {
        var s = on()
        s.order = ["copyPath", "newFolder", "newFile", "copyName"]
        #expect(ids(s, .empty) == ["copyPath", "newFolder", "newFile"])
    }

    @Test func newFileTypesCanBeHidden() {
        var s = RCSettings.default
        #expect(s.newFileTypes(in: .code) == [.html, .css, .js, .py, .swift, .sh])
        s.hiddenFileTypes = [.css, .swift]
        #expect(s.newFileTypes(in: .code) == [.html, .js, .py, .sh])
        #expect(s.newFileTypes(in: .text) == [.txt, .rtf, .md])
    }

    @Test func addedAppShowsEverywhereAfterBuiltIns() {
        var s = on()
        let id = s.addApp(name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app")
        #expect(ids(s, .empty) == ["newFile", "newFolder", "paste", "copyPath", "hiddenFiles", "app:" + id])
        #expect(ids(s, .folder).last == "app:" + id)
        #expect(ids(s, .file, ["py"]).last == "app:" + id)
        #expect(s.items(at: .empty).last?.title == "Open in Visual Studio Code")
    }

    @Test func appRuleFiltersLikeBuiltIns() {
        var s = on()
        let id = s.addApp(name: "Code", path: "/Applications/Code.app")
        s.update("app:" + id) { $0.fileTypes = ["py", "swift"]; $0.places.remove(.empty) }
        #expect(ids(s, .file, ["py"]).contains("app:" + id))
        #expect(!ids(s, .file, ["txt"]).contains("app:" + id))
        #expect(!ids(s, .empty).contains("app:" + id))
        s.update("app:" + id) { $0.on = false }
        #expect(!ids(s, .folder).contains("app:" + id))
    }

    @Test func removeAppDropsItEverywhere() {
        var s = on()
        let a = s.addApp(name: "Terminal", path: "/System/Applications/Utilities/Terminal.app")
        let b = s.addApp(name: "Warp", path: "/Applications/Warp.app")
        s.removeApp(a)
        #expect(s.apps.map(\.id) == [b])
        #expect(!s.order.contains("app:" + a))
        #expect(ids(s, .folder).last == "app:" + b)
    }

    @Test func openPlanUsesOnlyKnownApps() {
        var s = on()
        let id = s.addApp(name: "Terminal", path: "/System/Applications/Utilities/Terminal.app")
        let folder = RCRequest(action: .openIn, target: "/Users/me/proj", items: [], option: id)
        let plan = try! #require(rcOpenPlan(folder, s))
        #expect(plan.app.path == "/System/Applications/Utilities/Terminal.app")
        #expect(plan.urls.map(\.path) == ["/Users/me/proj"], "no selection: the window's folder")
        let files = RCRequest(action: .openIn, target: "/Users/me/proj", items: ["/Users/me/proj/a.py", "/Users/me/proj/b.py"], option: id)
        #expect(rcOpenPlan(files, s)?.urls.map(\.lastPathComponent) == ["a.py", "b.py"])
        #expect(rcOpenPlan(RCRequest(action: .openIn, target: "/", items: [], option: "not-added"), s) == nil, "unknown id: nothing opens")
        #expect(rcOpenPlan(RCRequest(action: .openIn, target: "/", items: [], option: nil), s) == nil)
        #expect(rcOpenPlan(RCRequest(action: .newFile, target: "/", items: [], option: id), s) == nil)
    }

    @Test func firstTwoAppsArePinnedRestGoUnderOpenIn() {
        var s = on()
        let a = s.addApp(name: "Code", path: "/A/Code.app")
        let b = s.addApp(name: "Terminal", path: "/A/Terminal.app")
        let c = s.addApp(name: "iTerm", path: "/A/iTerm.app")
        #expect(s.apps.map(\.pinned) == [true, true, false])
        let m = s.menu(at: .folder)
        #expect(m.main.map(\.id) == ["newFile", "newFolder", "cut", "paste", "copyPath", "copyName", "app:" + a, "app:" + b])
        #expect(m.more.map(\.id) == [c])
    }

    @Test func atMostThreeAppsPinned() {
        var s = on()
        let ids = (0..<4).map { s.addApp(name: "App\($0)", path: "/A/\($0).app") }
        let third = s.setPinned(ids[2], true)
        let fourth = s.setPinned(ids[3], true)
        #expect(third && !fourth, "fourth pin refused")
        #expect(s.pinnedCount == 3)
        let unpin = s.setPinned(ids[0], false), again = s.setPinned(ids[3], true)
        #expect(unpin && again)
    }

    @Test func hideRemovesFromOnePlaceOnly() {
        var s = on()
        s.hide("copyName", at: .file)
        #expect(!ids(s, .file, ["txt"]).contains("copyName"))
        #expect(ids(s, .folder).contains("copyName"))
        s.show("copyName", at: .file)
        #expect(ids(s, .file, ["txt"]).contains("copyName"))
    }

    @Test func appHiddenEverywhereIsDeleted() {
        var s = on()
        let a = s.addApp(name: "Code", path: "/A/Code.app")
        s.hide("app:" + a, at: .empty)
        s.hide("app:" + a, at: .folder)
        #expect(s.apps.count == 1)
        s.hide("app:" + a, at: .file)
        #expect(s.apps.isEmpty && !s.order.contains("app:" + a))
    }

    @Test func appWithoutPinnedKeyDecodesUnpinned() throws {
        let json = #"{"enabled":true,"apps":[{"id":"x","name":"Code","path":"/A/Code.app","rule":{"on":true,"places":["folder"],"fileTypes":[]}}]}"#
        let s = try JSONDecoder().decode(RCSettings.self, from: Data(json.utf8))
        #expect(s.apps.first?.pinned == false)
        #expect(s.order.last == "app:x")
    }

    @Test func smartAppsShowOnlyWhereTheyCanOpen() {
        var s = on()
        let a = s.addApp(name: "TextEdit", path: "/A/TextEdit.app")
        let no: (RCApp) -> Bool = { _ in false }
        #expect(s.apps[0].smart, "on by default")
        #expect(!s.items(at: .folder, canOpen: no).map(\.id).contains("app:" + a))
        #expect(s.items(at: .folder).map(\.id).contains("app:" + a), "no check given: shown")
        s.apps[0].smart = false
        #expect(s.items(at: .folder, canOpen: no).map(\.id).contains("app:" + a), "switch off: always shown")
    }

    @Test func typedFileTypesWinOverTheCheck() {
        var s = on()
        let a = s.addApp(name: "Code", path: "/A/Code.app")
        s.update("app:" + a) { $0.fileTypes = ["log"] }
        let no: (RCApp) -> Bool = { _ in false }
        #expect(s.items(at: .file, extensions: ["log"], canOpen: no).map(\.id).contains("app:" + a))
        #expect(!s.items(at: .folder, canOpen: no).map(\.id).contains("app:" + a), "folders still checked")
    }

    @Test func appWithoutSmartKeyDecodesSmart() throws {
        let json = #"{"apps":[{"id":"x","name":"Code","path":"/A/Code.app","rule":{"on":true,"places":["folder"],"fileTypes":[]}}]}"#
        #expect(try JSONDecoder().decode(RCSettings.self, from: Data(json.utf8)).apps.first?.smart == true)
    }

    @Test func openCheckAsksMacOS() {
        let check = RCOpenCheck()
        let textEdit = RCApp(id: "t", name: "TextEdit", path: "/System/Applications/TextEdit.app", rule: .default(for: .openIn), pinned: false)
        let terminal = RCApp(id: "m", name: "Terminal", path: "/System/Applications/Utilities/Terminal.app", rule: .default(for: .openIn), pinned: false)
        #expect(check.canOpen(textEdit, kinds: ["txt"]))
        #expect(!check.canOpen(textEdit, kinds: [RCOpenCheck.folder]))
        #expect(!check.canOpen(textEdit, kinds: ["txt", RCOpenCheck.folder]), "every item must fit")
        #expect(check.canOpen(terminal, kinds: [RCOpenCheck.folder]), "terminals open folders though macOS doesn't list them")
        #expect(check.canOpen(textEdit, kinds: ["zzqqxx9"]), "no app claims it: can't tell, so show")
    }

    @Test func chooseAppOpensSelectionOrWindowFolder() {
        let none = RCRequest(action: .openIn, target: "/Users/me/proj", items: [], option: RCNames.chooseApp)
        #expect(rcOpenURLs(none).map(\.path) == ["/Users/me/proj"])
        let two = RCRequest(action: .openIn, target: "/Users/me", items: ["/Users/me/a.py", "/Users/me/b"], option: RCNames.chooseApp)
        #expect(rcOpenURLs(two).map(\.lastPathComponent) == ["a.py", "b"])
        #expect(rcOpenPlan(none, on()) == nil, "choose is not an added app")
    }

    @Test func rememberingAnAppAddsItOnce() {
        var s = on()
        let a = s.rememberApp(name: "Zed", path: "/Applications/Zed.app")
        let b = s.rememberApp(name: "Zed", path: "/Applications/Zed.app")
        #expect(a == b && s.apps.count == 1)
        #expect(s.order.last == "app:" + a)
    }

    @Test func rememberingARemovedFromPlaceAppShowsItEverywhere() {
        var s = on()
        let a = s.addApp(name: "Zed", path: "/Applications/Zed.app")
        s.hide("app:" + a, at: .folder)
        _ = s.rememberApp(name: "Zed", path: "/Applications/Zed.app")
        #expect(s.items(at: .folder).map(\.id).contains("app:" + a))
    }

    @Test func chooseAppIsOnByDefaultAndSaved() throws {
        var s = on()
        #expect(s.showChooseApp)
        s.showChooseApp = false
        #expect(try JSONDecoder().decode(RCSettings.self, from: JSONEncoder().encode(s)).showChooseApp == false)
        #expect(try JSONDecoder().decode(RCSettings.self, from: Data("{}".utf8)).showChooseApp)
    }

    @Test func settingsRoundTrip() throws {
        var s = on()
        s.rules[.newFolder]!.on = false
        s.rules[.copyPath]!.fileTypes = ["py"]
        let id = s.addApp(name: "Warp", path: "/Applications/Warp.app")
        s.update("app:" + id) { $0.fileTypes = ["sh"] }
        s.order.reverse()
        s.hiddenFileTypes = [.rtf]
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(RCSettings.self, from: data) == s)
    }

    @Test func settingsMissingOrUnknownKeysFallBackToDefaults() throws {
        let json = #"{"enabled":true,"order":["copyName","formatDisk","app:gone"],"rules":{"copyName":{"on":false}}}"#
        let s = try JSONDecoder().decode(RCSettings.self, from: Data(json.utf8))
        #expect(s.enabled)
        #expect(s.order == ["copyName", "newFile", "newFolder", "cut", "paste", "copyPath", "hiddenFiles"], "unknown dropped, missing appended")
        #expect(s.rules[.copyName]!.on == false)
        #expect(s.rules[.copyName]!.places == RCAction.copyName.allowedPlaces, "missing places = default")
        #expect(s.rules[.newFile] == RCActionRule.default(for: .newFile))
        #expect(s.apps.isEmpty)
    }

    @Test func uniqueURLSkipsTakenNames() {
        let dir = URL(fileURLWithPath: "/tmp/x")
        let taken: Set<String> = ["untitled.txt", "untitled 2.txt", "untitled folder"]
        let exists = { (u: URL) in taken.contains(u.lastPathComponent) }
        #expect(rcUniqueURL(in: dir, base: "untitled", ext: "txt", exists: exists).lastPathComponent == "untitled 3.txt")
        #expect(rcUniqueURL(in: dir, base: "untitled", ext: "md", exists: exists).lastPathComponent == "untitled.md")
        #expect(rcUniqueURL(in: dir, base: "untitled folder", ext: nil, exists: exists).lastPathComponent == "untitled folder 2")
    }

    @Test func requestRoundTripsUnicodePaths() throws {
        let r = RCRequest(action: .newFile, target: "/Volumes/New Volume/naïve 📁", items: ["/Volumes/New Volume/naïve 📁/a:b.txt"], option: "md")
        let s = try #require(r.encoded())
        #expect(RCRequest.decode(s) == r)
    }

    @Test func requestOverLimitIsRejected() {
        let many = (0..<1001).map { "/tmp/\($0)" }
        #expect(RCRequest(action: .copyPath, target: "/tmp", items: many, option: nil).encoded() == nil)
        #expect(RCRequest(action: .copyPath, target: "/tmp", items: Array(many.prefix(1000)), option: nil).encoded() != nil)
    }

    @Test func badRequestDecodesToNil() {
        #expect(RCRequest.decode("not json") == nil)
        #expect(RCRequest.decode(#"{"action":"format-disk","target":"/","items":[]}"#) == nil)
    }

    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("rc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func moveNeverOverwrites() throws {
        let a = try tempDir(), b = try tempDir()
        try Data("moving".utf8).write(to: a.appendingPathComponent("x.txt"))
        try Data("stays".utf8).write(to: b.appendingPathComponent("x.txt"))
        let r = rcMove([a.appendingPathComponent("x.txt")], into: b)
        #expect(r.failed.isEmpty)
        #expect(r.moved.map(\.lastPathComponent) == ["x 2.txt"])
        #expect(try String(contentsOf: b.appendingPathComponent("x.txt"), encoding: .utf8) == "stays")
        #expect(try String(contentsOf: b.appendingPathComponent("x 2.txt"), encoding: .utf8) == "moving")
        #expect(!FileManager.default.fileExists(atPath: a.appendingPathComponent("x.txt").path))
    }

    @Test func packagesKeepTheirExtensionWhenTheNameIsTaken() throws {
        let d = try tempDir(), fm = FileManager.default
        for name in ["Notes.app", "v1.2"] { for sub in ["a", "b"] {
            try fm.createDirectory(at: d.appendingPathComponent("\(sub)/\(name)"), withIntermediateDirectories: true)
        } }
        let a = d.appendingPathComponent("a")
        let r = rcMove([a.appendingPathComponent("Notes.app"), a.appendingPathComponent("v1.2")], into: d.appendingPathComponent("b"))
        #expect(r.moved.map(\.lastPathComponent) == ["Notes 2.app", "v1.2 2"], "an app keeps .app; a plain folder has no extension")
    }

    @Test func moveIntoSameFolderLeavesItAlone() throws {
        let a = try tempDir()
        let f = a.appendingPathComponent("x.txt")
        try Data().write(to: f)
        let r = rcMove([f], into: a)
        #expect(r.moved.map(\.path) == [f.path] && r.failed.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: a.path) == ["x.txt"], "no copy made")
    }

    @Test func folderCannotMoveIntoItself() throws {
        let a = try tempDir()
        let sub = a.appendingPathComponent("sub/inner", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let r = rcMove([a.appendingPathComponent("sub")], into: sub)
        #expect(r.moved.isEmpty && r.failed.count == 1)
        #expect(FileManager.default.fileExists(atPath: sub.path))
    }

    @Test func moveReportsMissingAndKeepsGoing() throws {
        let a = try tempDir(), b = try tempDir()
        try Data().write(to: a.appendingPathComponent("ok.txt"))
        let r = rcMove([a.appendingPathComponent("gone.txt"), a.appendingPathComponent("ok.txt")], into: b)
        #expect(r.failed.count == 1)
        #expect(r.moved.map(\.lastPathComponent) == ["ok.txt"])
    }

    @Test func moveIntoMissingFolderFailsAll() throws {
        let a = try tempDir()
        try Data().write(to: a.appendingPathComponent("ok.txt"))
        let r = rcMove([a.appendingPathComponent("ok.txt")], into: a.appendingPathComponent("nope"))
        #expect(r.moved.isEmpty && r.failed.count == 1)
        #expect(FileManager.default.fileExists(atPath: a.appendingPathComponent("ok.txt").path))
    }

    @Test func extensionsAreCheckedBeforeUse() {
        #expect(rcValidExtension(" .YAML ") == "yaml")
        #expect(rcValidExtension("tar.gz") == nil, "one extension only")
        #expect(rcValidExtension("../x") == nil)
        #expect(rcValidExtension("") == nil)
        #expect(rcValidExtension("a b") == nil)
        #expect(rcValidExtension(String(repeating: "x", count: 17)) == nil)
    }

    @Test func customNewFileTypesAddAndRemove() {
        var s = on()
        let yaml = s.addCustomType("yaml"), json = s.addCustomType(".JSON"), again = s.addCustomType("yaml")
        let bad = s.addCustomType("../x"), builtIn = s.addCustomType("md")
        #expect(yaml && json && !again && !bad && !builtIn)
        #expect(s.customFileTypes == ["yaml", "json"])
        s.removeCustomType("yaml")
        #expect(s.customFileTypes == ["json"])
    }

    @Test func customTypesRoundTripAndBadOnesDropped() throws {
        var s = on()
        _ = s.addCustomType("csv")
        #expect(try JSONDecoder().decode(RCSettings.self, from: JSONEncoder().encode(s)) == s)
        let json = #"{"enabled":true,"customFileTypes":["toml","../evil",""]}"#
        #expect(try JSONDecoder().decode(RCSettings.self, from: Data(json.utf8)).customFileTypes == ["toml"])
    }

    @Test func createMakesCustomTypeFile() throws {
        let d = try tempDir()
        let url = try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: "ext:yaml"))
        #expect(url.lastPathComponent == "untitled.yaml")
        #expect(try Data(contentsOf: url).isEmpty)
        #expect(throws: RCError.self) { try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: "ext:../x")) }
    }

    // MARK: Cut badges

    @Test func cutMessageCarriesCountAndPaths() {
        let items = (0..<600).map { URL(fileURLWithPath: "/tmp/f \($0) é.txt") }
        let cut = rcCutDecode(rcCutMessage(items))
        #expect(cut.count == 600)
        #expect(cut.paths.count == 500, "badges for the first 500; the count stays exact")
        #expect(cut.paths.first == "/tmp/f 0 é.txt")
        #expect(rcCutDecode(rcCutMessage([])) == RCCut(count: 0, paths: []))
    }

    @Test func cutMessageToleratesOldAndBadInput() {
        #expect(rcCutDecode("3") == RCCut(count: 3, paths: []))
        #expect(rcCutDecode("garbage") == RCCut(count: 0, paths: []))
        #expect(rcCutDecode(nil) == RCCut(count: 0, paths: []))
    }

    // MARK: Show Hidden Files

    @Test func showHiddenFilesIsOnEmptySpaceByDefault() {
        let s = on()
        #expect(RCAction.builtIns.contains(.hiddenFiles))
        #expect(s.items(at: .empty).map(\.id).contains("hiddenFiles"))
        #expect(!s.items(at: .folder).map(\.id).contains("hiddenFiles"), "off on folders until the user adds it")
        #expect(!s.items(at: .file).map(\.id).contains("hiddenFiles"))
        #expect(RCAction.hiddenFiles.allowedPlaces == [.empty, .folder])
    }

    @Test func olderSettingsGainShowHiddenFiles() throws {
        let old = #"{"enabled":true,"order":["newFile","copyPath"]}"#
        let s = try JSONDecoder().decode(RCSettings.self, from: Data(old.utf8))
        #expect(s.order.contains("hiddenFiles"))
        #expect(s.rule("hiddenFiles")?.places == [.empty])
    }

    @Test func hiddenFilesTitleFollowsFinder() {
        #expect(rcHiddenFilesTitle(showing: false) == "Show Hidden Files")
        #expect(rcHiddenFilesTitle(showing: true) == "Hide Hidden Files")
    }

    // MARK: Final review fixes

    @Test func requestsIntoSystemOrLibraryFoldersAreRefused() {
        let home = "/Users/me"
        let ok = RCRequest(action: .paste, target: "/Users/me/Documents", items: [], option: nil)
        #expect(rcRequestAllowed(ok, home: home))
        for bad in ["/Users/me/Library/LaunchAgents", "/Users/me/Documents/../Library/LaunchAgents", "/Library/LaunchDaemons", "/System/Library", "/usr/local/bin", "/private/etc"] {
            #expect(!rcRequestAllowed(RCRequest(action: .paste, target: bad, items: [], option: nil), home: home), "\(bad)")
        }
        let fromContainer = RCRequest(action: .cut, target: "/Users/me", items: ["/Users/me/Library/Containers/x/Data/evil.plist"], option: nil)
        #expect(!rcRequestAllowed(fromContainer, home: home), "items are checked too")
    }

    @Test func cloudFoldersInLibraryAreAllowed() {
        let lib = "/Users/me/Library"
        let allowed = { (p: String) in rcRequestAllowed(RCRequest(action: .newFile, target: p, items: [], option: "txt"), home: "/Users/me") }
        for ok in ["/Mobile Documents/com~apple~CloudDocs", "/Mobile Documents/com~apple~Preview/Documents/x", "/CloudStorage/Dropbox/x"] {
            #expect(allowed(lib + ok), "\(ok)")
        }
        for bad in ["", "/Mobile Documents", "/CloudStorage", "/Mobile Documents Evil/x", "/Mobile Documents/../LaunchAgents", "/CloudStorage/../Containers/x"] {
            #expect(!allowed(lib + bad), "\(bad)")
        }
    }

    @Test func cloudFolderComesFromAnItemInIt() {
        let root = "/Users/me/Library/Mobile Documents/", drive = root + "com~apple~CloudDocs"
        let folder = { (p: String) in rcCloudFolder(ofItem: p, home: "/Users/me") }
        #expect(folder(drive + "/Work") == drive)
        #expect(folder(drive + "/Work/a.txt") == drive + "/Work")
        #expect(folder(root + "com~apple~TextEdit/Documents") == drive)  // an app's folder, shown at the top
        #expect(folder(root + "com~apple~TextEdit/Documents/a.rtf") == root + "com~apple~TextEdit/Documents")
        #expect(folder("/Users/me/Documents/a.txt") == nil)
        #expect(folder("/Users/me/Library/Mobile Documents Evil/x") == nil)
    }

    /// The app would lose its files if its iCloud folder moved away.
    @Test func appFoldersInICloudCannotBeCut() {
        let root = "/Users/me/Library/Mobile Documents/"
        let cut = { (p: String) in rcRequestAllowed(RCRequest(action: .cut, target: root + "com~apple~CloudDocs", items: [p], option: nil), home: "/Users/me") }
        #expect(!cut(root + "com~apple~TextEdit/Documents"))
        #expect(!cut(root + "com~apple~TextEdit"))
        #expect(!cut(root + "com~apple~CloudDocs"))
        #expect(cut(root + "com~apple~TextEdit/Documents/a.rtf"))
        #expect(cut(root + "com~apple~CloudDocs/Documents"))
    }

    /// ⌘X in Finder never asks rcRequestAllowed, so the move itself must refuse them too.
    @Test func appFoldersInICloudCannotBeMoved() throws {
        let home = try tempDir().resolvingSymlinksInPath(), to = try tempDir()
        let docs = home.appendingPathComponent("Library/Mobile Documents/com~apple~TextEdit/Documents")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try Data().write(to: docs.appendingPathComponent("a.rtf"))
        #expect(rcMove([docs], into: to, home: home.path).failed.count == 1)
        #expect(FileManager.default.fileExists(atPath: docs.path))
        #expect(rcMove([docs.appendingPathComponent("a.rtf")], into: to, home: home.path).moved.count == 1, "files in it still move")
    }

    @MainActor @Test func menuItemsCallTheirTarget() {
        final class Handler: NSObject, RCMenuHandler {
            func newFile(_ s: AnyObject?) {}; func newFolder(_ s: AnyObject?) {}; func copyPath(_ s: AnyObject?) {}
            func copyName(_ s: AnyObject?) {}; func cut(_ s: AnyObject?) {}; func paste(_ s: AnyObject?) {}
            func hiddenFiles(_ s: AnyObject?) {}; func openIn(_ s: AnyObject?) {}; func chooseApp(_ s: AnyObject?) {}
        }
        var s = RCSettings.default
        s.enabled = true
        s.addCustomType("yml")
        let h = Handler()
        func all(_ m: NSMenu?) -> [NSMenuItem] { (m?.items ?? []).flatMap { [$0] + all($0.submenu) } }
        let items = all(rcBuildMenu(s, selected: [], cutCount: 2, showingHidden: true, openCheck: RCOpenCheck(), target: h))
        #expect(items.filter { $0.action != nil && $0.submenu == nil }.allSatisfy { $0.target === h })
        #expect(items.contains { $0.title == "Paste 2 Items Here" } && items.contains { $0.title == "Hide Hidden Files" })
        #expect(!items.contains { $0.title == "Cut" })
        let yml = items.first { $0.title == "YML File (.yml)" }
        #expect(yml.flatMap { rcNewFileOption(tag: $0.tag, s) } == "ext:yml")
        #expect(rcNewFileOption(tag: 999, s) == nil)
    }

    @Test func requestThroughSymlinkIntoLibraryIsRefused() throws {
        let d = try tempDir()
        let lib = d.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: lib, withIntermediateDirectories: true)
        let link = d.appendingPathComponent("innocent")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: lib)
        let req = RCRequest(action: .paste, target: link.path, items: [], option: nil)
        #expect(!rcRequestAllowed(req, home: d.resolvingSymlinksInPath().path))
    }

    @Test func terminalsOnlyGetFolders() {
        var s = on()
        let id = s.addApp(name: "Terminal", path: "/System/Applications/Utilities/Terminal.app")
        let req = RCRequest(action: .openIn, target: "/Users/me", items: ["/Users/me/Downloads/evil.command", "/Users/me/proj"], option: id)
        let isFolder = { (p: String) in p == "/Users/me/proj" }
        let plan = rcOpenPlan(req, s, isTerminal: { _ in true }, isFolder: isFolder)
        #expect(plan?.urls.map(\.path) == ["/Users/me/Downloads", "/Users/me/proj"], "a file becomes its folder; no duplicates")
        let editor = rcOpenPlan(req, s, isTerminal: { _ in false }, isFolder: isFolder)
        #expect(editor?.urls.map(\.lastPathComponent) == ["evil.command", "proj"])
    }

    @Test func createRefusesInsideAppBundles() throws {
        let d = try tempDir()
        let app = d.appendingPathComponent("Foo.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        #expect(throws: RCError.self) { try rcCreate(RCRequest(action: .newFolder, target: app.path, items: [], option: nil)) }
        try Data().write(to: d.appendingPathComponent("x.txt"))
        let r = rcMove([d.appendingPathComponent("x.txt")], into: app)
        #expect(r.moved.isEmpty && r.failed.count == 1)
    }

    @Test func movingASymlinkMovesTheLinkItself() throws {
        let d = try tempDir()
        let code = d.appendingPathComponent("Code"), proj = code.appendingPathComponent("proj")
        let desk = d.appendingPathComponent("Desktop")
        for u in [proj, desk] { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        let link = desk.appendingPathComponent("proj")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: proj)
        let r = rcMove([link], into: code)
        #expect(r.failed.isEmpty)
        #expect(r.moved.map(\.lastPathComponent) == ["proj 2"], "the link moved, next to its target")
        #expect(!FileManager.default.fileExists(atPath: link.path))
        let dangling = desk.appendingPathComponent("gone")
        try FileManager.default.createSymbolicLink(atPath: dangling.path, withDestinationPath: "/nonexistent/x")
        #expect(rcMove([dangling], into: code).failed.isEmpty, "a dangling link still moves")
    }

    @Test func filesWithoutExtensionDontHideApps() {
        let preview = RCApp(id: "p", name: "Preview", path: "/System/Applications/Preview.app", rule: .default(for: .openIn), pinned: false)
        #expect(RCOpenCheck().canOpen(preview, kinds: [""]), "Makefile, .gitignore: can't tell, so show")
    }

    @Test func oneBadAppEntryKeepsTheOthers() throws {
        let json = #"{"apps":[{"id":"bad","name":"X"},{"id":"ok","name":"Code","path":"/A/Code.app","rule":{"on":true,"places":["folder","someNewPlace"],"fileTypes":[]}}]}"#
        let s = try JSONDecoder().decode(RCSettings.self, from: Data(json.utf8))
        #expect(s.apps.map(\.id) == ["ok"])
        #expect(s.apps.first?.rule.places == [.folder])
    }

    @Test func createMakesUniqueFile() throws {
        let d = try tempDir()
        let old = d.appendingPathComponent("untitled.txt")
        try Data("keep me".utf8).write(to: old)
        let url = try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: "txt"))
        #expect(url.lastPathComponent == "untitled 2.txt")
        #expect(try Data(contentsOf: url).isEmpty)
        #expect(try String(contentsOf: old, encoding: .utf8) == "keep me", "existing file untouched")
    }

    @Test func createMakesFolder() throws {
        let d = try tempDir()
        let url = try rcCreate(RCRequest(action: .newFolder, target: d.path, items: [], option: nil))
        var isDir: ObjCBool = false
        #expect(url.lastPathComponent == "untitled folder")
        #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue)
    }

    @Test func createFailsOnMissingTarget() throws {
        let d = try tempDir().appendingPathComponent("gone")
        #expect(throws: (any Error).self) { try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: "md")) }
        #expect(!FileManager.default.fileExists(atPath: d.path))
    }

    @Test func createFailsOnReadOnlyFolder() throws {
        let d = try tempDir()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: d.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path) }
        #expect(throws: (any Error).self) { try rcCreate(RCRequest(action: .newFolder, target: d.path, items: [], option: nil)) }
    }

    @Test func createRejectsUnknownFileType() throws {
        let d = try tempDir()
        #expect(throws: (any Error).self) { try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: "../../evil")) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: d.path).isEmpty)
    }

    @Test func fileTypeGroupsCoverEveryTypeOnce() {
        let grouped = RCFileGroup.allCases.flatMap(\.types)
        #expect(grouped.count == RCFileType.allCases.count)
        #expect(Set(grouped) == Set(RCFileType.allCases))
        #expect(RCFileGroup.text.types == [.txt, .rtf, .md])
        #expect(RCFileGroup.code.types == [.html, .css, .js, .py, .swift, .sh])
    }

    @Test func createRichTextIsValidRTF() throws {
        let d = try tempDir()
        let url = try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: "rtf"))
        #expect(url.lastPathComponent == "untitled.rtf")
        #expect(try String(contentsOf: url, encoding: .ascii).hasPrefix(#"{\rtf1"#), "TextEdit opens it")
    }

    @Test func createCodeFilesAreEmpty() throws {
        let d = try tempDir()
        for t in [RCFileType.css, .js] {
            let url = try rcCreate(RCRequest(action: .newFile, target: d.path, items: [], option: t.rawValue))
            #expect(url.pathExtension == t.rawValue)
            #expect(try Data(contentsOf: url).isEmpty)
        }
    }

    @Test func pluginkitState() {
        #expect(rcPluginkitIsOn("+    io.github.usmannoor90.Tapwise.FinderExtension(2.0.2)\n") == true)
        #expect(rcPluginkitIsOn("-    io.github.usmannoor90.Tapwise.FinderExtension(2.0.2)\n") == false)
        #expect(rcPluginkitIsOn("     io.github.usmannoor90.Tapwise.FinderExtension(2.0.2)\n") == false, "registered, never switched")
        #expect(rcPluginkitIsOn("  (no matches)\n") == nil, "not registered at all")
    }

    @Test func windowsPath() {
        #expect(rcWindowsPath("/Users/me/a b/c.txt") == #"\Users\me\a b\c.txt"#)
        #expect(rcWindowsPath("/Volumes/New Volume/x") == #"New Volume:\x"#)
        #expect(rcWindowsPath("/Volumes/USB") == #"USB:\"#)
    }
}

/// Any local program can post a request, and any app can listen to the ones the
/// extension sends. So the secret never travels: each request carries a signature
/// made with it, a time and a one-time value, and a copied request can't be reused.
struct RCSignTests {
    let secret = String(repeating: "a1", count: 32)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let req = RCRequest(action: .cut, target: "/Users/me", items: ["/Users/me/naïve 📁/a.txt"], option: nil)

    /// Signs, then sends it through JSON like the real broadcast.
    func sent(_ r: RCRequest, secret: String? = nil, at t: Date? = nil, nonce: String = "n1") throws -> RCRequest {
        let signed = rcSign(r, secret: secret ?? self.secret, now: t ?? now, nonce: nonce)
        #expect(signed.token != secret ?? self.secret, "the secret itself is never sent")
        let json = try #require(signed.encoded())
        return try #require(RCRequest.decode(json))
    }

    @Test func aSignedRequestIsAccepted() throws {
        #expect(RCVerifier(secret: secret).accept(try sent(req), now: now))
    }

    @Test func changedOrForeignRequestsAreRefused() throws {
        let v = RCVerifier(secret: secret)
        var changed = try sent(req)
        changed.target = "/Volumes/USB"
        #expect(!v.accept(changed, now: now), "a copied signature on another request")
        #expect(!v.accept(try sent(req, secret: String(repeating: "b2", count: 32), nonce: "n2"), now: now), "wrong secret")
        #expect(!v.accept(req, now: now), "not signed at all")
    }

    @Test func aCopiedRequestCanNotBeReplayed() throws {
        let v = RCVerifier(secret: secret)
        let r = try sent(req)
        #expect(v.accept(r, now: now))
        #expect(!v.accept(r, now: now.addingTimeInterval(1)), "same one-time value again")
    }

    @Test func oldRequestsAreRefused() throws {
        let v = RCVerifier(secret: secret)
        #expect(!v.accept(try sent(req, at: now.addingTimeInterval(-30)), now: now), "sent 30 s ago")
        #expect(!v.accept(try sent(req, at: now.addingTimeInterval(30), nonce: "n2"), now: now), "from the future")
        #expect(v.accept(try sent(req, at: now.addingTimeInterval(-3), nonce: "n3"), now: now), "a slow start is fine")
    }

    @Test func noSecretOnFileRefusesEverything() throws {
        #expect(!RCVerifier(secret: nil).accept(try sent(req), now: now))
        #expect(!RCVerifier(secret: "").accept(rcSign(req, secret: "", now: now, nonce: "x"), now: now))
    }
}

/// The cut broadcast reaches every app: it says how many, never which files.
struct RCCutBroadcastTests {
    @Test func onlyTheCountIsBroadcast() {
        let items = [URL(fileURLWithPath: "/Users/me/Taxes 2026/return.pdf"), URL(fileURLWithPath: "/Users/me/b.txt")]
        let b = rcCutBroadcast(items)
        #expect(!b.contains("Taxes") && !b.contains("/"))
        #expect(rcCutDecode(b) == RCCut(count: 2, paths: []))
    }
}

/// Finder asks every running copy of the extension for its menu; only one may answer.
@Suite struct RCMenuClaimTests {
    @Test func secondCopyOnTheSameRightClickStaysQuiet() {
        #expect(!rcClaimMenu(last: "100.0 11", now: 100.05, pid: 22))
    }
    @Test func firstClaimAndLaterRightClicksAnswer() {
        #expect(rcClaimMenu(last: nil, now: 100, pid: 22))
        #expect(rcClaimMenu(last: "100.0 11", now: 101.5, pid: 22))  // next right-click, any copy
        #expect(rcClaimMenu(last: "100.0 22", now: 100.05, pid: 22))  // asked again itself
    }
    @Test func unreadableClaimDoesNotHideTheMenu() {
        #expect(rcClaimMenu(last: "garbage", now: 100, pid: 22))
    }
}
