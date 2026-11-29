import SwiftUI

/// The follow-ups switch for the AI settings pane.
public struct FollowUpSettingsSection: View {
    @AppStorage(FollowUpPreferences.enabledKey) private var isEnabled = true

    public init() {}

    public var body: some View {
        Section {
            Toggle("Suggest follow-ups for the repository", isOn: $isEnabled)
        } header: {
            Text("Follow-ups")
        } footer: {
            Text(
                """
                After a review, Sylvra suggests what to change in the repository (gates, agent setup) so that \
                future pull requests don't repeat the same weaknesses.
                """
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    Form { FollowUpSettingsSection() }.formStyle(.grouped).frame(width: 480)
}
