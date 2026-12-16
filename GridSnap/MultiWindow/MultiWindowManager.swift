//
//  MultiWindowManager.swift
//  GridSnap
//
//  Created by Mikhail (Dirondin) Polubisok on 2/20/22.
//  Copyright © 2026 Kurry Tran. All rights reserved.
//

import Cocoa

class AppPickerWindowController: NSObject, NSWindowDelegate {

    struct AppInfo {
        let name: String
        let pid: pid_t
        let icon: NSImage?
    }

    var cascadeButton: String = "Cascade"

    private var panel: NSPanel?
    private var rows: [(checkbox: NSButton, pid: pid_t)] = []
    private var resultPIDs: [pid_t] = []

    func show(apps: [AppInfo]) -> [pid_t] {
        rows = []
        resultPIDs = []
        buildPanel(apps: apps)
        guard let panel = panel else { return [] }
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: panel)
        return resultPIDs
    }

    private func buildPanel(apps: [AppInfo]) {
        let rowH: CGFloat = 28
        let hPad: CGFloat = 16
        let buttonH: CGFloat = 44
        let headerH: CGFloat = 36
        let width: CGFloat = 280
        let height = headerH + CGFloat(apps.count) * rowH + buttonH

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Cascade App Windows"
        panel.isFloatingPanel = true
        panel.level = .modalPanel
        panel.delegate = self
        self.panel = panel

        guard let cv = panel.contentView else { return }

        let label = NSTextField(labelWithString: "Cascade windows for:")
        label.frame = NSRect(x: hPad, y: height - headerH + 8, width: width - hPad * 2, height: 20)
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        cv.addSubview(label)

        for (i, app) in apps.enumerated() {
            let rowY = buttonH + CGFloat(apps.count - 1 - i) * rowH
            let row = NSStackView(frame: NSRect(x: hPad, y: rowY, width: width - hPad * 2, height: rowH))
            row.orientation = .horizontal
            row.spacing = 6
            row.alignment = .centerY

            if let icon = app.icon {
                let imgView = NSImageView(image: icon)
                imgView.translatesAutoresizingMaskIntoConstraints = false
                imgView.widthAnchor.constraint(equalToConstant: 16).isActive = true
                imgView.heightAnchor.constraint(equalToConstant: 16).isActive = true
                row.addArrangedSubview(imgView)
            }

            let checkbox = NSButton(checkboxWithTitle: app.name, target: nil, action: nil)
            checkbox.state = .on
            row.addArrangedSubview(checkbox)

            cv.addSubview(row)
            rows.append((checkbox: checkbox, pid: app.pid))
        }

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(onCancel))
        cancelBtn.frame = NSRect(x: width - 160, y: 12, width: 68, height: 22)
        cancelBtn.keyEquivalent = "\u{1b}"
        cv.addSubview(cancelBtn)

        let cascadeBtn = NSButton(title: cascadeButton, target: self, action: #selector(onCascade))
        cascadeBtn.frame = NSRect(x: width - 84, y: 10, width: 76, height: 26)
        cascadeBtn.bezelStyle = .rounded
        cascadeBtn.keyEquivalent = "\r"
        cv.addSubview(cascadeBtn)
    }

    @objc private func onCancel() { panel?.close() }

    @objc private func onCascade() {
        resultPIDs = rows.filter { $0.checkbox.state == .on }.map { $0.pid }
        panel?.close()
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.stopModal()
    }
}

/// Desktop inputs and app activation used by the menu commands.
struct WindowAccess {
    var mouseLocation: () -> CGPoint = { NSEvent.mouseLocation }
    var windows: () -> [AccessibilityElement] = AccessibilityElement.getAllWindowElements
    var onScreenWindows: () -> [WindowInfo] = { WindowUtil.getWindowList() }
    var activate: (pid_t) -> Void = { pid in
        NSRunningApplication(processIdentifier: pid)?.activate(options: .activateIgnoringOtherApps)
    }
}

class MultiWindowManager {
    private static let cascadeDelta: CGFloat = 30
    private static let tileGap: CGFloat = 2

