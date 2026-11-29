import DesignSystem
import SwiftUI

/// One line in the AI summary that leads to the Follow-ups tab (pure).
public struct FollowUpSummaryLineView: View {
    private let count: Int
    private let show: () -> Void

    public init(count: Int, show: @escaping () -> Void) {
        self.count = count
        self.show = show
    }

    public var body: some View {
        Button(action: show) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.branch").accessibilityHidden(true)
                Text("Follow-ups for the repository: \(count)")
                Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
            }
            .aiFont(.caption, weight: .medium)
            .foregroundStyle(AIAccent.border)
        }
        .buttonStyle(.plain)
        .help("What to improve in the repository so future pull requests don't show the same weaknesses")
    }
}

/// The follow-up settings of one repository, as menu items (pure).
struct FollowUpSettingsMenuItems: View {
    @Binding var settings: FollowUpSettings

    var body: some View {
        Toggle(
            "Derive Automatically After a Review",
            isOn: $settings.derivesAutomatically)
        Section("Agent configuration to look for") {
            ForEach(AgentConfigKind.allCases) { kind in
                Toggle(
                    kind.title,
                    isOn: Binding(
                        get: { settings.agentConfigs.contains(kind) },
                        set: { isOn in
                            if isOn { settings.agentConfigs.insert(kind) } else { settings.agentConfigs.remove(kind) }
                        }))
            }
        }
        Picker("AGENTS.md Length Hint", selection: $settings.agentsFileBudget) {
            ForEach([100, 150, 200, 300], id: \.self) { Text("About \($0) lines").tag($0) }
        }
    }
}

#Preview {
    @Previewable @State var settings = FollowUpSettings()
    VStack(alignment: .leading, spacing: 12) {
        FollowUpSummaryLineView(count: 3) {}
        Menu("Settings") { FollowUpSettingsMenuItems(settings: $settings) }.fixedSize()
    }
    .padding()
}
