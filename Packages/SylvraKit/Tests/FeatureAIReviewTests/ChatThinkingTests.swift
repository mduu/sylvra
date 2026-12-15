import Foundation
import Testing

@testable import FeatureAIReview

struct ChatThinkingTests {
    @Test func thinkingStatusChangesEveryFewSecondsAndWraps() {
        let count = ChatThinkingView.phrases.count
        #expect(ChatThinkingView.phraseIndex(elapsed: 0, offset: 2, count: count) == 2)
        #expect(ChatThinkingView.phraseIndex(elapsed: 2.7, offset: 2, count: count) == 2)
        #expect(ChatThinkingView.phraseIndex(elapsed: 2.9, offset: 2, count: count) == 3)
        #expect(ChatThinkingView.phraseIndex(elapsed: 2.8 * Double(count), offset: 0, count: count) == 0)
    }

    @Test func thinkingRingStepsEightTimesASecond() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(ChatThinkingView.ringAngle(at: start) == 0)
        #expect(ChatThinkingView.ringAngle(at: start.addingTimeInterval(0.1)) == 0)
        #expect(ChatThinkingView.ringAngle(at: start.addingTimeInterval(0.13)) == 30)
        #expect(ChatThinkingView.ringAngle(at: start.addingTimeInterval(1.4)) == 330)
        #expect(ChatThinkingView.ringAngle(at: start.addingTimeInterval(1.5)) == 0)
    }
}
