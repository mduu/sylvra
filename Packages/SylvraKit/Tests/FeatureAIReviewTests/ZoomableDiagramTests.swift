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
        let large = CGSize(width: 2000, height: 1000)
        let viewport = CGSize(width: 800, height: 600)
        // At offset (100, 50), the anchor (200, 100) shows the diagram's point (300, 150) at scale 1.
        let next = ZoomableDiagramView.offset(
            keeping: CGPoint(x: 200, y: 100), from: CGPoint(x: 100, y: 50), zoom: (1, 2), size: large,
            viewport: viewport)
        #expect(next == CGPoint(x: 400, y: 200))
        // Zooming out near the top left never scrolls before the start.
        #expect(
            ZoomableDiagramView.offset(
                keeping: CGPoint(x: 200, y: 100), from: .zero, zoom: (1, 0.5), size: large, viewport: viewport)
                == .zero)
    }

    @Test func zoomingACenteredDiagramTakesItsMarginIntoAccount() {
        // 400 wide at scale 1 in 800: 200 margin on each side; the anchor at 300 shows the diagram's x 100.
        let next = ZoomableDiagramView.offset(
            keeping: CGPoint(x: 300, y: 0), from: .zero, zoom: (1, 4), size: CGSize(width: 400, height: 100),
            viewport: CGSize(width: 800, height: 600))
        // At scale 4 (1600 wide, no margin) x 100 is at 400; keeping it under the anchor scrolls to 100.
        #expect(next.x == 100)
    }
}