    private static func allWindowsOnScreen(windowElement: AccessibilityElement? = nil, sortByPID: Bool = false,
                                           access: WindowAccess = WindowAccess()) -> (screens: UsableScreens, windows: [AccessibilityElement])? {
        let screenDetection = ScreenDetection()

        // When called from the menu bar (windowElement == nil), the previously focused app's
        // front window may be on a different screen than the one the user is looking at.
        // Both the status item and the fallback menu target the screen under the pointer.
        let screens: UsableScreens?
        if let windowElement = windowElement {
            screens = screenDetection.detectScreens(using: windowElement)
        } else {
            screens = screenDetection.detectScreensAtCursor(access.mouseLocation())
        }
        guard let screens = screens else {
            NSSound.beep()
            return nil
        }

        let currentScreen = screens.currentScreen

        var windows = access.windows()
        if sortByPID {
            windows.sort(by: { (w1: AccessibilityElement, w2: AccessibilityElement) -> Bool in
                w1.pid ?? pid_t(0) > w2.pid ?? pid_t(0)
            })
        }

        var actualWindows = [AccessibilityElement]()
        for w in windows {
            let frame = w.frame
            guard !frame.isNull else { continue }           // skip if AX position or size is unreadable
            let screen = screenDetection.detectScreens(using: w)?.currentScreen
            if screen == currentScreen,
               w.isWindow == true,
               w.isSheet != true,
               w.isMinimized != true,
               w.isHidden != true,
               w.isSystemDialog != true,
               frame.width >= 100,
               frame.height >= 100
            {
                actualWindows.append(w)
            }
        }

        return (screens, actualWindows)
    }

    struct TileTarget: Equatable {
        let window: AccessibilityElement
        let info: WindowInfo

        func matchesWindow(at frame: CGRect? = nil) -> Bool {
            // Use the direct ID only. getWindowId() can guess from a PID and frame
            // shared by two unrelated windows on different Spaces.
            window.windowId == info.id && window.pid == info.pid && window.frame == (frame ?? info.frame) &&
                window.isWindow == true && window.isSheet == false && window.isSystemDialog == false &&
                window.isMinimized == false && window.isHidden == false
        }
    }

    /// An app can report windows from several Spaces even when only one is on screen.
    /// Match each AX window one-to-one against the Window Server's on-screen list.
    static func tileAllTargets(on screen: NSScreen, access: WindowAccess) -> [TileTarget] {
        let elements = Dictionary(grouping: access.windows(), by: \.windowId)
        let snapshot = access.onScreenWindows()
        let records = Dictionary(grouping: snapshot, by: \.id)
        return snapshot.compactMap { info in
            guard info.id != kCGNullWindowID, info.pid > 0, records[info.id]?.count == 1,
                  info.isOnScreen, info.alpha > 0, info.level == CGWindowLevelForKey(.normalWindow),
                  info.frame.width >= 100, info.frame.height >= 100,
                  ScreenDetection.belongsToDisplay(info.frame, screen: screen),
                  let matches = elements[info.id], matches.count == 1, let window = matches.first
            else { return nil }
            let target = TileTarget(window: window, info: info)
            return target.matchesWindow() ? target : nil
        }
    }

    enum TileFailure: String {
        case fixed = "A window can’t be moved or resized. Minimize it and try again."
        case noFit = "There isn’t enough room for usable windows. Try fewer windows or a larger display."
        case changed = "The windows or display changed. Tiling stopped. Check the layout before trying again."
        case refused = "An app wouldn’t fit its tile. GridSnap tried to restore the original positions. Check the windows before trying again."
    }

    @discardableResult
    static func tileAllWindowsOnScreen(access: WindowAccess = WindowAccess(),
                                       review: ((NSScreen, [TileTarget]) -> Bool)? = nil) -> TileFailure? {
        let pointer = access.mouseLocation()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return .changed }
        let visible = screen.adjustedVisibleFrame()
        let targets = tileAllTargets(on: screen, access: access)
        if let review {
            guard review(screen, targets) else { return nil }
            // Keep the display chosen before the dialog opened. Never silently add a
            // window to a reviewed layout or substitute one with the same bounds.
            let current = tileAllTargets(on: screen, access: access)
            guard targets.sorted(by: { $0.info.id < $1.info.id }) ==
                  current.sorted(by: { $0.info.id < $1.info.id }) else { return .changed }
        }
        guard !targets.isEmpty else { return nil }
        guard targets.allSatisfy({ $0.window.canSetTileFrame }) else { return .fixed }
        let bounds = visible.screenFlipped
        var items = targets.map { AdaptiveLayout.Item(id: $0.info.id, frame: $0.info.frame) }

