<p align="center"><img src="docs/brand/readme-banner-1280x400.png" width="840" alt="TouchSnap: Your trackpad, without the wait. The app icon: a hand tapping a cream trackpad on a green squircle"></p>

<h1 align="center">TouchSnap</h1>

<p align="center"><b>Your Mac trackpad, without the wait.</b><br>
Taps click the instant you lift. Drags drop the moment you let go.<br>
And Finder gets the right-click menu it always needed.</p>

<p align="center"><a href="https://github.com/usmannoor90/touchsnap/releases/latest/download/TouchSnap.zip"><b>Download for Mac</b></a> · free and open source · macOS 13 or later · <a href="https://usmannoor90.github.io/touchsnap/">Website</a> · <a href="https://www.patreon.com/TouchSnap">☕ Support on Patreon</a></p>

<p align="center"><img src="docs/tapwise-demo.gif" width="640" alt="TouchSnap's Try It board: taps, a double-click, triple-clicks and a tap-tap-drag of a chess knight that drops the moment the finger lifts"></p>

## What it does

- **Taps click instantly.** With “Use trackpad for dragging” on, macOS delays each tap to see if a drag is coming. TouchSnap doesn't.
- **Drags drop when you lift.** No more file, window or slider still stuck to the cursor. Hold fn for a long drag.
- **Two-finger tap right-clicks**, without misfiring after a scroll.
- **Cut and paste files in Finder** with ⌘X and ⌘V, on the Desktop too, with a pill under the notch that shows what’s cut.
- **A better Finder right-click menu:** New File, Copy Path, Open in VS Code or Terminal, and more. It also works in upload and save windows.

It's a tiny native menu-bar app (a 2 MB download). No Dock icon and no analytics: it only contacts GitHub when you check for updates. Formerly LiftDrop, and Tapwise before that.

## Install

