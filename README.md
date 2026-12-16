# GridSnap

[![Build](https://github.com/Kurry/gridsnap/actions/workflows/build.yml/badge.svg)](https://github.com/Kurry/gridsnap/actions/workflows/build.yml)

GridSnap is a macOS window manager that lets you cascade and tile windows from the menu bar.

## Features

- **Cascade** — stack all windows of an app in an offset cascade
- **Tile** — arrange all windows of an app in a pixel-perfect grid
- **Tile All Apps** — arrange eligible windows from every app to suit the display
- Lives in the menu bar, no dock icon
- Targets the screen your cursor is on

## Requirements

macOS 10.15 Catalina or later

## Building from source

```bash
bash build-install.sh
```

Requires Xcode 15+. The script builds with ad-hoc signing and copies the app to `/Applications/GridSnap.app`.

## Usage

Point to the display you want to arrange and click the GridSnap icon in its menu bar.
Choose **Tile All Apps** to arrange them immediately, or choose **Review Tile All Apps…**
to see the target display and window list before moving anything. The review defaults to
**Cancel**. Choose **Tile** or **Cascade** to arrange windows from a single app.

### Which windows Tile All includes

Both Tile All commands use the [on-screen window list](https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optiononscreenonly)
for the current Space. A normal window can qualify even when another window completely
covers it. A window assigned to all desktops can also qualify. A window spanning displays
belongs to the one with the largest overlap. Ties and off-screen frames are skipped.

GridSnap requires a unique window ID, matching process and bounds, and readable visibility
flags. It skips hidden apps, minimized windows, sheets, system dialogs, transparent windows,
and windows under 100 points in either dimension. The existing Accessibility window ID
lookup uses the undocumented macOS function `_AXUIElementGetWindow`. If the lookup fails,
Tile All skips that window. It never guesses from position or app name.

After review, GridSnap checks the selection again and cancels if it changed.
It checks each window before moving it. Keep the Space and display layout stable until
tiling finishes. The single-app **Tile** and **Cascade** commands retain their original
display-based filtering and layouts.

### How Tile All arranges windows

Both commands use the display's visible area. Two windows sit side by side in landscape
and stack in portrait when they fit. For larger groups, GridSnap compares rows and columns
for usable proportions and similar pane areas. On a typical wide display, three windows
get a tall pane on the left and a pair on the right. Five get two above three. Window
centers determine the order, with window IDs breaking ties.

One window fills the visible area. With multiple windows the margins and gaps are 8 points,
shrinking to 6 or 4 for a tight fit. GridSnap requires at least 360 × 240 points per window.
If no layout fits or a window can't be moved or resized, GridSnap warns before moving any.

An app can enforce a larger minimum during a move. GridSnap checks the resulting frames,
tries to restore the originals if a window doesn't fit, and can retry once with the measured
minimum. If it can't finish, it warns you. Moves are individual, so a Space change or an app
that changes its own frame can leave a partial layout.

### Trying a two-app grid

Once GridSnap has Accessibility access, use a quiet desktop with two disposable, resizable
windows from different apps. Overlap them on the same display. Choose **Review Tile All Apps…**
and check the display, app names, and titles. Cancel if either window is uncertain or
anything else is listed. Confirm **Tile All Apps** in the dialog only when those two
windows are the entire list. A new Space alone doesn't exclude windows assigned to all desktops.
On a wide display, check for two equal columns. Repeat with **Tile All Apps** while the same
windows are present and confirm they stay in the same places.

### Multiple displays

macOS [draws the same status item in each menu bar](https://developer.apple.com/library/archive/releasenotes/AppKit/RN-AppKitOlderNotes/index.html#:~:text=Status%20Items%20with%20multiple%20menu%20bars).
It can [hide the icon when space runs out](https://developer.apple.com/documentation/appkit/nsstatusitem/isvisible),
especially beside a camera notch. GridSnap can't pin the icon to a particular display.

- On a display where the icon is visible, hold **Command** and drag it closer to the clock to help it fit on narrower displays.
- If the icon is out of reach, leave the pointer on the target display and reopen the running GridSnap app from Spotlight or Finder. The same menu opens at the pointer.

## License

MIT
