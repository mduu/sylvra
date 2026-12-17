import Foundation
import Testing

@testable import FeaturePullRequest

struct HeaderCondensingTests {
    @Test func condensesOnceScrolledDownAndReturnsAtTheTop() {
        func condensed(_ offset: CGFloat, was: Bool) -> Bool {
            HeaderCondensing.isCondensed(offset: offset, scrollableDistance: 2000, freedHeight: 300, wasCondensed: was)
        }
        #expect(!condensed(20, was: false))
        #expect(condensed(60, was: false))
        // Between the two thresholds it stays as it is, so it doesn't flicker on the edge.
        #expect(condensed(20, was: true))
        #expect(!condensed(4, was: true))
    }

    /// Content that scrolls less than condensing frees would bounce back to the top and condense again.
    @Test func keepsTheFullHeaderWhenTheContentWouldBounce() {
        // A tall header (expanded summary, large text) frees more than a fixed threshold would allow for.
        #expect(
            !HeaderCondensing.isCondensed(offset: 120, scrollableDistance: 450, freedHeight: 520, wasCondensed: false))
        #expect(
            HeaderCondensing.isCondensed(offset: 120, scrollableDistance: 700, freedHeight: 520, wasCondensed: false))
    }
}
