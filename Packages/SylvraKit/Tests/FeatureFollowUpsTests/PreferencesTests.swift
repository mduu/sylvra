import Foundation
import Testing

@testable import FeatureFollowUps

struct FollowUpPreferencesTests {
    @Test func onUntilSwitchedOff() throws {
        let defaults = try #require(UserDefaults(suiteName: "FollowUpPreferencesTests-\(UUID().uuidString)"))
        #expect(FollowUpPreferences.isEnabled(in: defaults))
        defaults.set(false, forKey: FollowUpPreferences.enabledKey)
        #expect(!FollowUpPreferences.isEnabled(in: defaults))
        defaults.set(true, forKey: FollowUpPreferences.enabledKey)
        #expect(FollowUpPreferences.isEnabled(in: defaults))
    }
}
