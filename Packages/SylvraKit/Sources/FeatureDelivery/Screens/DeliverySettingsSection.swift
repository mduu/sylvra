import SwiftUI

/// The automatic AI check for the AI settings pane.
public struct DeliverySettingsSection: View {
    @Bindable private var model: DeliveryModel

    public init(model: DeliveryModel) {
        self.model = model
    }

    public var body: some View {
        Section {
            Toggle("Check deployments with AI when they are through", isOn: $model.verifiesAutomatically)
        } header: {
            Text("Delivery")
        } footer: {
            Text(
                """
                For deliveries that Sylvra follows or shows. A deployed environment is checked 5 minutes after \
                its workflow is through, so errors have time to show; production once more after 30 minutes. A \
                failed stage is checked at once.
                """
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    Form { DeliverySettingsSection(model: DeliveryModel(loader: DemoDeliveryLoader())) }
        .formStyle(.grouped).frame(width: 480)
}
