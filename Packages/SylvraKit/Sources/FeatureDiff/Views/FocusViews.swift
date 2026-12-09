import DesignSystem
import SwiftUI
import SylvraCore

extension ChangeRole {
    var tint: Color {
        switch self {
        case .core: SylvraColor.brandPrimary
        case .supporting: SylvraColor.focusSupporting
        case .noise: SylvraColor.focusNoise
        }
    }
}

/// Noise's hatching (pure): diagonal stripes, as on the focus bar and folded lines.
struct NoiseHatching: View {
    var color: Color = SylvraColor.focusNoise
    var spacing: CGFloat = 6
    var lineWidth: CGFloat = 2

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += spacing
            }
            context.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
        .accessibilityHidden(true)
    }
}

/// A role's color as on the focus bar (pure): a dot, hatched for noise.
struct RoleSwatch: View {
    let role: ChangeRole
    var size: CGFloat = 8

    var body: some View {
        Group {
            if role == .noise {
                NoiseHatching(spacing: 3, lineWidth: 1.2).background(role.tint.opacity(0.3))
            } else {
                role.tint
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// A file's or hunk's role with its reason, as a small tag (pure): "Noise · Lockfile", "Supporting · Tests".
struct RoleTag: View {
    let role: ChangeRole
    var reason = ""
    var isFromAI = false

    /// Reasons longer than this (the AI's are sentences) show on hover only: the tag stays whole.
    static let inlineReasonLength = 28

    var body: some View {
        let showsReason = !reason.isEmpty && reason.count <= Self.inlineReasonLength
        HStack(spacing: 3) {
            if isFromAI { Image(systemName: "sparkles").font(.system(size: 8, weight: .bold)) }
            Text(showsReason ? "\(role.title) · \(reason)" : role.title).lineLimit(1)
        }
        .fixedSize()
        .font(.caption2.weight(.semibold))
        .foregroundStyle(role == .noise ? Color.secondary : role.tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(role.tint.opacity(role == .noise ? 0.22 : 0.14), in: Capsule())
        .help(help)
    }

    private var help: String {
        let why = reason.isEmpty ? role.detail : "\(reason)\n\n\(role.detail)"
        return isFromAI ? String(localized: "\(why) (classified by the AI review)") : why
    }
}

/// A folded noise hunk (pure): one hatched line with its size and reason; a click unfolds it.
struct NoiseFoldRow: View {
    let fold: NoiseFold
    let reveal: () -> Void

    var body: some View {
        Button(action: reveal) {
            HStack(spacing: 10) {
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                Text("≈ \(fold.lineCount) lines of noise").monospacedDigit()
                Text(fold.reason).foregroundStyle(.primary).lineLimit(1)
                Spacer(minLength: 8)
                Text("Unfold").foregroundStyle(SylvraColor.brandPrimary)
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background {
                ZStack {
                    SylvraColor.codeSurface
                    NoiseHatching(color: SylvraColor.focusNoise.opacity(0.14), spacing: 12, lineWidth: 5)
                }
            }
            .overlay(alignment: .top) { DashedHairline() }
            .overlay(alignment: .bottom) { DashedHairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Folded as noise: \(fold.reason). Click to show it.")
    }
}

private struct DashedHairline: View {
    var body: some View {
        Line()
            .stroke(SylvraColor.codeHairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .frame(height: 1)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

/// The focus as a toolbar menu naming the current choice (pure); ⌃⌥1–3 switch as well.
struct DiffFocusMenu: View {
    let focus: DiffFocus
    let setFocus: (DiffFocus) -> Void

    var body: some View {
        Menu {
            ForEach(DiffFocus.allCases) { option in
                Toggle(isOn: Binding(get: { focus == option }, set: { if $0 { setFocus(option) } })) {
                    Label(option.title, systemImage: option.icon)
                    Text(option.detail)
                }
            }
        } label: {
            Label(focus.title, systemImage: focus.icon).labelStyle(.titleAndIcon)
        }
        .fixedSize()
        .help("Focus: \(focus.detail.lowercased()) (⌃⌥1–3)")
        .background {
            ForEach(Array(DiffFocus.allCases.enumerated()), id: \.element) { index, option in
                Button(option.title) { setFocus(option) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.control, .option])
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// What a pull request is about (pure): a bar of core, supporting and noise by changed lines, the counts, the AI
/// review's sentence about it, the focus, and noise to mark as viewed in one go.
struct ChangeFocusView: View {
    let shares: FocusShares
    var summary: String?
    let focus: DiffFocus
    var unviewedNoise = 0
    let setFocus: (DiffFocus) -> Void
    var markNoiseViewed: () -> Void = {}
    /// A click on a role in the legend (e.g. open its group in the file list).
    var selectRole: ((ChangeRole) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Side by side where there is room, else the picker below the title (narrow columns on a laptop).
            ViewThatFits(in: .horizontal) {
                HStack {
                    title
                    Spacer(minLength: 8)
                    picker
                }
                VStack(alignment: .leading, spacing: 6) {
                    title
                    picker
                }
            }
            bar
            HStack(spacing: 14) {
                ForEach(ChangeRole.allCases, id: \.self) { role in legend(role) }
            }
            if let summary, !summary.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(AIAccent.border)
                    Text(summary).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AIAccent.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AIAccent.border.opacity(0.5), lineWidth: 1))
            }
            if unviewedNoise > 0 {
                Button(markNoiseTitle, systemImage: "checkmark.circle") {
                    markNoiseViewed()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .help("Marks the files classified as noise as viewed, on GitHub too")
            }
        }
    }

    private var title: some View {
        Text("What this is about")
            .font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }

    private var picker: some View {
        Picker("Focus", selection: Binding(get: { focus }, set: { setFocus($0) })) {
            ForEach(DiffFocus.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help(DiffFocus.allCases.map { "\($0.title): \($0.detail)" }.joined(separator: "\n"))
    }

    private var markNoiseTitle: String {
        unviewedNoise == 1
            ? String(localized: "Mark 1 noise file as viewed")
            : String(localized: "Mark \(unviewedNoise) noise files as viewed")
    }

    private var bar: some View {
        GeometryReader { geometry in
            let total = CGFloat(max(shares.totalLines, 1))
            HStack(spacing: 2) {
                ForEach(ChangeRole.allCases, id: \.self) { role in
                    let lines = shares[role].lines
                    if lines > 0 {
                        segment(role)
                            .frame(width: max((geometry.size.width - 4) * CGFloat(lines) / total, 3))
                            .opacity(focus.shows(role) ? 1 : 0.45)
                    }
                }
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .animation(.snappy, value: focus)
        .accessibilityElement()
        .accessibilityLabel(
            ChangeRole.allCases.map { "\($0.title) \(percent($0)) %" }.joined(separator: ", "))
    }

    @ViewBuilder
    private func segment(_ role: ChangeRole) -> some View {
        if role == .noise {
            NoiseHatching(spacing: 5, lineWidth: 2).background(role.tint.opacity(0.25))
        } else {
            Rectangle().fill(role.tint)
        }
    }

    @ViewBuilder
    private func legend(_ role: ChangeRole) -> some View {
        let share = shares[role]
        let label = HStack(spacing: 5) {
            RoleSwatch(role: role)
            Text(role.title).font(.caption.weight(.medium))
            Text("\(percent(role)) %").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .opacity(focus.shows(role) ? 1 : 0.6)
        let help = String(localized: "\(share.lines) changed lines in \(share.files) files. \(role.detail)")
        if let selectRole, share.files > 0 {
            Button {
                selectRole(role)
            } label: {
                label.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(help + "\n" + String(localized: "Click to show these files."))
        } else {
            label.help(help)
        }
    }

    private func percent(_ role: ChangeRole) -> Int {
        guard shares.totalLines > 0 else { return 0 }
        return Int((Double(shares[role].lines) / Double(shares.totalLines) * 100).rounded())
    }
}

extension FocusShares {
    static let preview: FocusShares = {
        var shares = FocusShares()
        shares.core = Share(lines: 168, files: 5)
        shares.supporting = Share(lines: 92, files: 4)
        shares.noise = Share(lines: 412, files: 23)
        return shares
    }()
}

#Preview("Focus") {
    @Previewable @State var focus = DiffFocus.withoutNoise
    VStack(alignment: .leading, spacing: 16) {
        ChangeFocusView(
            shares: .preview,
            summary: "Two thirds are mechanical: the rename InvoiceDTO → InvoiceRecord and SwiftFormat. "
                + "The core is the export and the rounding in InvoiceService.",
            focus: focus, unviewedNoise: 23, setFocus: { focus = $0 })
        HStack {
            RoleTag(role: .supporting, reason: "Tests")
            RoleTag(role: .noise, reason: "Rename InvoiceDTO → InvoiceRecord", isFromAI: true)
        }
        NoiseFoldRow(
            fold: NoiseFold(reason: "Imports only", lineCount: 4, isFolded: true, hasFinding: false), reveal: {})
        DiffFocusMenu(focus: focus) { focus = $0 }
    }
    .padding()
    .frame(width: 460)
}
