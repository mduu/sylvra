import Foundation

/// When the PR column's header condenses to a line while the tab content scrolls, and when it comes back.
enum HeaderCondensing {
    /// Scrolled this far down, the header condenses.
    static let condenseOffset: CGFloat = 40
    /// Back up this close to the top, the full header returns. The gap keeps it from flickering on the edge.
    static let expandOffset: CGFloat = 8
    /// Scroll room left over once condensing has freed its height.
    static let reserve: CGFloat = 80

    /// `freedHeight`: how much shorter the condensed header is (measured). Content that scrolls less than that
    /// would bounce: the taller viewport pulls it back to the top, the header returns and condenses again.
    static func isCondensed(
        offset: CGFloat, scrollableDistance: CGFloat, freedHeight: CGFloat, wasCondensed: Bool
    ) -> Bool {
        if offset < expandOffset { return false }
        if wasCondensed { return true }
        return offset > condenseOffset && scrollableDistance > freedHeight + reserve
    }
}