        // AX doesn't give us universal minimum sizes. If an app enforces a
        // larger size on a real move, allow one replan with that constraint.
        attempts: for attempt in 0...1 {
            guard let slots = AdaptiveLayout.plan(items, in: bounds) else { return .noFit }
            var applied: [(TileTarget, CGRect)] = []
            for (index, target) in targets.enumerated() {
                guard NSScreen.screens.contains(screen), screen.adjustedVisibleFrame() == visible,
                      target.matchesWindow(),
                      access.onScreenWindows().filter({ $0.id == target.info.id }) == [target.info],
                      let slot = slots[target.info.id] else {
                    _ = restore(applied, screen: screen, visible: visible, access: access)
                    return .changed
                }
                target.window.setTileFrame(slot)
                let actual = target.window.frame
                applied.append((target, actual))
                // Terminals can round down to character increments. Accept
                // that if the result stays usable and inside its own slot.
                guard slot.contains(actual), actual.width >= AdaptiveLayout.floorSize.width,
                      actual.height >= AdaptiveLayout.floorSize.height,
                      slot.width - actual.width <= 32, slot.height - actual.height <= 32 else {
                    let restored = restore(applied, screen: screen, visible: visible, access: access)
                    guard restored, attempt == 0, !actual.isNull, !actual.isInfinite,
                          actual.width > slot.width || actual.height > slot.height else { return .refused }
                    items[index].minimum = CGSize(width: actual.width > slot.width ? actual.width : 0,
                                                 height: actual.height > slot.height ? actual.height : 0)
                    continue attempts
                }
                // Raise only this window. App-wide activation can switch Spaces.
                target.window.raise()
            }
            // A later move can cause an earlier app to adjust its frame.
            // Each recorded frame fit a disjoint slot. Verify they still hold.
            guard applied.allSatisfy({ $0.0.matchesWindow(at: $0.1) }) else {
                _ = restore(applied, screen: screen, visible: visible, access: access)
                return .changed
            }
            return nil
        }
        return .refused
    }

    /// Only undo a move while the exact window is still on this display at
    /// the position we observed. Do not overwrite later changes by the user.
    private static func restore(_ applied: [(TileTarget, CGRect)], screen: NSScreen,
                                visible: CGRect, access: WindowAccess) -> Bool {
        var restored = true
        for (target, frame) in applied.reversed() where frame != target.info.frame {
            let matches = access.onScreenWindows().filter { $0.id == target.info.id }
            guard NSScreen.screens.contains(screen), screen.adjustedVisibleFrame() == visible,
                  matches.count == 1, let current = matches.first, current.isOnScreen,
                  current.pid == target.info.pid, current.level == target.info.level,
                  current.alpha > 0, current.frame == frame, target.matchesWindow(at: frame),
                  ScreenDetection.belongsToDisplay(frame, screen: screen)
            else {
                restored = false
                continue
            }
            target.window.setTileFrame(target.info.frame)
            if target.window.frame != target.info.frame { restored = false }
        }
        return restored
    }

    static func cascadeAllWindowsOnScreen(windowElement: AccessibilityElement? = nil) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true) else {
            return
        }

        let screenFrame = screens.currentScreen.adjustedVisibleFrame().screenFlipped

        let delta = cascadeDelta

        for (ind, w) in windows.enumerated() {
            cascadeWindow(w, screenFrame: screenFrame, delta: delta, index: ind)
        }
    }

    private struct CascadeActiveAppParameters {
        let right: Bool
        let bottom: Bool
        let numWindows: Int
        let size: CGSize

        init(windowFrame: CGRect, screenFrame: CGRect, numWindows: Int, size: CGSize, delta: CGFloat) {
            right = windowFrame.midX > screenFrame.midX
            bottom = windowFrame.midY > screenFrame.midY
            self.numWindows = numWindows
            let maxSize = CGSize(width: screenFrame.width - CGFloat(numWindows - 1) * delta, height: screenFrame.height - CGFloat(numWindows - 1) * delta)
            self.size = CGSize(width: min(size.width, maxSize.width), height: min(size.height, maxSize.height))
        }
    }

    static func cascadeActiveAppWindowsOnScreen(windowElement: AccessibilityElement? = nil) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true),
              let frontWindowElement = AccessibilityElement.getFrontWindowElement()
        else {
            return
        }

        let screenFrame = screens.currentScreen.adjustedVisibleFrame().screenFlipped

        let delta = cascadeDelta

        // keep windows with a pid equal to the front window's pid
        var filtered = windows.filter(hasFrontWindowPid(_:))

        // parameters for cascading active app windows
        var cascadeParameters: CascadeActiveAppParameters?

        if let first = filtered.first {
            // move the first to become the last (top)
            filtered.append(filtered.removeFirst())
            // set up parameters
            cascadeParameters = CascadeActiveAppParameters(windowFrame: first.frame, screenFrame: screenFrame, numWindows: filtered.count, size: first.size!, delta: delta)
        }

        // cascade the filtered windows
        for (ind, w) in filtered.enumerated() {
            cascadeWindow(w, screenFrame: screenFrame, delta: delta, index: ind, cascadeParameters: cascadeParameters)
        }

        // return true for a w pid equal to the front window's pid
        func hasFrontWindowPid(_ w: AccessibilityElement) -> Bool {
            return w.pid == frontWindowElement.pid
        }
    }

    private static func cascadeWindow(_ w: AccessibilityElement, screenFrame: CGRect, delta: CGFloat, index: Int, cascadeParameters: CascadeActiveAppParameters? = nil) {
        var rect = w.frame

        // TODO: save previous position in history

        rect.origin.x = screenFrame.origin.x + delta * CGFloat(index)
        rect.origin.y = screenFrame.origin.y + delta * CGFloat(index)

        if let cascadeParameters {
            rect.size.width = cascadeParameters.size.width
            rect.size.height = cascadeParameters.size.height

            if cascadeParameters.right {
                rect.origin.x = screenFrame.origin.x + screenFrame.size.width - cascadeParameters.size.width - delta * CGFloat(index)
            }
            if cascadeParameters.bottom {
                rect.origin.y = screenFrame.origin.y + screenFrame.size.height - cascadeParameters.size.height - delta * CGFloat(cascadeParameters.numWindows - 1 - index)
            }
        }

        w.setFrame(rect)
        w.bringToFront()
    }

    /// Finds the column count that best fills the screen with the given number of windows.
    /// Minimizes blank cells; breaks ties by preferring tiles whose aspect ratio matches
    /// `targetAspect` (width / height). Default 1 keeps tiles square; pass the windows'
    /// natural aspect ratio (e.g. ~1.6 for terminals) to avoid distorting their shape.
    static func bestLayout(count: Int, screenWidth: CGFloat, screenHeight: CGFloat, targetAspect: CGFloat = 1) -> (columns: Int, rows: Int) {
        guard count > 1 else { return (1, 1) }
        // Guard against a degenerate target (zero/negative/non-finite) collapsing the score.
        let target = (targetAspect.isFinite && targetAspect > 0) ? targetAspect : 1
        let sqrtN = sqrt(CGFloat(count))
        // Bound search to avoid single-row or single-column extremes
        let minCols = max(1, Int(ceil(sqrtN / 2)))
        let maxCols = min(count, Int(ceil(sqrtN * 2)))
        var bestCols = max(1, Int(sqrtN.rounded()))
        var bestScore = CGFloat.infinity
        for cols in minCols...maxCols {
            let rows = Int(ceil(CGFloat(count) / CGFloat(cols)))
            let blanks = CGFloat(cols * rows - count)
            let tileAspect = (screenWidth / CGFloat(cols)) / (screenHeight / CGFloat(rows))
            // Penalize blank cells heavily; then prefer tiles whose aspect ratio is closest
            // to the windows' natural ratio. log() makes the penalty symmetric: a tile twice
            // as wide as the target is penalized the same as one twice as tall.
            let score = blanks * 1.5 + abs(log(tileAspect / target))
            if score < bestScore {
                bestScore = score
                bestCols = cols
            }
        }
        return (bestCols, Int(ceil(CGFloat(count) / CGFloat(bestCols))))
    }

    /// Median width/height aspect ratio of a set of window frames, clamped to a sane range
    /// so one freakishly tall or wide window can't force a single-row/single-column grid.
    /// Returns 1 (square) when there is nothing usable to measure.
    static func medianAspect(of frames: [CGRect]) -> CGFloat {
        let aspects = frames
            .filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
            .map { $0.width / $0.height }
            .sorted()
        guard !aspects.isEmpty else { return 1 }
        let median = aspects[aspects.count / 2]
        return min(max(median, 0.33), 3.0)
    }

    /// Pure spatial ordering for unit testing.
    /// Takes window frames in AX coordinates (Y=0 at top of main screen, Y increases downward)
    /// and returns the input indices sorted top-to-bottom, left-to-right with row grouping.
    /// Frames are read exactly once — no repeated AX calls, deterministic.
    static func spatialOrder(frames: [CGRect]) -> [Int] {
        guard frames.count > 1 else { return Array(frames.indices) }

        // Sort indices by midY ascending (smaller Y = closer to top in AX coords)
        let byY = frames.indices.sorted { frames[$0].midY < frames[$1].midY }

        // Row-grouping threshold: half of median window height
        let sortedHeights = frames.map { $0.height }.sorted()
        let medianH = sortedHeights[sortedHeights.count / 2]
        let threshold = medianH * 0.5

        var rows: [[Int]] = []
        for idx in byY {
            if let anchorY = rows.last?.first.map({ frames[$0].midY }),
               frames[idx].midY - anchorY <= threshold {
                rows[rows.count - 1].append(idx)
            } else {
                rows.append([idx])
            }
        }

        return rows.flatMap { $0.sorted { frames[$0].midX < frames[$1].midX } }
    }

    /// Sorts windows spatially: top-to-bottom, left-to-right.
    /// Snapshots all AX frames once before sorting to avoid repeated API calls.
    /// Windows with unreadable frames are placed at the end rather than dropped,
    /// so they still occupy a grid slot and the total count stays correct.
    static func sortedSpatially(_ windows: [AccessibilityElement]) -> [AccessibilityElement] {
        guard windows.count > 1 else { return windows }
        let frames = windows.map { $0.frame }
        var validIdx = [Int](), nullIdx = [Int]()
        for i in frames.indices {
            if frames[i].isNull { nullIdx.append(i) } else { validIdx.append(i) }
        }
        guard validIdx.count > 1 else { return windows }
        let order = spatialOrder(frames: validIdx.map { frames[$0] })
        return order.map { windows[validIdx[$0]] } + nullIdx.map { windows[$0] }
    }

    /// Pure layout math: returns one CGRect per window in normal macOS coordinates (origin bottom-left).
    /// Callers must convert each rect with .screenFlipped before passing to setFrame.
    static func tileRects(count: Int, in visibleFrame: CGRect, gap: CGFloat, targetAspect: CGFloat = 1) -> [CGRect] {
        guard count > 0 else { return [] }
        let (columns, rows) = bestLayout(count: count, screenWidth: visibleFrame.width, screenHeight: visibleFrame.height, targetAspect: targetAspect)
        // Gap is only between tiles, not at the outer edges.
        let tileW = floor((visibleFrame.width  - gap * CGFloat(columns - 1)) / CGFloat(columns))
        let tileH = floor((visibleFrame.height - gap * CGFloat(rows - 1))    / CGFloat(rows))
        return (0..<count).map { ind in
            let col = ind % columns
            let row = ind / columns
            var rect = CGRect.zero
            rect.size = CGSize(width: tileW, height: tileH)
            rect.origin.x = visibleFrame.minX + (tileW + gap) * CGFloat(col)
            rect.origin.y = visibleFrame.maxY - (tileH + gap) * CGFloat(row) - tileH
            return rect
        }
    }

    private static func applyTileRects(to windows: [AccessibilityElement], visibleFrame: CGRect, access: WindowAccess = WindowAccess()) {
        let ordered = sortedSpatially(windows)
        // Choose the grid that best preserves the windows' natural shape (e.g. ~1.6:1
        // terminals stay landscape) instead of forcing every tile toward a square.
        let targetAspect = medianAspect(of: ordered.map { $0.frame })
        let rects = tileRects(count: ordered.count, in: visibleFrame, gap: tileGap, targetAspect: targetAspect)
        var seenPIDs = Set<pid_t>()
        for (w, rect) in zip(ordered, rects) {
            w.setFrame(rect.screenFlipped)
            w.raise()
            if let pid = w.pid { seenPIDs.insert(pid) }
        }
        for pid in seenPIDs {
            access.activate(pid)
        }
    }

    // Called from the menu submenu — tile all windows belonging to a specific PID in a perfect grid
    static func tileWindowsForPID(_ targetPID: pid_t, windowElement: AccessibilityElement? = nil, access: WindowAccess = WindowAccess()) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true, access: access) else { return }
        let filtered = windows.filter { $0.pid == targetPID }
        guard !filtered.isEmpty else { return }
        applyTileRects(to: filtered, visibleFrame: screens.currentScreen.adjustedVisibleFrame(), access: access)
    }

    // Called from the menu submenu — cascade all windows belonging to a specific PID
    static func cascadeWindowsForPID(_ targetPID: pid_t, windowElement: AccessibilityElement? = nil, access: WindowAccess = WindowAccess()) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true, access: access) else { return }
        let screenFrame = screens.currentScreen.adjustedVisibleFrame().screenFlipped
        let filtered = windows.filter { $0.pid == targetPID }
        guard !filtered.isEmpty else { return }
        let delta = cascadeDelta
        for (ind, w) in filtered.enumerated() {
            cascadeWindow(w, screenFrame: screenFrame, delta: delta, index: ind)
        }
    }

    // Called from keyboard shortcut — falls back to modal picker
    static func tileSpecificAppsWindowsOnScreen(windowElement: AccessibilityElement? = nil) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true) else { return }

        var seen = Set<pid_t>()
        var apps: [AppPickerWindowController.AppInfo] = []
        for w in windows {
            guard let pid = w.pid, !seen.contains(pid) else { continue }
            seen.insert(pid)
            let runningApp = NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }
            apps.append(AppPickerWindowController.AppInfo(name: runningApp?.localizedName ?? "Unknown", pid: pid, icon: runningApp?.icon))
        }
        guard !apps.isEmpty else { return }

        let picker = AppPickerWindowController()
        picker.cascadeButton = "Tile"
        let selectedPIDs = Set(picker.show(apps: apps))
        guard !selectedPIDs.isEmpty else { return }

        let filtered = windows.filter { selectedPIDs.contains($0.pid ?? 0) }
        applyTileRects(to: filtered, visibleFrame: screens.currentScreen.adjustedVisibleFrame())
    }

    // Called from keyboard shortcut — falls back to modal picker
    static func cascadeSpecificAppsWindowsOnScreen(windowElement: AccessibilityElement? = nil) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true) else { return }
        let screenFrame = screens.currentScreen.adjustedVisibleFrame().screenFlipped

        var seen = Set<pid_t>()
        var apps: [AppPickerWindowController.AppInfo] = []
        for w in windows {
            guard let pid = w.pid, !seen.contains(pid) else { continue }
            seen.insert(pid)
            let runningApp = NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }
            apps.append(AppPickerWindowController.AppInfo(name: runningApp?.localizedName ?? "Unknown", pid: pid, icon: runningApp?.icon))
        }
        guard !apps.isEmpty else { return }

        let picker = AppPickerWindowController()
        let selectedPIDs = Set(picker.show(apps: apps))
        guard !selectedPIDs.isEmpty else { return }

        let filtered = windows.filter { selectedPIDs.contains($0.pid ?? 0) }
        let delta = cascadeDelta
        for (ind, w) in filtered.enumerated() {
            cascadeWindow(w, screenFrame: screenFrame, delta: delta, index: ind)
        }
    }

    static func tileActiveAppWindowsOnScreen(windowElement: AccessibilityElement? = nil) {
        guard let (screens, windows) = allWindowsOnScreen(windowElement: windowElement, sortByPID: true),
              let frontWindowElement = AccessibilityElement.getFrontWindowElement()
        else { return }
        let filtered = windows.filter { $0.pid == frontWindowElement.pid }
        guard !filtered.isEmpty else { return }
        applyTileRects(to: filtered, visibleFrame: screens.currentScreen.adjustedVisibleFrame())
    }
}
