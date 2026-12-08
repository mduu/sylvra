import Foundation
import Testing

@testable import FeatureActivity

/// Running jobs show since when they run; finished AI reviews and checkouts how long they took.
@MainActor
struct FinishedActivityTests {
    @Test func keepsTheStartAndListsFinishedReviews() throws {
        let center = ActivityCenter(defaults: try #require(UserDefaults(suiteName: "activity-\(UUID().uuidString)")))
        // No macOS notification from a test bundle.
        center.setNotificationsEnabled(false, for: .aiReview)
        let start = Date(timeIntervalSince1970: 1000)
        center.start(ActivityJob(id: "ai-review", kind: .aiReview, title: "AI review", startedAt: start))
        center.start(ActivityJob(id: "ai-review", kind: .aiReview, title: "AI review", detail: "1 of 2 agents"))
        #expect(center.running.first?.startedAt == start)
        center.finish("ai-review", message: "7 findings", at: start.addingTimeInterval(161))
        #expect(center.finished.first?.duration == 161)
        #expect(center.finished.first?.message == "7 findings")
        // Quick jobs don't fill the list.
        center.start(ActivityJob(id: "refresh", kind: .refresh, title: "Refreshing"))
        center.finish("refresh", message: nil)
        #expect(center.finished.count == 1)
        #expect(ActivityJobRow.format(161) == "2:41")
    }

    /// Many AI checks of deployments don't push the last AI review out of the list.
    @Test func eachKindKeepsItsOwnFinishedJobs() throws {
        let center = ActivityCenter(defaults: try #require(UserDefaults(suiteName: "activity-\(UUID().uuidString)")))
        center.setNotificationsEnabled(false, for: .aiReview)
        center.setNotificationsEnabled(false, for: .deliveryCheck)
        center.start(ActivityJob(id: "ai-review", kind: .aiReview, title: "AI review"))
        center.finish("ai-review", message: "7 findings")
        for number in 1...8 {
            center.start(ActivityJob(id: "check-\(number)", kind: .deliveryCheck, title: "AI check"))
            center.finish("check-\(number)", message: "Healthy", at: .now + Double(number))
        }
        #expect(center.finished.filter { $0.job.kind == .aiReview }.count == 1)
        #expect(center.finished.filter { $0.job.kind == .deliveryCheck }.count == ActivityCenter.finishedLimit)
        #expect(center.finished.first?.job.id == "check-8")
    }
}
