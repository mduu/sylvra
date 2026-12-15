import DesignSystem
import SwiftUI

/// While the agent works on a chat answer: the AI sparkle in its ring, a status that changes every few seconds
/// ("Reading the diff…", "Weighing edge cases…") and the time waited so far. Nothing loops: an answer takes minutes,
/// and an endless turn or shimmer redraws the window up to 120 times a second for all of it (the WindowServer
/// paid for it). Only the status's change is animated, once every few seconds.
struct ChatThinkingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    /// Each answer starts somewhere else in the list.
    @State private var offset = Int.random(in: 0..<ChatThinkingView.phrases.count)

    static let phrases: [LocalizedStringResource] = [
        "Reading the diff",
        "Following the call chain",
        "Weighing edge cases",
        "Squinting at the types",
        "Consulting the tests",
        "Untangling the logic",
        "Connecting the dots",
        "Checking the history",
        "Mulling it over",
        "Brewing an answer",
        "Sharpening the wording",
    ]

    /// Seconds each status stays.
    nonisolated static let phraseDuration: TimeInterval = 2.8

    /// The status after `elapsed` seconds, starting at `offset` in the list.
    nonisolated static func phraseIndex(elapsed: TimeInterval, offset: Int, count: Int) -> Int {
        (offset + Int(max(elapsed, 0) / phraseDuration)) % max(count, 1)
    }

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            let index = Self.phraseIndex(elapsed: elapsed, offset: offset, count: Self.phrases.count)
            HStack(spacing: 8) {
                ThinkingOrb()
                Text("\(Text(Self.phrases[index]))…")
                    .aiFont(.caption, weight: .medium)
                    .foregroundStyle(AIAccent.lineGradient(opacity: 1))
                    .id(index)
                    .transition(.push(from: .bottom).combined(with: .opacity))
                if elapsed >= 3 {
                    Text(Duration.seconds(Int(elapsed)), format: .units(allowed: [.minutes, .seconds], width: .narrow))
                        .aiFont(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .contentTransition(.numericText())
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: index)
            .animation(reduceMotion ? nil : .default, value: Int(elapsed))
        }
        .padding(.vertical, 1)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Thinking"))
    }
}

/// The AI sparkle inside a ring of the AI colors.
private struct ThinkingOrb: View {
    var body: some View {
        ZStack {
            // Inset by half the line width: the stroke stays inside the frame (it was clipped at the edges).
            Circle()
                .inset(by: 1)
                .trim(from: 0.08, to: 0.78)
                .stroke(
                    AngularGradient(colors: AIAccent.colors + [AIAccent.colors[0]], center: .center),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                )
            // The AI symbol used across the app (a single sparkle read as a plus at this size).
            Image(systemName: "sparkles")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(AIAccent.border)
        }
        .frame(width: 18, height: 18)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        ChatThinkingView()
    }
    .padding()
}
