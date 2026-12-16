import Cocoa
import XCTest
@testable import GridSnap

final class AdaptiveLayoutTests: XCTestCase {
    private typealias Item = AdaptiveLayout.Item
    private let dell = CGRect(x: 1728, y: 30, width: 2560, height: 1410)
    private let portrait = CGRect(x: -1080, y: -420, width: 1080, height: 1890)

    // Coincident source frames deliberately force a stable identity tie-break.
    private func windows(_ count: Int, in bounds: CGRect) -> [Item] {
        (0..<count).map { Item(id: CGWindowID($0 + 1), frame: bounds) }
    }

    func testWideShortWindowsOnDellReturnToEqualColumns() throws {
        let top = CGRect(x: 1728, y: 30, width: 2560, height: 704)
        let items = [Item(id: 1, frame: top), Item(id: 2, frame: top.offsetBy(dx: 0, dy: 706))]
        let plan = try XCTUnwrap(AdaptiveLayout.plan(items, in: dell))
        XCTAssertEqual(plan.values.sorted { $0.minX < $1.minX }, [
            CGRect(x: 1736, y: 38, width: 1268, height: 1394),
            CGRect(x: 3012, y: 38, width: 1268, height: 1394)
        ])
    }

    func testPortraitPairStacksWithinVisibleFrame() throws {
        let plan = try XCTUnwrap(AdaptiveLayout.plan(windows(2, in: portrait), in: portrait))
        let tiles = plan.values.sorted { $0.minY < $1.minY }
        XCTAssertEqual(tiles.count, 2)
        let top = try XCTUnwrap(tiles.first)
        let bottom = try XCTUnwrap(tiles.last)
        XCTAssertEqual(top.width, portrait.width - 16)
        XCTAssertEqual(top.minX, bottom.minX)
        XCTAssertEqual(top.height, bottom.height, accuracy: 1)
        XCTAssertEqual(bottom.minY - top.maxY, 8)
    }

    func testSpatialOrderBeatsWindowIDsAndEnumerationOrder() throws {
        let left = Item(id: 29, frame: CGRect(x: 1800, y: 700, width: 500, height: 400))
        let right = Item(id: 8, frame: CGRect(x: 2900, y: 50, width: 700, height: 400))
        let plan = try XCTUnwrap(AdaptiveLayout.plan([right, left], in: dell))
        XCTAssertEqual(AdaptiveLayout.plan([left, right], in: dell), plan)
        XCTAssertLessThan(try XCTUnwrap(plan[left.id]).maxX, try XCTUnwrap(plan[right.id]).minX)
    }

    func testUltraWideFavorsThreeColumnsAndNarrowDisplayCanUseRows() throws {
        let wide = CGRect(x: 0, y: 0, width: 3440, height: 1440)
        let columns = try XCTUnwrap(AdaptiveLayout.plan(windows(3, in: wide), in: wide))
        XCTAssertTrue(columns.values.allSatisfy { $0.height == 1424 && $0.width == 1136 })
        // Two usable widths fit exactly, but would leave no space for a gutter.
        let small = CGRect(x: 0, y: 0, width: 720, height: 500)
        let rows = try XCTUnwrap(AdaptiveLayout.plan(windows(2, in: small), in: small))
        XCTAssertTrue(rows.values.allSatisfy { $0.width == 708 && $0.height == 241 })
    }

    func testThreeOnDellHaveOneTallLeftPaneAndTwoStackedRightPanes() throws {
        let plan = try XCTUnwrap(AdaptiveLayout.plan(windows(3, in: dell), in: dell))
        let left = try XCTUnwrap(plan.values.min { $0.minX < $1.minX })
        let right = plan.values.filter { $0.minX == left.maxX + 8 }.sorted { $0.minY < $1.minY }
        XCTAssertEqual(left.height, dell.height - 16)
        XCTAssertEqual(right.count, 2)
        let top = try XCTUnwrap(right.first)
        let bottom = try XCTUnwrap(right.last)
        XCTAssertEqual(top.minY, left.minY)
        XCTAssertEqual(bottom.maxY, left.maxY)
        XCTAssertEqual(bottom.minY - top.maxY, 8)
        XCTAssertEqual(top.width, bottom.width)
    }

