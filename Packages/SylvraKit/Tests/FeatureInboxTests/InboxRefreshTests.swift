import Testing

@testable import FeatureInbox

@MainActor
struct InboxRefreshTests {
    /// Regression: a refresh that changed nothing left `snapshot` alone, so nothing could tell it had run.
    @Test func countsRefreshesThatChangeNothing() async {
        let model = InboxScreenModel(loader: DemoInboxLoader())
        await model.refresh()
        await model.refresh()
        #expect(model.completedRefreshes == 2)
    }
}
