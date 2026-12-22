<p align="center">
  <img src="ICON.jpeg" width="128" height="128" alt="CLI-PAD icon" />
</p>

<h1 align="center">CLI-PAD</h1>
# EdgeTouch

macOS 14+ menu bar app: monochrome trackpad edge controls plus a native Clipy-style clipboard history and snippet manager.

## Build & Run

Needs Xcode 15 or later:

    swift test            # core logic, XML/JSON codecs, shortcut routing, config migration
    ./build_app.sh        # builds and signs build/EdgeTouch.app
    open build/EdgeTouch.app

Grant **Accessibility** and **Input Monitoring** (System Settings > Privacy & Security).
With ad-hoc signing, macOS may forget these after each rebuild; set `SIGN_IDENTITY` to keep grants across builds.

## Design (v3)

- **Dotted-circle menu bar icon** (`circle.dotted`, or `circle.dashed` when Edge Controls are off; vector fallback included).
- **Single native `NSMenu`:**
  - **`Trackpad` submenu** (monochrome, condensed): `Edge Controls`, `Pause in <current app>`, monochrome sliders for `Display Brightness`, `Volume`, and `Keyboard Backlight`, `Edge Width` sliders (`Left`, `Right`, `Top`, 3%–25%), and `Trackpad Settings…`.
  - **`History` folders** (`1 - 10`, `11 - 20`, `21 - 30`, plus `Pinned` when present), built lazily with thumbnails, file icons, and full-text tooltips.
  - **`Snippet` folders** (enabled folders with enabled snippets only), numbered with document icons and folder shortcut labels.
  - Footer: `Pause Clipboard Recording`, `Clear History` (keeps pinned items), `Clipboard Manager…`, `Edit Snippets…`, `Settings…` (`⌘,`), `Quit` (`⌘Q`).
- **`EdgeTouch – Clipboard & Snippets` window:**
  - Top toolbar: `Add Snippet`, `Add Folder`, `Delete`, `Enable/Disable`, `Import` (auto-detects Clipy XML or EdgeTouch JSON), and `Export` (`Clipy XML` default or `EdgeTouch JSON`).
  - Left outline: expandable `History` and snippet folders with drag-and-drop (including dragging a history item onto a snippet folder).
  - Right detail pane: selection-aware editor with shortcut status, disabled-folder warning + one-click `Enable`, and clickable placeholders.
- **Settings window (`⌘,`):** Clipy-style icon tabs (`General`, `Menu`, `Type`, `Exclude`, `Shortcuts`, `Trackpad`, `About`). All advanced trackpad controls live in the monochrome **`Trackpad`** tab: draggable zone diagram with white touch dots, per-edge settings, gestures, fallback scroll bindings, excluded apps, and plain status/permission controls.
- **Shortcuts:** `⌘`/`⌃` combinations use Carbon `RegisterEventHotKey`; Option/Shift-only combinations (e.g. `⌥⇧C`, `⌥⇧P`) route through a passive `CGEventTap` (requiring Accessibility) that swallows the matched key event. Every shortcut displays live status (`Active` or why it is inactive).
- **Config migration:** One-time migration bumps legacy configs (`configVersion < 2`) to `fingerMode = .either` (one or two fingers).

## Tested vs. Not Yet Tested on Real Hardware

- **Automated tests (passing):** `EdgeZoneClassifier`, clipboard dedupe/retention/privacy filter, placeholders, legacy `snippets.json` migration to `Unfiled`, folder CRUD/move, Clipy XML import/export round-trip (4 folders / 14 snippets with trailing spaces, `&#10;` newlines, and NBSP), tolerant EdgeTouch JSON error reporting, `HotkeyRouter` backend routing (Carbon vs `CGEventTap`), and one-time `fingerMode` migration.
- **Verify on real Mac hardware:**
  1. `⌥⇧C`, `⌥⇧P`, and other folder shortcuts open the snippet menu at the mouse pointer without typing characters into the front app (requires Accessibility).
  2. Native monochrome `Trackpad` submenu slider dragging for brightness, volume, backlight, and edge widths.
  3. One-finger and two-finger edge swipes after the `fingerMode` migration.
  4. Monochrome `Settings > Trackpad` zone diagram handles and live finger coordinates.
  5. Importing your real Clipy `snippets.xml` export (4 folders, 14 snippets) and re-exporting as Clipy XML.
  6. Idle CPU stays near zero in Activity Monitor.

## Attribution & Notes

- Snippet XML import/export schema follows [Clipy](https://github.com/Clipy/Clipy) (MIT License).
- Privacy filter stays on by default; concealed, transient, and auto-generated pasteboard markers are never recorded.
- DDC brightness for external monitors and Developer ID notarization are not implemented.
- Paste assumes the V key is in its QWERTY position (affects Dvorak and similar).
