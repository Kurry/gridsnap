import Cocoa
import XCTest
@testable import GridSnap

class GridSnapTests: XCTestCase {

    // MARK: - bestLayout: aspect-ratio-aware grid

    private let landscape = (w: CGFloat(1920), h: CGFloat(1080))  // 16:9
    private let laptop    = (w: CGFloat(1440), h: CGFloat(900))   // 1.6:1

    func testBestLayoutOneWindow() {
        let (c, r) = MultiWindowManager.bestLayout(count: 1, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c, 1); XCTAssertEqual(r, 1)
    }

    func testBestLayoutTwoWindows() {
        // 2 windows side-by-side beats 1 column of 2 rows on a landscape screen
        let (c, r) = MultiWindowManager.bestLayout(count: 2, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c, 2); XCTAssertEqual(r, 1)
    }

    func testBestLayoutFourWindows2x2() {
        // 2×2 has 0 blanks and squarish tiles — better than 3×2 (2 blanks) or 4×1 (tall tiles)
        let (c, r) = MultiWindowManager.bestLayout(count: 4, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c, 2); XCTAssertEqual(r, 2)
    }

    func testBestLayoutSixWindows() {
        // 3×2 on landscape: near-square tiles, 0 blanks
        let (c, r) = MultiWindowManager.bestLayout(count: 6, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c, 3); XCTAssertEqual(r, 2)
    }

    func testBestLayoutSixWindowsOnLaptop() {
        // Same expectation on a laptop-size screen
        let (c, r) = MultiWindowManager.bestLayout(count: 6, screenWidth: laptop.w, screenHeight: laptop.h)
        XCTAssertEqual(c, 3); XCTAssertEqual(r, 2)
    }

    func testBestLayoutSevenWindowsAvoidsNineGrid() {
        // Old ceil(sqrt(7))=3 → 3×3 with 2 blanks.
        // New algorithm should prefer 4×2 (1 blank, more square tiles on landscape).
        let (c, r) = MultiWindowManager.bestLayout(count: 7, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c * r - 7, 1, "should have exactly 1 blank cell, not 2")
        XCTAssertEqual(c, 4); XCTAssertEqual(r, 2)
    }

    func testBestLayoutNineWindows() {
        // Perfect 3×3 — 0 blanks and reasonably square tiles
        let (c, r) = MultiWindowManager.bestLayout(count: 9, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c, 3); XCTAssertEqual(r, 3)
    }

    func testBestLayoutNoBlanksPreferred() {
        // For counts that divide evenly, there should be no blank cells
        for count in [1, 2, 3, 4, 6, 8, 9, 12] {
            let (c, r) = MultiWindowManager.bestLayout(count: count, screenWidth: landscape.w, screenHeight: landscape.h)
            let blanks = c * r - count
            XCTAssertEqual(blanks, 0, "count=\(count) → \(c)×\(r) should have 0 blanks")
        }
    }

    func testBestLayoutCoversAllWindows() {
        for count in 1...12 {
            let (c, r) = MultiWindowManager.bestLayout(count: count, screenWidth: landscape.w, screenHeight: landscape.h)
            XCTAssertGreaterThanOrEqual(c * r, count, "grid must hold all \(count) windows")
        }
    }

    // MARK: - bestLayout: target-aspect awareness

    func testBestLayoutDefaultStillSquare() {
        // Omitting targetAspect must reproduce the old square-tile behavior exactly.
        let (c, r) = MultiWindowManager.bestLayout(count: 4, screenWidth: landscape.w, screenHeight: landscape.h)
        XCTAssertEqual(c, 2); XCTAssertEqual(r, 2)
    }

    func testBestLayoutTerminalAspectPrefersMoreColumns() {
        // 6 wide-ish terminal windows (~1.6:1). Square scoring gives 3×2; matching the
        // terminals' landscape ratio should favor stacking more rows so each tile stays wide.
        let square   = MultiWindowManager.bestLayout(count: 6, screenWidth: landscape.w, screenHeight: landscape.h, targetAspect: 1)
        let terminal = MultiWindowManager.bestLayout(count: 6, screenWidth: landscape.w, screenHeight: landscape.h, targetAspect: 1.6)
        XCTAssertEqual(square.columns, 3)
        // A wide target should never pick a layout that makes tiles narrower than the square choice.
        XCTAssertLessThanOrEqual(terminal.columns, square.columns)
    }

    func testBestLayoutTallWindowsPreferMoreColumns() {
        // Portrait windows (aspect 0.6) should push toward more columns so tiles stay tall/narrow.
        let square = MultiWindowManager.bestLayout(count: 6, screenWidth: landscape.w, screenHeight: landscape.h, targetAspect: 1)
        let tall   = MultiWindowManager.bestLayout(count: 6, screenWidth: landscape.w, screenHeight: landscape.h, targetAspect: 0.6)
        XCTAssertGreaterThanOrEqual(tall.columns, square.columns)
    }

