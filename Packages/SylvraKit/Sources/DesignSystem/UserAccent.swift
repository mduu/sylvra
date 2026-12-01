import SwiftUI

/// The user accent: green to turquoise, for what the user writes — questions to the AI, comments, the inputs they
/// write them in. Next to the AI accent it shows at a glance who said what (see specs/ux.md §3.1).
public enum UserAccent {
    public static let colors: [Color] = [SylvraColor.userAccentStart, SylvraColor.userAccentEnd]

    /// Thin border around the user's own text and inputs.
    public static var border: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Background of a bubble with the user's own text.
    public static var bubbleBackground: LinearGradient {
        LinearGradient(
            colors: [colors[0].opacity(0.16), colors[1].opacity(0.10)], startPoint: .topLeading,
            endPoint: .bottomTrailing)
    }
}

extension AIAccent {
    /// Thin border around AI output (chat answers): the accent colors without gold, which marks the focus.
    public static var outline: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension View {
    /// Marks AI output with a thin border in the AI gradient.
    public func aiOutline(cornerRadius: CGFloat) -> some View {
        overlay { RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(AIAccent.outline.opacity(0.75)) }
    }

    /// Marks the user's own text with a thin border in the user gradient; clearer while it has the focus.
    public func userOutline(cornerRadius: CGFloat, isFocused: Bool = false) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(UserAccent.border.opacity(isFocused ? 1 : 0.6), lineWidth: isFocused ? 1.5 : 1)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }

    /// A field the user writes into (a plain `TextField` or a `TextEditor` without its own background): the text
    /// background and the user outline.
    public func userInputField(cornerRadius: CGFloat = 6, isFocused: Bool = false) -> some View {
        background(.background, in: RoundedRectangle(cornerRadius: cornerRadius))
            .userOutline(cornerRadius: cornerRadius, isFocused: isFocused)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        Text("Why does the retry back off exponentially?")
            .padding(10)
            .background(UserAccent.bubbleBackground, in: RoundedRectangle(cornerRadius: 14))
            .userOutline(cornerRadius: 14)
            .frame(maxWidth: .infinity, alignment: .trailing)
        Text("Because the provider rate-limits bursts; see `RetryPolicy.swift:42`.")
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AIAccent.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .aiOutline(cornerRadius: 12)
        Text("Ask about this pull request…")
            .foregroundStyle(.tertiary)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .userInputField(cornerRadius: 10, isFocused: true)
    }
    .padding()
    .frame(width: 360)
}
