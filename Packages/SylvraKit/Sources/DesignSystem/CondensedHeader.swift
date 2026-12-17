import SwiftUI

extension EnvironmentValues {
    /// The pull request column's header is condensed while its tab content is scrolled: slots in it (the AI
    /// summary) show only their essentials.
    @Entry public var isHeaderCondensed = false
    /// Brings the full header back (scrolls the tab content to its top); `nil` outside a condensing header.
    @Entry public var expandHeader: ExpandHeaderAction?
}

/// Brings a condensed header back, like `OpenURLAction`. Always equal: the action stays the same for a header,
/// so views reading it aren't redrawn whenever the header is.
public struct ExpandHeaderAction: Equatable {
    private let action: @MainActor () -> Void

    public init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    @MainActor public func callAsFunction() { action() }

    public static func == (lhs: Self, rhs: Self) -> Bool { true }
}