    func testMedianAspectBasic() {
        let frames = [
            CGRect(x: 0, y: 0, width: 800, height: 500),  // 1.6
            CGRect(x: 0, y: 0, width: 800, height: 500),  // 1.6
            CGRect(x: 0, y: 0, width: 900, height: 600),  // 1.5
        ]
        XCTAssertEqual(MultiWindowManager.medianAspect(of: frames), 1.6, accuracy: 0.001)
    }

    func testMedianAspectIgnoresDegenerateFrames() {
        let frames = [
            CGRect.null,
            CGRect(x: 0, y: 0, width: 0, height: 500),
            CGRect(x: 0, y: 0, width: 1000, height: 500), // 2.0
        ]
        XCTAssertEqual(MultiWindowManager.medianAspect(of: frames), 2.0, accuracy: 0.001)
    }

    func testMedianAspectEmptyDefaultsToSquare() {
        XCTAssertEqual(MultiWindowManager.medianAspect(of: []), 1.0, accuracy: 0.001)
    }

    func testMedianAspectClampsOutliers() {
        // A 50:1 window must not collapse the target — clamp keeps it usable.
        let frames = [CGRect(x: 0, y: 0, width: 5000, height: 100)] // aspect 50
        XCTAssertEqual(MultiWindowManager.medianAspect(of: frames), 3.0, accuracy: 0.001)
    }

    // MARK: - Tile layout math

    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testTileRectsEmptyCount() {
        XCTAssertTrue(MultiWindowManager.tileRects(count: 0, in: screen, gap: 8).isEmpty)
    }

    func testTileRectsOneWindow() {
        let rects = MultiWindowManager.tileRects(count: 1, in: screen, gap: 8)
        XCTAssertEqual(rects.count, 1)
        // 1×1: 0 inner gaps → tileW = 1920, tileH = 1080; tile fills the whole screen
        XCTAssertEqual(rects[0].width,  1920)
        XCTAssertEqual(rects[0].height, 1080)
        XCTAssertEqual(rects[0].minX, screen.minX)
        XCTAssertEqual(rects[0].minY, screen.minY)
    }

    func testTileRectsTwoWindows() {
        let rects = MultiWindowManager.tileRects(count: 2, in: screen, gap: 8)
        XCTAssertEqual(rects.count, 2)
        // 2×1: 1 inner gap → tileW = floor((1920 − 8) / 2) = 956
        XCTAssertEqual(rects[0].width, 956)
        XCTAssertEqual(rects[1].width, 956)
        XCTAssertEqual(rects[0].height, rects[1].height)
    }

    func testTileRectsFourWindowsGrid() {
        let rects = MultiWindowManager.tileRects(count: 4, in: screen, gap: 8)
        XCTAssertEqual(rects.count, 4)
        // bestLayout → 2×2; all widths and heights should be equal
        XCTAssertEqual(rects[0].width,  rects[1].width)
        XCTAssertEqual(rects[0].height, rects[2].height)
    }

    func testTileRectsSevenWindowsHasOnlyOneBlank() {
        // Old algorithm: 3×3 → 2 blanks. New: 4×2 → 1 blank.
        let (c, r) = MultiWindowManager.bestLayout(count: 7, screenWidth: screen.width, screenHeight: screen.height)
        XCTAssertEqual(c * r - 7, 1)
        let rects = MultiWindowManager.tileRects(count: 7, in: screen, gap: 8)
        XCTAssertEqual(rects.count, 7)
    }

    func testTileRectsNoOverlap() {
        for count in [2, 3, 4, 5, 6, 7, 9] {
            let rects = MultiWindowManager.tileRects(count: count, in: screen, gap: 8)
            for i in 0..<rects.count {
                for j in (i+1)..<rects.count {
                    let ix = rects[i].intersection(rects[j])
                    XCTAssertTrue(
                        ix.isNull || ix.width <= 0 || ix.height <= 0,
                        "windows \(i) and \(j) overlap for count=\(count)"
                    )
                }
            }
        }
    }

    func testTileRectsAllFitInScreen() {
        for count in [1, 2, 3, 4, 6, 7, 9] {
            let rects = MultiWindowManager.tileRects(count: count, in: screen, gap: 8)
            for rect in rects {
                XCTAssertGreaterThanOrEqual(rect.minX, screen.minX, "count=\(count): left edge outside screen")
                XCTAssertGreaterThanOrEqual(rect.minY, screen.minY, "count=\(count): bottom edge outside screen")
                XCTAssertLessThanOrEqual(rect.maxX, screen.maxX + 1, "count=\(count): right edge outside screen")
                XCTAssertLessThanOrEqual(rect.maxY, screen.maxY + 1, "count=\(count): top edge outside screen")
            }
        }
    }

