import DesignSystem
import SwiftUI

/// What the AI check's card needs from the screen (closures out).
struct AICheckCardActions {
    /// Shows a stage's AI check in the details, optionally one of its checks.
    var select: (DeliveryStage, String?) -> Void
    /// Starts the check of a stage (`nil`: no agent).
    var verify: ((DeliveryStage) -> Void)?
    var stop: (DeliveryStage) -> Void
    /// Checks every stage that can be checked again.
    var verifyAll: (() -> Void)?
    /// Allows the tools Claude Code blocked (confirmed by the screen); `nil`: none blocked.
    var allowBlockedTools: (() -> Void)?
}

/// The AI check at the end of the graph as a verdict, not as workflow boxes (pure): the overall result in a
/// sentence, then one block per checked or checkable stage with its verdict and its checks as a list, problems
/// first. AI content: the AI accent.
struct AICheckCardView: View {
    let columns: [AICheckColumn]
    /// The stage whose AI check the details show (`nil`: none) and the check selected there.
    var selectedStageID: String?
    var selectedCheck: String?
    /// Blocked tools still not allowed, in short form.
    var blockedTools: [String] = []
    let actions: AICheckCardActions

    static let headerHeight: CGFloat = 110

    /// The height the card wants for its result sentence, rows and checks (the graph grows to fit it, up to its
    /// share of the screen).
    static func height(columns: [AICheckColumn]) -> CGFloat {
        // About 48 characters of the title font fit on a line of the card.
        let summary = columns.last { $0.result != nil }?.result?.summary.count ?? 60
        let headline = CGFloat(max(1, Int((Double(summary) / 48).rounded(.up)))) * 26
        return headerHeight + headline
            + columns.map { 60 + CGFloat(min($0.result?.checks.count ?? 0, CheckListView.maxRows + 1)) * 40 }
            .reduce(0, +)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Text(headline)
                .aiFont(.title3, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !blockedTools.isEmpty { blockedLine }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(columns) { column in
                        AICheckRowView(
                            column: column, isSelected: column.stage.id == selectedStageID,
                            selectedCheck: column.stage.id == selectedStageID ? selectedCheck : nil, actions: actions)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AIAccent.lineGradient(opacity: 0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(
            SylvraColor.surfaceElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIAccent.border.opacity(selectedStageID == nil ? 0.5 : 0.9), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label("AI check", systemImage: "sparkles")
                .font(.caption.weight(.heavy))
                .textCase(.uppercase)
                .foregroundStyle(AIAccent.border)
            if let latest = columns.compactMap(\.result?.checkedAt).max() {
                Text("\(latest.formatted(date: .omitted, time: .shortened)) · reads only")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let verifyAll = actions.verifyAll, columns.contains(where: { $0.isCheckable && !$0.isRunning }) {
                Button(columns.contains { $0.result != nil } ? "Check All Again" : "Check All", action: verifyAll)
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }

    /// The result in one sentence: the last checked stage's summary (production last), or what is going on.
    private var headline: String {
        if let running = columns.first(where: \.isRunning) {
            return String(localized: "Checking \(running.stage.name) in logs and monitoring…")
        }
        if let latest = columns.last(where: { $0.result != nil })?.result { return latest.summary }
        return String(
            localized:
                "Not checked yet. The AI check looks in logs and monitoring whether each stage deployed and what the change does there."
        )
    }

    private var blockedLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lock.fill").foregroundStyle(SylvraColor.statusWarning)
            Text("Claude Code blocked \(blockedTools.joined(separator: ", "))")
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let allow = actions.allowBlockedTools {
                Button("Allow…", action: allow)
                    .buttonStyle(.link)
                    .foregroundStyle(SylvraColor.statusWarning)
            }
        }
        .font(.caption)
    }
}

/// One stage in the card (pure): its verdict, how many checks came out how, the checks as chips — or the way to
/// start, stop or retry its check.
private struct AICheckRowView: View {
    let column: AICheckColumn
    let isSelected: Bool
    let selectedCheck: String?
    let actions: AICheckCardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                badge
                Text(column.stage.name).font(.callout.weight(.semibold))
                Text(status).font(.callout.weight(.medium)).foregroundStyle(statusColor)
                Spacer(minLength: 4)
                trailing
            }
            if let result = column.result, !result.checks.isEmpty, !column.isRunning {
                CheckListView(result: result, selected: selectedCheck) { title in actions.select(column.stage, title) }
            } else if let error = column.error {
                Text(error).font(.caption).foregroundStyle(SylvraColor.statusCritical).lineLimit(2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? SylvraColor.surfaceSelected : SylvraColor.surfaceElevated.opacity(0.7),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(
                    SylvraColor.brandPrimary, lineWidth: 1.5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { actions.select(column.stage, nil) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var badge: some View {
        if column.isRunning {
            // The system spinner, as the AI review's agents show it; `StateBadge` doesn't turn (ux.md §3).
            ProgressView().controlSize(.small).frame(width: 20, height: 20)
        } else if let result = column.result {
            StateBadge(
                symbol: result.verdict.badgeSymbol, tint: result.verdict.tint, isHollow: result.verdict == .unchecked)
        } else {
            StateBadge(symbol: "sparkles", tint: SylvraColor.brandPrimary, isHollow: true)
        }
    }

    private var status: String {
        if column.isRunning { return String(localized: "checking…") }
        if column.error != nil { return String(localized: "check failed") }
        return column.result?.verdict.title ?? String(localized: "not checked yet")
    }

    private var statusColor: Color {
        if column.error != nil { return SylvraColor.statusCritical }
        return column.result?.verdict.tint ?? .secondary
    }

    @ViewBuilder private var trailing: some View {
        if column.isRunning {
            Button("Stop") { actions.stop(column.stage) }.buttonStyle(.link).font(.caption)
        } else if column.result == nil || column.error != nil, column.isCheckable, let verify = actions.verify {
            Button(column.error == nil ? "Check with AI" : "Retry") { verify(column.stage) }
                .buttonStyle(.link).font(.caption)
        } else if let checks = column.result?.checks, !checks.isEmpty {
            let problems = checks.count { $0.outcome == .problem }
            let fine = checks.count { $0.outcome == .ok }
            let open = checks.count { $0.outcome == .unchecked }
            HStack(spacing: 4) {
                if problems > 0 {
                    Text("\(problems) problems").foregroundStyle(StageVerification.Check.Outcome.problem.tint)
                }
                if fine > 0 { Text("\(fine) ok").foregroundStyle(StageVerification.Check.Outcome.ok.tint) }
                if open > 0 { Text("\(open) open").foregroundStyle(.secondary) }
            }
            .font(.caption.weight(.semibold))
            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
        }
    }
}

/// The checks of a stage as a list (pure): a status column, the title and its finding in one line; problems and
/// open checks first, the measured effect with its figures. Past `maxRows` the remaining checks (all fine, by the
/// order) are counted in one row that shows the stage.
struct CheckListView: View {
    static let maxRows = 6

    let result: StageVerification
    let selected: String?
    let select: (String?) -> Void

    var body: some View {
        let checks = ordered
        let shown = checks.count > Self.maxRows ? Array(checks.prefix(Self.maxRows - 1)) : checks
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { check in row(check) }
            if shown.count < checks.count {
                let rest = checks.dropFirst(shown.count)
                Button {
                    select(nil)
                } label: {
                    Text("\(rest.count) more ok · \(rest.map(\.title).joined(separator: ", "))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.leading, 22).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The measured effect leads the fine checks; problems and open checks stay first.
    private var ordered: [StageVerification.Check] {
        let listed = result.listedChecks
        guard let effect = result.measuredEffect else { return listed }
        let index = listed.firstIndex { $0.outcome == .ok } ?? listed.endIndex
        var checks = listed
        checks.insert(effect, at: effect.outcome == .ok ? index : 0)
        return checks
    }

    private func row(_ check: StageVerification.Check) -> some View {
        Button {
            select(check.title)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: check.outcome.symbol)
                    .font(.caption.weight(.bold)).foregroundStyle(check.outcome.tint).frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(check.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(check.outcome == .problem ? check.outcome.tint : .primary)
                    Text(check.finding).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if check.isEffect, let before = check.before, let after = check.after,
                    MeasuredEffectView.fitsInline(check)
                {
                    Text("\(before) → \(after)").font(.caption.weight(.bold)).foregroundStyle(check.outcome.tint)
                        .monospacedDigit().lineLimit(1)
                }
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(
                check.title == selected ? SylvraColor.brandPrimary.opacity(0.14) : .clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(check.title)\n\(check.finding)")
        .accessibilityAddTraits(check.title == selected ? .isSelected : [])
    }
}

#Preview {
    let delivery = DemoDeliveryLoader.delivery(for: .init(owner: "acme", repository: "billing", number: 812))
    let dev = delivery.stages[1]
    let test = delivery.stages[2]
    AICheckCardView(
        columns: [
            AICheckColumn(
                stage: dev, result: DemoDeliveryVerifier.verification(for: dev), isRunning: false, error: nil,
                isCheckable: true),
            AICheckColumn(stage: test, result: nil, isRunning: true, error: nil, isCheckable: true),
        ],
        selectedStageID: dev.id, blockedTools: ["datadog · analyze_datadog_logs"],
        actions: AICheckCardActions(
            select: { _, _ in }, verify: { _ in }, stop: { _ in }, verifyAll: {}, allowBlockedTools: {})
    )
    .frame(width: 520, height: 520)
    .padding()
}
