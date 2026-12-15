import DesignSystem
import SwiftUI

/// While the agent works on a chat answer: the AI sparkle in a ring that steps round, a status that changes every few
/// seconds ("Reading the diff…", "Weighing edge cases…") and the time waited so far. No smooth endless animation: an
/// answer takes minutes, and a smooth turn or shimmer redraws the window up to 120 times a second for all of it (the
/// WindowServer paid for it). The ring steps eight times a second, like the toolbar's activity indicator.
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

    /// The ring's turn after `date`: one turn every 1.5 seconds, in twelfths — a step every eighth of a second.
    nonisolated static func ringAngle(at date: Date) -> Double {
        let step = (date.timeIntervalSinceReferenceDate * 8).rounded(.down)
        return step.truncatingRemainder(dividingBy: 12) * 30
    }

    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            let elapsed = context.date.timeIntervalSince(start)
            let index = Self.phraseIndex(elapsed: elapsed, offset: offset, count: Self.phrases.count)
            HStack(spacing: 8) {
                ThinkingOrb(isTurning: !reduceMotion)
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

/// The AI sparkle inside a ring of the AI colors, which steps round while `isTurning`.
private struct ThinkingOrb: View {
    let isTurning: Bool

    static let stepsPerSecond = 8.0

    var body: some View {
        ZStack {
            if isTurning {
                TimelineView(.periodic(from: .now, by: 1 / Self.stepsPerSecond)) { context in
                    ring.rotationEffect(.degrees(ChatThinkingView.ringAngle(at: context.date)))
                }
            } else {
                ring
            }
            // The AI symbol used across the app (a single sparkle read as a plus at this size).
            Image(systemName: "sparkles")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(AIAccent.border)
        }
        .frame(width: 18, height: 18)
    }

    private var ring: some View {
        // Inset by half the line width: the stroke stays inside the frame (it was clipped at the edges).
        Circle()
            .inset(by: 1)
            .trim(from: 0.08, to: 0.78)
            .stroke(
                AngularGradient(colors: AIAccent.colors + [AIAccent.colors[0]], center: .center),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        ChatThinkingView()
    }
    .padding()
}
