// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest
import SwiftUI

final class SharedUITests: XCTestCase {

    // MARK: - segmentWidths

    func testSegmentWidths_areInProportion_andFillTheBar() {
        let widths = segmentWidths(values: [60, 30, 10], in: 204, gap: 2, minimum: 4)
        XCTAssertEqual(widths, [120, 60, 20])                       // 200 pt left after two gaps
        XCTAssertEqual(widths.reduce(0, +) + 2 * 2, 204, accuracy: 0.001)
    }

    func testSegmentWidths_aSliverStillGetsTheMinimum_takenFromTheOthers() {
        // 1 in 1,000 of 198 pt would be a fifth of a point.
        let widths = segmentWidths(values: [999, 1], in: 200, gap: 2, minimum: 4)
        XCTAssertEqual(widths[1], 4)
        XCTAssertEqual(widths[0], 194, accuracy: 0.001)
        XCTAssertEqual(widths.reduce(0, +) + 2, 200, accuracy: 0.001)
    }

    func testSegmentWidths_raisingTheSlivers_canPushAnotherPartBelowTheMinimum() {
        // Of 100 pt the second part gets 4.1 pt at first. Once the two slivers have been
        // raised to 4 pt each, its share of what is left is 3.8 pt, so it is raised as well.
        let widths = segmentWidths(values: [1000, 43, 1, 1], in: 106, gap: 2, minimum: 4)
        XCTAssertEqual(widths[0], 88, accuracy: 0.001)
        XCTAssertEqual(Array(widths[1...]), [4, 4, 4])
        XCTAssertEqual(widths.reduce(0, +) + 3 * 2, 106, accuracy: 0.001)
    }

    func testSegmentWidths_zeroValues_takeNoRoom_andNoGap() {
        let widths = segmentWidths(values: [50, 0, 50], in: 102, gap: 2, minimum: 4)
        XCTAssertEqual(widths, [50, 0, 50])
    }

    func testSegmentWidths_tooNarrowForTheMinimum_sharesEqually() {
        let widths = segmentWidths(values: [90, 5, 5], in: 13, gap: 2, minimum: 4)
        XCTAssertEqual(widths, [3, 3, 3])
    }

    func testSegmentWidths_nothingToShow_isAllZero() {
        XCTAssertEqual(segmentWidths(values: [], in: 100, gap: 2, minimum: 4), [])
        XCTAssertEqual(segmentWidths(values: [0, 0], in: 100, gap: 2, minimum: 4), [0, 0])
        XCTAssertEqual(segmentWidths(values: [5, 5], in: 0, gap: 2, minimum: 4), [0, 0])
    }

    // MARK: - formatShare

    func testFormatShare_roundsToWholePercent() {
        XCTAssertEqual(formatShare(374, of: 393), "95%")
        XCTAssertEqual(formatShare(1, of: 3), "33%")
        XCTAssertEqual(formatShare(5, of: 5), "100%")
    }

    func testFormatShare_neverRoundsSomethingToNothing_orAlmostAllToAll() {
        XCTAssertEqual(formatShare(1, of: 1000), "<1%")
        XCTAssertEqual(formatShare(999, of: 1000), ">99%")
        XCTAssertEqual(formatShare(0, of: 1000), "0%")
        XCTAssertEqual(formatShare(5, of: 0), "0%")
    }

    // MARK: - modelSwatchColor

    func testModelColors_everyFamilyHasItsOwn_inBothAppearances() {
        let families = ["Opus 5.5", "Sonnet 5.5", "Haiku 5.5", "Fable 5.2", "Mythos 5.2", "something else"]
        for scheme in [ColorScheme.light, .dark] {
            let colors = families.map { modelSwatchColor($0, scheme: scheme) }
            for i in colors.indices {
                for j in colors.indices where j > i {
                    XCTAssertNotEqual(colors[i], colors[j], "\(families[i]) and \(families[j]) in \(scheme)")
                }
            }
        }
    }

    func testModelColors_followTheFamily_notTheVersion() {
        XCTAssertEqual(modelSwatchColor("Opus 4.6", scheme: .dark), modelSwatchColor("Opus 5.5", scheme: .dark))
        XCTAssertEqual(modelSwatchColor("OPUS", scheme: .light),    modelSwatchColor("opus", scheme: .light))
    }

    func testModelColors_differBetweenAppearances() {
        XCTAssertNotEqual(modelSwatchColor("Fable 5.2", scheme: .light), modelSwatchColor("Fable 5.2", scheme: .dark))
    }
}