    func testTileRectsGapsRespected() {
        let gap: CGFloat = 10
        // 4 windows → 2×2 grid
        let rects = MultiWindowManager.tileRects(count: 4, in: screen, gap: gap)
        // rects[0]=top-left, rects[1]=top-right (same row)
        let hGap = rects[1].minX - rects[0].maxX
        XCTAssertEqual(hGap, gap, accuracy: 1, "horizontal gap should be \(gap)px")
        // rects[2]=bottom-left (next row, lower y in macOS normal coords)
        let vGap = rects[0].minY - rects[2].maxY
        XCTAssertEqual(vGap, gap, accuracy: 1, "vertical gap should be \(gap)px")
    }

    func testTileRectsPixelAligned() {
        let rects = MultiWindowManager.tileRects(count: 6, in: screen, gap: 8)
        for rect in rects {
            XCTAssertEqual(rect.width,  floor(rect.width),  "width must be integer pixels")
            XCTAssertEqual(rect.height, floor(rect.height), "height must be integer pixels")
        }
    }

    func testTileRectsZeroGap() {
        let rects = MultiWindowManager.tileRects(count: 4, in: screen, gap: 0)
        XCTAssertEqual(rects.count, 4)
        let hGap = rects[1].minX - rects[0].maxX
        XCTAssertEqual(hGap, 0, accuracy: 1)
    }

    // MARK: - spatialOrder: pure window ordering

    func testSpatialOrderSingleWindow() {
        let order = MultiWindowManager.spatialOrder(frames: [CGRect(x: 0, y: 0, width: 500, height: 400)])
        XCTAssertEqual(order, [0])
    }

    func testSpatialOrderBasicTwoByTwo() {
        // 4 frames in a 2×2 grid, passed in reverse spatial order (AX coords: Y=0 at top, Y down).
        let frames: [CGRect] = [
            CGRect(x: 600, y: 200, width: 300, height: 200), // 0 → bottom-right
            CGRect(x: 100, y:   0, width: 300, height: 200), // 1 → top-left
            CGRect(x: 600, y:   0, width: 300, height: 200), // 2 → top-right
            CGRect(x: 100, y: 200, width: 300, height: 200), // 3 → bottom-left
        ]
        // Expected: top-left(1), top-right(2), bottom-left(3), bottom-right(0)
        let order = MultiWindowManager.spatialOrder(frames: frames)
        XCTAssertEqual(order, [1, 2, 3, 0])
    }

    func testSpatialOrderMacBookSixWindowsShuffled() {
        // Reproduces the ordering bug on the user's MacBook (1728 px wide, AX coords).
        // Six windows already tiled in a 3×2 grid, but submitted in a shuffled order
        // that triggered wrong slot assignment before the fix.
        // Frame values derived from tileRects(count:6, in:(0,71,1728,1013), gap:8) → AX conversion.
        let frames: [CGRect] = [
            CGRect(x: 1154, y:  41, width: 565, height: 494), // 0 → top-right
            CGRect(x:  581, y: 543, width: 565, height: 494), // 1 → bottom-center
            CGRect(x:    8, y:  41, width: 565, height: 494), // 2 → top-left
            CGRect(x: 1154, y: 543, width: 565, height: 494), // 3 → bottom-right
            CGRect(x:  581, y:  41, width: 565, height: 494), // 4 → top-center
            CGRect(x:    8, y: 543, width: 565, height: 494), // 5 → bottom-left
        ]
        let order = MultiWindowManager.spatialOrder(frames: frames)
        XCTAssertEqual(order, [2, 4, 0, 5, 1, 3],
                       "expected top-left→top-center→top-right→bottom-left→bottom-center→bottom-right")
    }

    func testSpatialOrderCoversAllIndices() {
        // Returned slice must be a permutation of the input indices — no duplicates, no missing.
        let frames: [CGRect] = [
            CGRect(x: 200, y: 100, width: 400, height: 300),
            CGRect(x: 200, y: 500, width: 400, height: 300),
            CGRect(x: 700, y: 100, width: 400, height: 300),
            CGRect(x: 700, y: 500, width: 400, height: 300),
            CGRect(x: 100, y: 900, width: 400, height: 300),
        ]
        let order = MultiWindowManager.spatialOrder(frames: frames)
        XCTAssertEqual(Set(order), Set(frames.indices))
    }

