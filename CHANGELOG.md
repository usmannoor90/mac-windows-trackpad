# Changelog

All notable changes. Each version's section becomes its GitHub release notes
(see [RELEASING.md](RELEASING.md)). Versions follow [semver](https://semver.org).

## [2.12.1] - 2026-12-19
### Fixed
- In iCloud Drive, the file or folder you right-click is now highlighted, so you can see what TouchSnap's menu will act on.
- An app's own iCloud Drive folder (like TextEdit) cut with ⌘X is no longer moved by Paste Here, so the app keeps its files.
- Quitting or updating TouchSnap now waits for a Paste Here move to finish, so it can't leave half a file on another drive.
- Delete (go back) and Show Hidden Files press the right keys on Dvorak and other layouts. On keyboards where [ needs Option, such as German, Delete in Finder is left alone.
- ⌘X cuts files again on the "Dvorak – QWERTY ⌘" keyboard, where it opened Get Info instead.
- The pill says that ⌘V only copies when ⌘X and ⌘V are off or TouchSnap is paused, stays up for a new cut when an earlier Paste Here finishes, and stays hidden when you turned it off.
- With TouchSnap's right-click menu off, it no longer touches right-clicks in iCloud Drive.

## [2.12.0] - 2026-12-19
### Added
- The right-click menu now works in iCloud Drive. macOS leaves TouchSnap's items out there, so TouchSnap shows its own menu with the same items, and "Finder Menu…" at the end opens Finder's. Hold ⌥ to go straight to Finder's menu.

### Fixed
- The right-click menu no longer disappears from Finder after an update. TouchSnap stopped its own new Finder extension, and Finder didn't start it again.
- A long drag no longer drops early if you scroll or move the cursor with a mouse while no finger is on the trackpad.
- The choices under Customize are never greyed out. "Ignore taps while typing" also affects two-finger right-clicks, but couldn't be changed with Tap to click off.
- After right-click Paste Here, the pill no longer says ⌘Z undoes the move. Finder can only undo a move made with ⌘V.
- Right-click Paste Here keeps an app's or package's extension when the name is taken: "Notes 2.app", not "Notes.app 2".
- The double-click speed switch now says that turning it off keeps the 0.5 s, and the README says where the right-click menu may not show (Dropbox and other synced folders).

## [2.11.0] - 2026-12-19
### Added
- Long drags: hold fn while you tap-tap-drag and lifting your finger no longer drops the item. Put your finger back down to carry on, and let go of fn to drop. Pick another key or turn it off on the Dragging page.
- Choices on the Tapping and Dragging pages: double-tap speed, how long taps are ignored after typing, and how quickly a drag must follow the tap.
- Reset to Defaults on the General page puts every switch and choice back. Start at Login and your right-click menu stay as they are.

## [2.10.0] - 2026-12-18
### Changed
- New app icon: a hand tapping a trackpad, in TouchSnap green.
- The website shows the icon in 3D beside the headline: drag to turn it, click to tap. When left alone it shows a tap, a double tap and a tap-tap-drag.

### Fixed
- Right-click New File, New Folder and Paste Here in a system folder (such as /tmp) now say why nothing happened, instead of doing nothing.
- The Homebrew command on the website works again: it now trusts the tap before installing, as newer Homebrew requires.
- Links to the website now show a large preview picture when shared.
- The website's drag demo starts playing again by itself 3 seconds after you stop using it.
- The website and README say exactly when TouchSnap goes online (only when you check for updates), which macOS setting delays taps, and why macOS warns you on first open.

## [2.9.2] - 2026-12-18
### Fixed
- The small cut pill no longer shows over full-screen apps, such as a video.
- A frozen app under the cursor no longer stops a tap on a selection from holding it, for up to 6 seconds.

## [2.9.1] - 2026-12-18

### Changed
- While files are cut, the pill stays on screen in every app, small, as a reminder; in Finder it opens full size.
- Website and README: new full-resolution recordings cropped to the action, fresh Retina screenshots of every settings page (Try It added), and new README GIFs.

### Fixed
- The cut pill shows on the desktop you're on. Before, it could stay on the desktop where you cut the files.

## [2.9.0] - 2026-12-18

### Added
- The cut pill grows out of the notch and shrinks back into it on a spring, like the Dynamic Island, and can be made small, showing just how many items are cut, so it hides less of the window below. Click it to open it again. A new setting, **Open the pill full size**, picks how it starts (full size by default).

## [2.8.8] - 2026-12-18

### Changed
- The website shows each feature as a live demo, with new Retina recordings of taps, Cut & Paste and the right-click menu.

### Fixed
- New File, New Folder and Paste on the Desktop no longer open a Finder window of the Desktop folder.
- ⌘X, ⌘V and Esc work on the Desktop too: the pill drops from the notch and files move like in Finder windows.
- Tap-tap-drag on a selection moves all of it: several files on the Desktop, rows in lists like Mail and Notes, and selected text. Before, the first tap kept only the item under your finger.

## [2.8.7] - 2026-12-18

### Changed
- TouchSnap uses about half as much CPU when idle: the menu-bar icon is redrawn only when it changes, not every 2 seconds.

## [2.8.6] - 2026-12-18

### Changed
- Get Started and General are now one page, **General**, at the top of the sidebar: the setup steps, whether TouchSnap is working, Pause and Start at Login. While setup isn't finished its steps come first.

### Fixed
- Cut a file with ⌘X, then copy another with ⌘C and paste it right away: ⌘V now copies, as it should. Before, a quick ⌘V could still move instead, so no copy was made.

## [2.8.5] - 2026-12-18

### Fixed
- Tap-tap-drag now draws in screen-selection tools, like the macOS screenshot tool (⌘⇧5), screen recorders and Claude's area selection. Before, they only saw the first tap. Taps everywhere else stay instant.

## [2.8.4] - 2026-12-17

### Changed
- Right-Click Menu page: the button that opens System Settings is now called “Turn On in System Settings…”, and the page says the menu also works in upload and save windows. The README and website are updated to match.

## [2.8.3] - 2026-12-17

### Added
- The right-click menu now works in other apps’ upload and save windows, such as a browser’s “Choose file” window: New File, New Folder, Show Hidden Files, Open in, Copy Path and Cut and Paste. New items appear right in that window, without opening Finder.

## [2.8.2] - 2026-12-17

### Added
- A **Support TouchSnap ☕** button on About & Help, and links on the README, website and GitHub page, to [Patreon](https://www.patreon.com/TouchSnap). TouchSnap stays free; nothing is locked.

### Fixed
- Finder no longer shows TouchSnap’s right-click items twice. And after you used a browser’s upload window, Finder could show none of them; it now always does.
- TouchSnap’s items no longer appear in other apps’ upload and save windows, where they did nothing. Press ⌘⇧. there to show hidden files.

## [2.8.1] - 2026-12-17

### Changed
- Check for Updates moved from the General page to About & Help, next to the version number.

### Fixed
- A palm resting on or brushing the trackpad no longer clicks, right-clicks or starts a drag. TouchSnap now ignores touches as large as a palm, and the faint edge of one, using sizes measured on a MacBook trackpad. Fingertip taps, light or firm, click as before.
- If TouchSnap is force-quit (for example with `killall`) in the middle of a tap-drag, it lets go of the mouse button first, so the button never stays held down.

## [2.8.0] - 2026-12-17

### Changed
- LiftDrop is now **TouchSnap**. Another Mac trackpad project already used the LiftDrop name. Check for Updates moves you over by itself: the app renames itself to TouchSnap.app and keeps your settings, permission and Start at Login. The GitHub repo, website and Homebrew cask are now `touchsnap`. GitHub links redirect; the website moved to usmannoor90.github.io/touchsnap.
- The window has one job per page, under three headings: Trackpad (Tapping, Dragging, Right-Click, Try It), Finder (Keys, Cut & Paste, Right-Click Menu) and TouchSnap (General, About & Help). Every page starts with what it's for and a short "How to use it".
- New **Get Started** page: the setup steps as a checklist, each with a button that opens the right place in System Settings. The sidebar counts the steps left, so a missing permission shows from every page; the orange banner is gone.
- The website and README follow the same groups, with how-to steps for each feature and new screenshots.

## [2.7.0] - 2026-12-17

### Changed
- On macOS 27.3 and later, the setup step, menu and README call the permission by its new name, System & App Protection Override. That release renamed it, and the list now called Accessibility only takes screen readers and similar tools, where LiftDrop can't be added. The Open Settings button already went to the right place.
- The LiftDrop window has three pages instead of six: Trackpad (gestures, double-click speed and the Try It board), Finder (Return and Delete, cut and paste, the right-click menu) and LiftDrop (status, Start at Login, updates, Diagnostics). It reopens on the page you used last.
- Anything macOS needs from you shows at the top of every page, with a button that fixes it.
- The window works with VoiceOver and the keyboard, and the gesture demos hold still when Reduce Motion is on.

### Docs
- README troubleshooting: to fix Start at Login after the Tapwise rename, switch it off and on first; the Tapwise.app shortcut is only the fallback.

## [2.6.2] - 2026-12-17

### Fixed
- LiftDrop no longer treats the /Applications/Tapwise.app shortcut (the README's fix for Start at Login after the rename from Tapwise) as an old copy. Before, starting LiftDrop moved the shortcut to the Trash and switched off the Finder right-click menu. If that happened to you, update, open LiftDrop, then make the shortcut again.

### Tests
- The Finder-keys speed test allows 50 ms instead of 5, so a busy GitHub runner no longer fails it.

### Docs
- README troubleshooting: Start at Login doesn't work if you turned it on before the rename from Tapwise, and the one-line fix.
- RELEASING.md no longer says releases are ad-hoc signed and need Accessibility re-allowed: every release uses the same certificate, so the permission stays.

## [2.6.1] - 2026-12-17

### Security
- The Finder menu's requests no longer carry the secret itself, which any app could listen for and copy. Each request is now signed with it and works once, within 10 seconds, so a copied request is useless.
- When you cut files, other apps no longer hear their names: the broadcast says only how many, and the Finder extension reads which ones from a file only it can open.

### Fixed
- After an update, the old Finder extension is restarted, so the right-click menu keeps working without restarting Finder.

## [2.6.0] - 2026-12-17

### Fixed
- ⌘X in Finder with nothing selected no longer marks files you copied earlier as cut, so ⌘V can't move them by surprise. LiftDrop now waits for Finder's own copy, up to a second.
- Quitting LiftDrop while it was reconnecting to the trackpad could crash it.
- When Finder keys turn themselves off because macOS found them slowing typing, the menu now says so, and Diagnostics too.
- Updates no longer leave their download behind in the temporary folder.
- On a Mac with only a Magic Mouse, LiftDrop looks for a trackpad every 5 seconds instead of every second.

### Security
- The Finder menu's requests now carry a secret only the Finder extension can read, so other apps (sandboxed App Store apps included) can no longer ask LiftDrop to move, create or open files. The first start of this version restarts the Finder extension once to pick it up.

### Docs
- Website: a trackpad playground (every gesture, felt as LiftDrop or as macOS, with a log and a waiting-time meter), a menu builder for the Finder demo, ⌘-click to cut several files, a What's new strip read from the latest release, clips that load only when on screen, and full keyboard use of every demo.
- Website colors: dark emerald, olive green and cream beige, in light and dark mode.
- README rewritten to be quick to read: short sections, each feature with its clip, install in three steps, and help, troubleshooting and FAQ in click-to-open sections. The full gesture table and the safeguards moved to DEVELOPERS.md.
- Website redesign: a big headline, the drag demo on a trackpad-like stage, Bricolage Grotesque and Instrument Sans type, Mac aluminium and graphite colors in light and dark.
- README and website: screen recordings of cut and paste and of the right-click menu, and screenshots of every page of the LiftDrop window.
- README: quick links, a Cut and paste section with pictures of the pill, and a Feedback link. Developer material moved to the new DEVELOPERS.md (layout, how the pieces talk, build, tuning, debugging, releasing).
- Website: the Finder demo now does ⌘X / ⌘V / Esc with the cut pill, and links to DEVELOPERS.md.

## [2.5.2] - 2026-12-16

### Fixed
- The right-click menu could show every item twice after an update, when macOS ran two copies of the Finder extension. Now only one copy answers.

## [2.5.1] - 2026-12-16

### Changed
- Cut a lot of files? Click "+N" in the cut pill to see every cut file in a scrolling list, each with an × to leave it where it is.

## [2.5.0] - 2026-12-16

### Changed
- The cut pill lists each cut file as its own card with a preview and an ×, so you can take one file out of the cut. More than four show as "+N".
- **Esc cancels the cut** while you're in a Finder window (it still ends a rename as usual).

## [2.4.1] - 2026-12-16

### Changed
- The cut pill shows previews of the cut files, appears only while Finder is in front, slides out of the notch, and turns into a green "Moved" check after you paste.

## [2.4.0] - 2026-12-16

### Added
- **⌘X and ⌘V move files in Finder.** ⌘X cuts the selection, ⌘V moves it into the folder you're in; Finder does the move, so ⌘Z undoes it. Renaming and searching keep normal text cut and paste. Works with any keyboard layout.
- Cut files show a **scissors badge** in Finder, and a **pill at the top of the screen** (under the notch) names what's waiting, with × to cancel.
- **Cut and Paste** section on the Right-Click page: switch the keys and the pill on or off, and see or cancel what's cut.

## [2.3.0] - 2026-12-16

### Added
- **Show Hidden Files** in the Finder right-click menu (on empty space by default): shows or hides hidden files instantly, like ⌘⇧. , and reads "Hide Hidden Files" while they're showing.
- Updates inside the app: About → Check for Updates shows what's new, then **Update and Restart** downloads the new version, installs it only if it is signed by LiftDrop, and relaunches. Settings and the Accessibility permission stay.

## [2.2.0] - 2026-12-16

### Changed
- Tapwise is now called **LiftDrop**. Your settings and the Accessibility permission carry over. The first time LiftDrop opens it quits the old Tapwise and moves Tapwise.app to the Trash. Homebrew: `brew uninstall --cask tapwise && brew install --cask usmannoor90/tap/liftdrop`.
- New website at https://usmannoor90.github.io/liftdrop/: try the drag delay, tap to click and the Finder right-click menu live on the page.

## [2.1.0] - 2026-12-16

### Added
- Right-click menu in Finder (Right-Click page): New File, New Folder, Cut and Paste Here, Copy Path, Copy Name and Open in any app, on every drive. Edit the menu in a sample Finder window. Off until you turn it on.
- Demo of real taps in the README and on the website.
- Install with Homebrew: `brew install --cask usmannoor90/tap/tapwise`.

## [2.0.2] - 2026-12-13

### Fixed
- macOS no longer asks you to allow Tapwise in Accessibility again after every
  update: releases are now signed with the same certificate each time. (One
  last time after installing this version: remove Tapwise with "-" and add it
  again.)
- The setup checklist explains what to do when Tapwise looks switched on in
  Accessibility but still doesn't work.

## [2.0.1] - 2026-12-13

### Changed
- The Tapwise window uses the native macOS grouped settings layout, so it
  takes on the system look, including Liquid Glass on macOS 26 and later, and
  follows light/dark mode and your accent color.
- Release builds are made with the macOS 26 SDK.

### Note
- macOS asks you to allow Tapwise in Accessibility again after updating:
  System Settings > Privacy & Security > Accessibility, remove Tapwise with
  "-", open Tapwise and allow it.

## [2.0.0] - 2026-12-13

First release of **Tapwise**, a native macOS menu-bar app.

### Added
- Instant tap to click, double/triple tap, tap-tap-drag that releases the
  moment you lift, two-finger tap to right-click, Windows-style Finder keys
  (Return opens, Delete goes back), and a raised double-click speed so
  double-taps open folders.
- Tapwise window: setup checklist that updates live, animated demo of each
  gesture next to its switch, a "Try It" chess board that shows what Tapwise
  understood, and diagnostics with a Copy button.
- Menu-bar menu with status and last gesture, one-click fixes for missing
  permission or conflicting macOS settings, quick switches, Pause, Start at
  Login.
- Safety: physical clicks never doubled, palm and scroll guards, phantom
  contacts ignored, Magic Mouse skipped, no stuck button, reconnects after
  wake, relaunches itself if macOS stops accepting its clicks.
- Universal (Apple silicon + Intel), about 13 MB of memory in the menu bar,
  macOS 13 or later. App icon, project website and FAQ.
