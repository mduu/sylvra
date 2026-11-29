import Foundation

/// The app-wide switch for follow-ups (Settings › AI). Off: no Follow-ups tab, no line in the AI summary and no
/// root-cause pass after a review. What is remembered per repository stays.
public enum FollowUpPreferences {
    public static let enabledKey = "followUpsEnabled"

    /// On unless the user switched it off.
    public static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }
}