    // MARK: - CGRect screenFlipped coordinate transform

    func testScreenFlippedRoundTrip() {
        let rect = CGRect(x: 100, y: 200, width: 400, height: 300)
        XCTAssertEqual(rect.screenFlipped.screenFlipped, rect)
    }

    func testScreenFlippedNullRect() {
        XCTAssertTrue(CGRect.null.screenFlipped.isNull)
    }

    func testScreenFlippedPreservesSize() {
        let rect = CGRect(x: 50, y: 100, width: 800, height: 600)
        let flipped = rect.screenFlipped
        XCTAssertEqual(flipped.width,  rect.width)
        XCTAssertEqual(flipped.height, rect.height)
    }

    // MARK: - ScreenDetection percentage math

    func testPercentageFullyContained() {
        let pct = ScreenDetection().percentageOf(
            CGRect(x: 100, y: 100, width: 200, height: 200),
            withinFrameOfScreen: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )
        XCTAssertEqual(pct, 1.0, accuracy: 0.001)
    }

    func testPercentageHalfOverlap() {
        let pct = ScreenDetection().percentageOf(
            CGRect(x: 500, y: 0, width: 1000, height: 1000),
            withinFrameOfScreen: CGRect(x: 0, y: 0, width: 1000, height: 1000)
        )
        XCTAssertEqual(pct, 0.5, accuracy: 0.001)
    }

    func testPercentageNoOverlap() {
        let pct = ScreenDetection().percentageOf(
            CGRect(x: 600, y: 0, width: 200, height: 200),
            withinFrameOfScreen: CGRect(x: 0, y: 0, width: 500, height: 500)
        )
        XCTAssertEqual(pct, 0.0, accuracy: 0.001)
    }
}

/// Only the display geometry comes from this Mac. All window operations are recorded locally.
private final class TestWindow: AccessibilityElement {
    let appPID: pid_t
    let initialFrame: CGRect
    let number: CGWindowID?
    var minimized: Bool? = false
    var hidden: Bool? = false
    var sheet = false
    var dialog = false
    var writable = true
    var constrain: (CGRect) -> CGRect = { $0 }
    var currentFrame: CGRect
    var positions: [CGPoint] = []
    var moves: [CGRect] = []
    var raises = 0

    init(_ pid: pid_t, _ frame: CGRect, id: CGWindowID? = nil) {
        appPID = pid
        initialFrame = frame
        currentFrame = frame
        number = id
        super.init(AXUIElementCreateApplication(pid))
    }

    func info(pid: pid_t? = nil, frame: CGRect? = nil, level: CGWindowLevel = 0,
              isOnScreen: Bool = true, alpha: Double = 1) -> WindowInfo {
        WindowInfo(id: number ?? kCGNullWindowID, level: level, frame: frame ?? self.frame,
                   pid: pid ?? appPID, processName: "Test", isOnScreen: isOnScreen, alpha: alpha)
    }

    override var windowId: CGWindowID? { number }
    override func getWindowId() -> CGWindowID? {
        XCTFail("Tile All must not guess a window ID from the PID and frame")
        return nil
    }
    override var pid: pid_t? { appPID }
    override var frame: CGRect { currentFrame }
    override var canSetTileFrame: Bool { writable }
    override var size: CGSize? {
        get { currentFrame.size }
        set {
            guard let newValue else { return }
            currentFrame = constrain(CGRect(origin: currentFrame.origin, size: newValue))
        }
    }
    override var position: CGPoint? {
        get { currentFrame.origin }
        set {
            guard let newValue else { return }
            positions.append(newValue)
            currentFrame = constrain(CGRect(origin: newValue, size: currentFrame.size))
        }
    }
    override func setTileFrame(_ frame: CGRect) {
        super.setTileFrame(frame)
        moves.append(currentFrame)
    }
    override var isWindow: Bool? { true }
    override var isSheet: Bool? { sheet }
    override var isSystemDialog: Bool? { dialog }
    override var isMinimized: Bool? { minimized }
    override var isHidden: Bool? { hidden }
    override func setFrame(_ frame: CGRect, adjustSizeFirst: Bool) {
        currentFrame = frame
        moves.append(frame)
    }
    override func raise() { raises += 1 }
    override func bringToFront(force: Bool) { raises += 1 }
}

private final class RecordingMenu: NSMenu {
    var locations: [CGPoint] = []

    override func popUp(positioning item: NSMenuItem?, at location: NSPoint, in view: NSView?) -> Bool {
        XCTAssertNil(view, "Locations must use global screen coordinates")
        locations.append(location)
        return true
    }
}