    func testFourThroughSixUseBothRowsWithoutEmptyCells() throws {
        for counts in [[2, 2], [2, 3], [3, 3]] {
            let items = windows(counts.reduce(0, +), in: dell)
            let plan = try XCTUnwrap(AdaptiveLayout.plan(items, in: dell))
            let rows = Dictionary(grouping: plan.values, by: \.minY).sorted { $0.key < $1.key }
            XCTAssertEqual(rows.map { $0.value.count }, counts)
            for (_, row) in rows {
                let tiles = row.sorted { $0.minX < $1.minX }
                XCTAssertEqual(tiles.first?.minX, dell.minX + 8)
                XCTAssertEqual(tiles.last?.maxX, dell.maxX - 8)
                for (left, right) in zip(tiles, tiles.dropFirst()) {
                    XCTAssertEqual(right.minX - left.maxX, 8)
                    XCTAssertEqual(left.width, right.width, accuracy: 1)
                }
            }
        }
    }

    func testBoundsSpacingAndStableAssignmentAcrossDisplays() throws {
        let cases = [
            (dell, 16), (portrait, 12),
            (CGRect(x: 0, y: 33, width: 1728, height: 1084), 12),
            (CGRect(x: -905.5, y: 42.75, width: 1023.5, height: 767.5), 6)
        ]
        for (bounds, limit) in cases {
            for count in 1...limit {
                let context = "\(count) windows in \(bounds)"
                let items = windows(count, in: bounds)
                let plan = try XCTUnwrap(AdaptiveLayout.plan(items, in: bounds), context)
                XCTAssertEqual(Set(plan.keys), Set(items.map(\.id)), context)
                XCTAssertEqual(AdaptiveLayout.plan(Array(items.reversed()), in: bounds), plan, context)
                let placed = plan.map { Item(id: $0.key, frame: $0.value) }
                XCTAssertEqual(AdaptiveLayout.plan(placed, in: bounds), plan, context)
                for (id, a) in plan {
                    XCTAssertTrue(bounds.contains(a), context)
                    XCTAssertGreaterThanOrEqual(a.width, 360, context)
                    XCTAssertGreaterThanOrEqual(a.height, 240, context)
                    for (otherID, b) in plan where otherID > id {
                        let dx = max(a.minX - b.maxX, b.minX - a.maxX)
                        let dy = max(a.minY - b.maxY, b.minY - a.maxY)
                        XCTAssertGreaterThanOrEqual(max(dx, dy), 4, context)
                    }
                }
            }
        }
    }

    func testMinimumBelongsToItsWindowAndChangesTheSplit() throws {
        let items = [
            Item(id: 9, frame: dell, minimum: CGSize(width: 900, height: 900)),
            Item(id: 42, frame: dell, minimum: CGSize(width: 1500, height: 900))
        ]
        let plan = try XCTUnwrap(AdaptiveLayout.plan(items, in: dell))
        let narrow = try XCTUnwrap(plan[9])
        let wide = try XCTUnwrap(plan[42])
        XCTAssertGreaterThanOrEqual(narrow.width, 900)
        XCTAssertGreaterThanOrEqual(wide.width, 1500)
        XCTAssertEqual(wide.height, narrow.height)
        XCTAssertTrue(dell.contains(wide) && dell.contains(narrow))
        XCTAssertFalse(narrow.intersects(wide))
    }

    func testTightGuttersAndImpossibleLayouts() throws {
        let small = CGRect(x: -800, y: 30, width: 732, height: 480)
        let pair = windows(2, in: small)
        let plan = try XCTUnwrap(AdaptiveLayout.plan(pair, in: small))
        XCTAssertTrue(plan.values.allSatisfy { $0.width >= 360 && small.contains($0) })
        XCTAssertNil(AdaptiveLayout.plan(pair, in: CGRect(x: 0, y: 0, width: 700, height: 450)))
        let oversized = pair.map { Item(id: $0.id, frame: $0.frame, minimum: CGSize(width: 1400, height: 800)) }
        XCTAssertNil(AdaptiveLayout.plan(oversized, in: dell))
        XCTAssertNil(AdaptiveLayout.plan(pair, in: .zero))
        XCTAssertEqual(AdaptiveLayout.plan([], in: dell), [:])
    }
}