**1. Get the app.** [Download TouchSnap.zip](https://github.com/usmannoor90/touchsnap/releases/latest/download/TouchSnap.zip), unzip it and drag **TouchSnap** into **Applications**. Or with [Homebrew](https://brew.sh):

```bash
brew tap usmannoor90/tap && brew trust --cask usmannoor90/tap/touchsnap && brew install --cask touchsnap
```

**2. Open it.** The first time, macOS warns you because TouchSnap isn't paid-signed by Apple. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

**3. Follow the setup steps.** TouchSnap's window opens on its **General** page, with a button for each step that ticks off by itself:
- allow TouchSnap in **Accessibility** (on macOS 27.3 and later it's called **System & App Protection Override**)
- turn **off** macOS **Tap to click**
- turn **off** macOS **Use trackpad for dragging**

Now tap something. It clicks instantly.

<details>
<summary><b>More install help</b></summary>

- **macOS 13 or 14:** right-click TouchSnap.app → **Open** → **Open** instead of Open Anyway.
- **Or in Terminal:** `xattr -dr com.apple.quarantine /Applications/TouchSnap.app`
- **Where the two macOS settings are:** Tap to click is in System Settings → Trackpad → Point & Click. Use trackpad for dragging is in System Settings → Accessibility → Pointer Control → Trackpad Options. Pressing the trackpad down still clicks as normal.
- **Start at Login:** switch it on in the TouchSnap window → **General**, or in the menu-bar menu.
</details>

<details>
<summary><b>Updating, and coming from LiftDrop or Tapwise</b></summary>

- **Update:** TouchSnap window → **About & Help** → **Check for Updates** → **Update and Restart**. Or `brew upgrade --cask touchsnap`.
- **Accessibility stays allowed** across updates since 2.0.2. Coming from 2.0.0 or 2.0.1, remove TouchSnap in Privacy & Security → Accessibility (System & App Protection Override on macOS 27.3 and later) with **−** and allow it again.
- **From LiftDrop:** Check for Updates as usual. The update renames the app to TouchSnap and keeps your settings, permission and Start at Login. With Homebrew, run `brew trust --cask usmannoor90/tap/touchsnap` once, then `brew upgrade --cask` moves you over.
- **From Tapwise:** just open TouchSnap. It keeps your settings and permission, quits Tapwise and moves it to the Trash.
</details>

## Trackpad

### Tapping
A light touch clicks right away, like a Windows touchpad.

1. Tap once with one finger to click.
2. Tap twice quickly in the same spot to open a folder; three times to select a line.
3. Hold ⌘, ⇧, ⌥ or ⌃ while tapping for ⌘-click, ⇧-click and so on.

A resting palm never clicks. Pressing the trackpad down, scrolling, pinching and swiping stay exactly as macOS does them.

### Dragging
Tap, then touch again and slide. It drops the moment you lift.

1. Tap once, then put your finger straight back down.
2. Slide to move the item; lift to drop it.
3. Just moving the cursor after a tap is safe: chess pieces, tabs and icons never get dragged by accident.

**Long drags:** hold **fn** and lift, and the item stays with the cursor. Put your finger back down to carry on, and let go of fn to drop. It also drops by itself after 30 seconds with no finger down. You can pick ⇧, ⌥ or ⌘ instead on the **Dragging** page, or turn it off.

It also draws in screen-selection tools, like screenshots and screen recording.

### Right-click
Tap with two fingers, anywhere. It doesn't misfire after a scroll.

### Try it
The **Try It** page in the TouchSnap window is a practice board that shows what TouchSnap understood from each touch.

## Finder

### Keys
**Return opens** the selected file or folder and **Delete goes back**, like Windows Explorer. Renaming, search and ⌘Delete work as normal. Delete does nothing on keyboards where `[` needs Option, such as German.

### Cut & Paste

<p align="center"><img src="docs/media/cut-paste.gif" width="640" alt="Recorded in Finder: three photos cut with ⌘X spring a pill out of the notch with a card for each, and ⌘V moves them; then cut again, × keeps one, and ⌘V moves the other two"></p>

1. Select files and press **⌘X** (or right-click → Cut). A pill springs out of the notch with a card for each file.
2. Open another folder and press **⌘V** (or right-click → Paste Here) to move them. After ⌘V, **⌘Z** undoes the move; after Paste Here it can’t.
3. Changed your mind? **×** on a card leaves that file where it is; **Esc** cancels the whole cut.

With more than four files, click **+N** to see them all. In other apps the pill stays small, as a reminder, on whichever desktop you’re on. If it covers something in Finder, its **⌃ arrow** makes it small, just the count; click it to open it again. To always start small, turn off **Open the pill full size** on the Cut & Paste page. While renaming or searching, ⌘X and ⌘V work on text as usual. Nothing is ever replaced without Finder asking first.

### Right-Click Menu

<p align="center"><img src="docs/media/right-click.gif" width="640" alt="Recorded in Finder: right-click on empty space, New File makes untitled.md; Open In on a file lists the apps that can open it; New Folder"></p>

Optional. Switch it on in the TouchSnap window → **Right-Click Menu**. You get:

- **New File ▸** text, Markdown, HTML, Python, Swift… or any type you add
- **New Folder**
- **Cut** and **Paste Here**
- **Copy Path** (hold ⌥ for a Windows path) and **Copy Name**
- **Show Hidden Files**
- **Open in** VS Code, Terminal, iTerm or any app, plus **Choose App…**

To set it up:
1. Click the folder, the file or the empty space in the sample window to see that menu.
2. Click an item for its options; **×** takes it off that menu.
3. Add your own apps; pinned ones show on the main menu, the rest under **Open in**.

Each app shows only on what it can open. Works in Finder windows on your Mac and external drives, in other apps’ upload and save windows, and on the Desktop on recent macOS.

## The TouchSnap window

Open it from the menu-bar icon → **Open TouchSnap…** Each page does one job, and starts with what it's for and how to use it.

<p align="center"><img src="docs/media/settings-general.png" width="400" alt="General page: status, Pause and Start at Login, and the three setup steps, each ticked off"> <img src="docs/media/settings-tapping.png" width="400" alt="Tapping page: how to use it, then a live demo and switch for each tap"><br>
<img src="docs/media/settings-cut-paste.png" width="400" alt="Cut and Paste page: three steps, then switches for ⌘X and ⌘V, the pill, and opening the pill full size"> <img src="docs/media/settings-right-click-menu.png" width="400" alt="Right-Click Menu page: a sample Finder window and the menu you build"></p>

| | Pages |
|---|---|
| | **General**: the setup steps (with a count in the sidebar until they're done), status, Pause, Start at Login and Reset to Defaults |
| Trackpad | **Tapping** · **Dragging** · **Right-Click** · **Try It** |
| Finder | **Keys** · **Cut & Paste** · **Right-Click Menu** |
| TouchSnap | **About & Help** (version, updates, Diagnostics for bug reports, Support TouchSnap) |

**Make it yours:** under **Customize**, **Tapping** has the double-tap speed and how long taps are ignored after typing; **Dragging** has the long-drag key and the time to start a drag. **General → Reset to Defaults** puts every switch and choice back, but leaves Start at Login and your right-click menu alone.

The window works with VoiceOver and the keyboard, and the demos hold still when Reduce Motion is on.

## Troubleshooting

<details><summary><b>Taps do nothing</b></summary>

Allow TouchSnap in System Settings → Privacy & Security → Accessibility. On macOS 27.3 and later that list is called **System & App Protection Override**: the one now named Accessibility is only for screen readers and the like, and TouchSnap can't be added there. If it's already on, remove it with **−** and allow it again.
</details>

<details><summary><b>Every tap is a double-click, or taps feel slow</b></summary>

macOS **Tap to click** or **Use trackpad for dragging** is still on. Turn both off.
</details>

<details><summary><b>Double-tapping a folder rarely opens it</b></summary>

Restart Finder once so it picks up the new double-click speed: `killall Finder`
</details>

<details><summary><b>A tap right after typing doesn't click</b></summary>

That's the palm guard. Taps within 0.3 s of a key press are ignored. Change or turn off **Ignore taps while typing** on the **Tapping** page.
</details>

<details><summary><b>Tap-drag only starts sometimes</b></summary>

Touch again quickly after the tap (within 0.14 s), a tap-*tap* rhythm. Or choose a longer **Time to start a drag** on the **Dragging** page. Or press the trackpad down and drag.
</details>

<details><summary><b>The right-click items don't show</b></summary>

TouchSnap must be in Applications. On its **Right-Click Menu** page, click **Turn On in System Settings…** and switch TouchSnap on under Finder. Already on? Switch the menu off and on again on TouchSnap's page: updates up to 2.11.0 could stop it. The menu works in Finder windows, in other apps’ upload and save windows, and on the Desktop on recent macOS.

In iCloud Drive, macOS leaves them out, so TouchSnap shows its own menu there with the same items; **Finder Menu…** at the end opens Finder's. If an empty folder there shows only Finder's menu, turn on Finder's **View → Show Path Bar**. Other synced folders (Dropbox, OneDrive, Google Drive) may not show them at all. ⌘X and ⌘V don't use the menu.
</details>

<details><summary><b>Return, Delete or ⌘X stopped working in Finder</b></summary>

If macOS says TouchSnap's key handling is slowing your typing (a very busy Mac), TouchSnap turns Finder keys and cut and paste off so typing never lags. The menu-bar menu then says "Finder keys are paused". Quit and reopen TouchSnap to turn them back on.
</details>

<details><summary><b>TouchSnap doesn't start at login (you had Tapwise before)</b></summary>

If you turned on Start at Login before the rename from Tapwise (2.2.0), macOS may still try to open the old `/Applications/Tapwise.app` at login. Open TouchSnap, go to the **General** page and switch **Start TouchSnap at login** off, then on again. That points it at TouchSnap.

If that shows "Couldn't change Start at Login", point the old name at TouchSnap once, in Terminal:

```bash
ln -s /Applications/TouchSnap.app /Applications/Tapwise.app
```
</details>

## FAQ

<details><summary><b>How do I stop my MacBook trackpad from still dragging after I lift my finger?</b></summary>

That's the drag delay of macOS "Use trackpad for dragging". Turn it off and tap-tap-drag with TouchSnap: the item drops the instant you lift.
</details>

<details><summary><b>How do I get rid of the tap-to-click delay on a Mac?</b></summary>

The delay comes with macOS "Use trackpad for dragging". Turn that and "Tap to click" off and let TouchSnap handle taps. A tap clicks as soon as your finger lifts.
</details>

<details><summary><b>Can a Mac trackpad work like a Windows Precision Touchpad?</b></summary>

Yes for tapping, dragging, two-finger right-click and Finder's Return and Delete keys. Scrolling and swipes stay as macOS does them.
</details>

<details><summary><b>Is it an alternative to drag lock or three-finger drag?</b></summary>

Yes. You drag with tap-tap-drag, and nothing stays locked after you lift. For a long drag, hold fn while you lift, put your finger back down to carry on, and let go of fn to drop.
</details>

<details><summary><b>Does it work with a Magic Trackpad?</b></summary>

Yes, built-in trackpads and Magic Trackpads. A Magic Mouse is ignored.
</details>

<details><summary><b>Is it safe and free?</b></summary>

Free and open source (MIT); if it helps you, you can [buy it a coffee on Patreon](https://www.patreon.com/TouchSnap). It needs Accessibility (System & App Protection Override on macOS 27.3) to send clicks. It has no analytics: it only contacts GitHub when you check for updates.
</details>

<details><summary><b>Will a macOS update break it?</b></summary>

It reads touches through Apple's private MultitouchSupport framework, which a future macOS could change. It runs on macOS 13 or later and is tested on macOS 27.
</details>

## For developers

How it's built, the gesture timings and safeguards, the Finder extension, tests and releases: **[DEVELOPERS.md](DEVELOPERS.md)**.

## Feedback

[Tell us what worked and what didn't](https://github.com/usmannoor90/touchsnap/issues/new). For bugs, include your macOS version and About & Help → Copy Diagnostics.

## License

[MIT](LICENSE)