private final class ReviewDelegate: AppDelegate {
    var review: ([CGWindowID]) -> Bool = { _ in false }

    override func confirmTiling(on screen: NSScreen, targets: [MultiWindowManager.TileTarget]) -> Bool {
        review(targets.map { $0.info.id })
    }
}

@MainActor
final class GridSnapMenuTests: XCTestCase {
    private let firstPID: pid_t = 100_000_001
    private let secondPID: pid_t = 100_000_002

    func testStatusItemIsSingleAndReopensAtPointerOnEachDisplay() throws {
        let delegate = AppDelegate()
        XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true))
        delegate.installStatusItem()
        let item = try XCTUnwrap(delegate.statusItem)
        defer { NSStatusBar.system.removeStatusItem(item) }
        delegate.installStatusItem()
        XCTAssertTrue(item === delegate.statusItem)
        XCTAssertEqual(item.autosaveName, "GridSnap")
        XCTAssertNotNil(item.button?.image)
        XCTAssertEqual(item.button?.accessibilityLabel(), "GridSnap")
        XCTAssertNotNil(item.menu?.item(withTitle: "Tile All Apps"))

        let recorder = RecordingMenu()
        item.menu = recorder
        let points = NSScreen.screens.map { $0.visibleFrame.centerPoint }
        XCTAssertFalse(points.isEmpty)
        for point in points {
            delegate.windowAccess.mouseLocation = { point }
            XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
        }
        XCTAssertEqual(recorder.locations, points)
    }

    private func performTileAll(_ windows: [TestWindow], records: [WindowInfo], on screen: NSScreen) throws {
        let delegate = AppDelegate()
        delegate.windowAccess = WindowAccess(
            mouseLocation: { screen.visibleFrame.centerPoint },
            windows: { windows },
            onScreenWindows: { records },
            activate: { _ in XCTFail("Tile All must not activate an entire application") }
        )
        let menu = delegate.makeMenu()
        let command = try XCTUnwrap(menu.item(withTitle: "Tile All Apps"))
        XCTAssertNil(command.submenu)
        menu.performActionForItem(at: menu.index(of: command))
    }

    func testTileAllAppsMakesOneGridOnPointerDisplay() throws {
        XCTAssertFalse(NSScreen.screens.isEmpty)
        for screen in NSScreen.screens {
            let visible = screen.visibleFrame
            let frame = CGRect(x: visible.midX - 200, y: visible.midY - 60, width: 180, height: 120).screenFlipped
            let left = TestWindow(firstPID, frame, id: 1)
            let middle = TestWindow(secondPID, frame.offsetBy(dx: 100, dy: 0), id: 2)
            let right = TestWindow(firstPID, frame.offsetBy(dx: 200, dy: 0), id: 3)
            let minimized = TestWindow(firstPID, frame, id: 4)
            minimized.minimized = true
            let hidden = TestWindow(100_000_003, frame, id: 5)
            hidden.hidden = true
            let sheet = TestWindow(firstPID, frame, id: 6)
            sheet.sheet = true
            let dialog = TestWindow(firstPID, frame, id: 7)
            dialog.dialog = true
            let tiny = TestWindow(secondPID, frame.insetBy(dx: 50, dy: 0), id: 8)
            var excluded = [minimized, hidden, sheet, dialog, tiny, TestWindow(firstPID, .null, id: 9)]
            for (index, other) in NSScreen.screens.enumerated() where other != screen {
                excluded.append(TestWindow(secondPID, other.visibleFrame.screenFlipped, id: CGWindowID(10 + index)))
            }
            let windows = [right, left, middle] + excluded
            try performTileAll(windows, records: windows.map { $0.info() }, on: screen)

            let inputs = [left, middle, right].map { AdaptiveLayout.Item(id: $0.number!, frame: $0.initialFrame) }
            let expected = try XCTUnwrap(AdaptiveLayout.plan(inputs, in: visible.screenFlipped))
            XCTAssertEqual(expected.count, 3)
            for window in [left, middle, right] {
                XCTAssertEqual(window.moves, [try XCTUnwrap(expected[window.number!])])
                XCTAssertEqual(window.raises, 1)
            }
            XCTAssertTrue(excluded.allSatisfy { $0.moves.isEmpty && $0.raises == 0 })
        }
    }

    func testTileAllIncludesCoveredWindowsButSkipsIdenticalOffSpaceTwins() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let front = TestWindow(firstPID, frame, id: 1)
        let covered = TestWindow(secondPID, frame, id: 2)
        let otherSpace = TestWindow(firstPID, frame, id: 3)
        let offScreen = TestWindow(secondPID, frame, id: 4)
        // Same bounds and owners. Only the first two IDs are on the current Space.
        try performTileAll([front, otherSpace, offScreen, covered],
                           records: [front.info(), covered.info(), offScreen.info(isOnScreen: false)], on: screen)
        let a = try XCTUnwrap(front.moves.first)
        let b = try XCTUnwrap(covered.moves.first)
        XCTAssertFalse(a.intersects(b))
        XCTAssertEqual([front.raises, covered.raises], [1, 1])
        XCTAssertTrue([otherSpace, offScreen].allSatisfy { $0.moves.isEmpty && $0.raises == 0 })
    }

    func testTileAllRejectsUnmatchedOrAmbiguousWindowIdentities() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let missing = TestWindow(firstPID, frame)
        let zero = TestWindow(firstPID, frame, id: kCGNullWindowID)
        let wrongOwner = TestWindow(firstPID, frame, id: 1)
        let stale = TestWindow(firstPID, frame, id: 2)
        let duplicateCG = TestWindow(firstPID, frame, id: 3)
        let duplicateAX = TestWindow(firstPID, frame, id: 4)
        let twin = TestWindow(firstPID, frame, id: 4)
        let windows = [missing, zero, wrongOwner, stale, duplicateCG, duplicateAX, twin]
        let records = [
            TestWindow(firstPID, frame, id: 99).info(), zero.info(), wrongOwner.info(pid: secondPID),
            stale.info(frame: frame.offsetBy(dx: 50, dy: 0)), duplicateCG.info(), duplicateCG.info(), twin.info()
        ]
        try performTileAll(windows, records: records, on: screen)
        XCTAssertTrue(windows.allSatisfy { $0.moves.isEmpty && $0.raises == 0 })
    }

    func testTileAllSkipsUnknownVisibilityTransparentAndNonstandardLayers() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let hiddenUnknown = TestWindow(firstPID, frame, id: 1)
        hiddenUnknown.hidden = nil
        let minimizedUnknown = TestWindow(secondPID, frame, id: 2)
        minimizedUnknown.minimized = nil
        let transparent = TestWindow(firstPID, frame, id: 3)
        let floating = TestWindow(secondPID, frame, id: 4)
        let windows = [hiddenUnknown, minimizedUnknown, transparent, floating]
        let records = [hiddenUnknown.info(), minimizedUnknown.info(), transparent.info(alpha: 0), floating.info(level: 3)]
        try performTileAll(windows, records: records, on: screen)
        XCTAssertTrue(windows.allSatisfy { $0.moves.isEmpty && $0.raises == 0 })
    }

    func testTileAndCascadeMenusStillTargetOnlySelectedApp() throws {
        let visible = try XCTUnwrap(NSScreen.screens.first).visibleFrame
        let selected = TestWindow(firstPID, visible.screenFlipped)
        let other = TestWindow(secondPID, visible.screenFlipped)
        var activated: [pid_t] = []
        let delegate = AppDelegate()
        delegate.windowAccess = WindowAccess(
            mouseLocation: { visible.centerPoint },
            windows: { [selected, other] },
            onScreenWindows: {
                XCTFail("Single-app commands use their existing filtering")
                return []
            },
            activate: { activated.append($0) }
        )
        let menu = delegate.makeMenu()
        let cascade = try XCTUnwrap(menu.item(withTitle: "Cascade")?.submenu)
        cascade.delegate?.menuNeedsUpdate?(cascade)
        XCTAssertEqual(cascade.items.count, 2)
        XCTAssertNotNil(menu.item(withTitle: "Quit"))
        let tile = try XCTUnwrap(menu.item(withTitle: "Tile")?.submenu)
        tile.delegate?.menuNeedsUpdate?(tile)
        let index = try XCTUnwrap(tile.items.firstIndex { ($0.representedObject as? NSNumber)?.int32Value == firstPID })
        tile.performActionForItem(at: index)

        XCTAssertEqual(selected.moves, [visible.screenFlipped])
        XCTAssertTrue(other.moves.isEmpty)
        XCTAssertEqual(activated, [firstPID])
        let otherIndex = try XCTUnwrap(cascade.items.firstIndex { ($0.representedObject as? NSNumber)?.int32Value == secondPID })
        cascade.performActionForItem(at: otherIndex)
        XCTAssertEqual(other.moves.count, 1)
        XCTAssertEqual(selected.moves.count, 1)
    }

    func testTileAllAppsWithoutOnScreenRecordsDoesNothing() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = TestWindow(firstPID, screen.visibleFrame.screenFlipped, id: 1)
        try performTileAll([window], records: [], on: screen)
        XCTAssertTrue(window.moves.isEmpty)
        XCTAssertEqual(window.raises, 0)
    }

    func testReviewCanCancelOrConfirmTheSameTwoAppGrid() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let first = TestWindow(firstPID, frame, id: 51)
        let covered = TestWindow(secondPID, frame, id: 52)
        let offSpace = TestWindow(secondPID, frame, id: 53)
        let delegate = ReviewDelegate()
        delegate.windowAccess = WindowAccess(
            mouseLocation: { screen.visibleFrame.centerPoint },
            windows: { [first, covered, offSpace] },
            onScreenWindows: { [first.info(), covered.info()] },
            activate: { _ in XCTFail("Unexpected app activation") }
        )
        var reviews = 0
        delegate.review = { ids in
            XCTAssertEqual(ids.sorted(), [51, 52])
            XCTAssertTrue(first.moves.isEmpty && covered.moves.isEmpty)
            reviews += 1
            return reviews == 2
        }
        let menu = delegate.makeMenu()
        let command = try XCTUnwrap(menu.item(withTitle: "Review Tile All Apps…"))
        menu.performActionForItem(at: menu.index(of: command))
        XCTAssertEqual(reviews, 1)
        XCTAssertTrue(first.moves.isEmpty && covered.moves.isEmpty)
        menu.performActionForItem(at: menu.index(of: command))
        XCTAssertEqual(reviews, 2)
        XCTAssertEqual(first.moves.count, 1)
        XCTAssertEqual(covered.moves.count, 1)
        XCTAssertTrue(offSpace.moves.isEmpty)
    }

    func testReviewRejectsSpaceSwitchToAnotherWindowOfSameApp() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let original = TestWindow(firstPID, frame, id: 61)
        let replacement = TestWindow(firstPID, frame, id: 62)
        var visible = original
        let access = WindowAccess(
            mouseLocation: { screen.visibleFrame.centerPoint },
            windows: { [original, replacement] },
            onScreenWindows: { [visible.info()] }
        )
        MultiWindowManager.tileAllWindowsOnScreen(access: access) { _, targets in
            XCTAssertEqual(targets.map { $0.info.id }, [61])
            visible = replacement
            return true
        }
        XCTAssertTrue(visible === replacement)
        XCTAssertTrue(original.moves.isEmpty && replacement.moves.isEmpty)
        XCTAssertEqual(original.raises + replacement.raises, 0)
    }

    func testTileAllRechecksOnScreenIdentityBeforeMoving() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = TestWindow(firstPID, screen.visibleFrame.screenFlipped, id: 71)
        var scans = 0
        let access = WindowAccess(
            mouseLocation: { screen.visibleFrame.centerPoint },
            windows: { [window] },
            onScreenWindows: {
                scans += 1
                return scans == 1 ? [window.info()] : []
            }
        )
        MultiWindowManager.tileAllWindowsOnScreen(access: access)
        XCTAssertGreaterThan(scans, 1)
        XCTAssertTrue(window.moves.isEmpty)
        XCTAssertEqual(window.raises, 0)
    }

    func testTileAllStopsIfNextWindowLeavesDuringLayout() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.insetBy(dx: 100, dy: 100).screenFlipped
        let left = TestWindow(firstPID, frame, id: 73)
        let right = TestWindow(secondPID, frame.offsetBy(dx: 25, dy: 0), id: 74)
        let access = WindowAccess(
            mouseLocation: { screen.visibleFrame.centerPoint },
            windows: { [left, right] },
            onScreenWindows: { left.moves.isEmpty ? [left.info(), right.info()] : [left.info()] }
        )
        XCTAssertEqual(MultiWindowManager.tileAllWindowsOnScreen(access: access), .changed)
        XCTAssertEqual(left.moves.count, 2)
        XCTAssertEqual(left.frame, left.initialFrame)
        XCTAssertTrue(right.moves.isEmpty)
        XCTAssertEqual(right.raises, 0)
    }

    func testTileAllDoesNotDefaultToMainDisplayForUnknownGeometry() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let offscreen = CGRect(x: -1_000_000, y: -1_000_000, width: 500, height: 500)
        let window = TestWindow(firstPID, offscreen, id: 81)
        try performTileAll([window], records: [window.info()], on: screen)
        XCTAssertTrue(window.moves.isEmpty)
        let access = WindowAccess(mouseLocation: { offscreen.origin }, windows: {
            XCTFail("The pointer must identify the display before enumerating windows")
            return []
        })
        MultiWindowManager.tileAllWindowsOnScreen(access: access)
    }

    private func desktop(_ screen: NSScreen, _ windows: [TestWindow]) -> WindowAccess {
        WindowAccess(mouseLocation: { screen.visibleFrame.centerPoint }, windows: { windows },
                     onScreenWindows: { windows.map { $0.info() } },
                     activate: { _ in XCTFail("Unexpected app activation") })
    }

    func testTileAllRefusesFixedWindowBeforeMovingOthers() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let a = TestWindow(firstPID, screen.visibleFrame.screenFlipped, id: 91)
        let b = TestWindow(secondPID, a.frame, id: 92)
        b.writable = false
        let failure = MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [a, b]))
        XCTAssertEqual(failure, .fixed)
        XCTAssertTrue(a.moves.isEmpty && b.moves.isEmpty)
    }

    func testTileAllDeclinesImpossibleCountWithoutWrites() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let count = Int(frame.width * frame.height / (360 * 240)) + 1
        let windows = (1...count).map { TestWindow(firstPID, frame, id: CGWindowID($0)) }
        XCTAssertEqual(MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, windows)), .noFit)
        XCTAssertTrue(windows.allSatisfy { $0.moves.isEmpty && $0.raises == 0 })
    }

    func testTileAllLearnsAnEnforcedWidthAndRetriesWithoutOverlap() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        try XCTSkipUnless(frame.width >= 1000 && frame.width > frame.height)
        let left = TestWindow(firstPID, frame, id: 91)
        let right = TestWindow(secondPID, frame, id: 92)
        let required = ceil(frame.width * 0.55)
        right.constrain = { request in
            var result = request
            result.size.width = max(required, request.width)
            return result
        }
        XCTAssertNil(MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [left, right])))
        XCTAssertGreaterThanOrEqual(right.frame.width, required)
        XCTAssertEqual(right.frame.minX - left.frame.maxX, 8)
        XCTAssertTrue(frame.contains(left.frame) && frame.contains(right.frame))
        XCTAssertEqual(right.moves.count, 3, "Initial placement, restore, adjusted placement")
    }

    func testRefusedPositionRestoresEarlierMovesAndReturnsFailure() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped.insetBy(dx: 30, dy: 30)
        let a = TestWindow(firstPID, frame, id: 91)
        let b = TestWindow(secondPID, frame, id: 92)
        b.constrain = { _ in frame }
        let failure = MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [a, b]))
        XCTAssertNotNil(failure)
        XCTAssertEqual(a.frame, frame)
        XCTAssertEqual(b.frame, frame)
    }

    func testConflictingMinimumSizesStopAfterOneRetryAndRestoreBothWindows() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let a = TestWindow(firstPID, frame, id: 104)
        let b = TestWindow(secondPID, frame, id: 105)
        for window in [a, b] {
            window.constrain = { request in
                let size = CGSize(width: max(frame.width * 0.7, request.width),
                                  height: max(frame.height * 0.7, request.height))
                return CGRect(origin: request.origin, size: size)
            }
        }
        let failure = MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [a, b]))
        XCTAssertEqual(failure, .refused)
        XCTAssertEqual(a.frame, frame)
        XCTAssertEqual(b.frame, frame)
        XCTAssertLessThanOrEqual(a.moves.count, 4)
        XCTAssertLessThanOrEqual(b.moves.count, 2)
        XCTAssertTrue(b.positions.allSatisfy { $0 == frame.origin }, "Never move an oversized pane across displays")
    }

    func testSmallerCharacterGridInsideSlotIsAccepted() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let window = TestWindow(firstPID, frame, id: 93)
        window.constrain = { CGRect(origin: $0.origin, size: CGSize(width: $0.width - 7, height: $0.height - 13)) }
        XCTAssertNil(MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [window])))
        XCTAssertEqual(window.moves.count, 1)
        XCTAssertTrue(frame.contains(window.frame))
    }

    func testDelayedResizeIsReportedAndUnchangedPeerRestored() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = screen.visibleFrame.screenFlipped
        let a = TestWindow(firstPID, frame, id: 101)
        let b = TestWindow(secondPID, frame, id: 102)
        b.constrain = { request in
            a.currentFrame = frame.insetBy(dx: 5, dy: 5)
            return request
        }
        XCTAssertEqual(MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [a, b])), .changed)
        XCTAssertEqual(b.frame, b.initialFrame)
        XCTAssertEqual(a.frame, frame.insetBy(dx: 5, dy: 5), "Don't overwrite a later change")
    }

    func testRefusedResizeInsideALargerSlotIsReported() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let initial = screen.visibleFrame.screenFlipped.insetBy(dx: 60, dy: 60)
        let window = TestWindow(firstPID, initial, id: 103)
        window.constrain = { _ in initial }
        XCTAssertEqual(MultiWindowManager.tileAllWindowsOnScreen(access: desktop(screen, [window])), .refused)
        XCTAssertEqual(window.raises, 0)
    }
}
