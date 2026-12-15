import CoreGraphics
import Testing

@testable import FeatureAIReview

struct ZoomableDiagramTests {
    @Test func aLargeDiagramIsFittedSmallerThanTheOldScrollingLimit() {
        let fit = ZoomableDiagramView.fit(CGSize(width: 4000, height: 1000), in: CGSize(width: 1000, height: 600))
        #expect(fit == 0.25)
    }

    @Test func aSmallDiagramGrowsOnlyALittleAndAHugeOneStopsAtTheSmallestZoom() {
        #expect(ZoomableDiagramView.fit(CGSize(width: 100, height: 100), in: CGSize(width: 1000, height: 600)) == 1.3)
        #expect(
            ZoomableDiagramView.fit(CGSize(width: 100_000, height: 100), in: CGSize(width: 1000, height: 600))
                == ZoomableDiagramView.zoomRange.lowerBound)
    }

    @Test func zoomingKeepsThePointUnderTheAnchorInPlace() {
        // At offset (100, 50), the anchor (200, 100) shows the diagram's point (300, 150) at the old scale.
        let next = ZoomableDiagramView.offset(
            keeping: CGPoint(x: 200, y: 100), from: CGPoint(x: 100, y: 50), ratio: 2)
        #expect(next == CGPoint(x: 400, y: 200))
        // Zooming out near the top left never scrolls before the start.
        #expect(
            ZoomableDiagramView.offset(keeping: CGPoint(x: 200, y: 100), from: .zero, ratio: 0.5)
                == CGPoint(x: 0, y: 0))
    }
}
