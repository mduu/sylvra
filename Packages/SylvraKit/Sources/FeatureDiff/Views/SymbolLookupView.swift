import DesignSystem
import SwiftUI

/// What ⌘-click on a name found (pure): its declarations and usages, the pull request's files first; a hit the
/// diff doesn't show opens as a preview of the lines around it.
struct SymbolLookupView: View {
    let lookup: SymbolLookup
    /// Paths of the pull request's files (a preview of one can show it in full).
    let changedPaths: Set<String>
    var ideName: String?
    var open: (SymbolHit) -> Void = { _ in }
    var showInFullFile: (SymbolHit) -> Void = { _ in }
    var openInIDE: (SymbolHit) -> Void = { _ in }
    var closePeek: () -> Void = {}
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let peek = lookup.peek {
                peekView(peek)
            } else {
                header
                Divider()
                results
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .background(SylvraColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(SylvraColor.brandSecondary.opacity(0.6)))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .onExitCommand(perform: lookup.peek == nil ? close : closePeek)
    }

    private var title: String {
        switch lookup.purpose {
        case .declaration where !lookup.isSearchingRepository && lookup.declarations.isEmpty:
            String(localized: "No declaration of \(lookup.name) found")
        case .declaration: String(localized: "Declarations of \(lookup.name)")
        case .usages: String(localized: "Usages of \(lookup.name)")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: lookup.purpose == .usages ? "arrow.triangle.branch" : "arrow.right.to.line")
                .foregroundStyle(SylvraColor.brandPrimary)
            Text(title).font(.callout.weight(.semibold)).lineLimit(1)
            Text("\(lookup.hits.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if lookup.isSearchingRepository {
                ProgressView().controlSize(.small)
                Text("Searching the repository…").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Close (esc)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var results: some View {
        if let failure = lookup.failure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        if lookup.hits.isEmpty, !lookup.isSearchingRepository {
            Text(
                lookup.failure == nil
                    ? "Found neither in the pull request nor in the repository." : "Not in the pull request's lines."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(12)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lookup.hits) { hit in
                        Button {
                            open(hit)
                        } label: {
                            row(hit)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ hit: SymbolHit) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: hit.isDeclaration ? "d.square" : "text.alignleft")
                .foregroundStyle(hit.isDeclaration ? SylvraColor.brandPrimary : .secondary)
                .help(hit.isDeclaration ? "Declaration" : "Usage")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\((hit.path as NSString).lastPathComponent):\(hit.line)").font(.callout.weight(.medium))
                    if changedPaths.contains(hit.path) {
                        Text("in this PR").font(.caption2).foregroundStyle(SylvraColor.brandPrimary)
                    }
                    Text(hit.path).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                }
                Text(hit.text.trimmingCharacters(in: .whitespaces))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private func peekView(_ peek: SymbolLookup.Peek) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button("Results", systemImage: "chevron.left", action: closePeek)
                    .buttonStyle(.borderless)
                    .help("Back to the results (esc)")
                Text("\((peek.hit.path as NSString).lastPathComponent):\(peek.hit.line)")
                    .font(.callout.weight(.semibold))
                Text(peek.hit.path).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                Spacer()
                if changedPaths.contains(peek.hit.path) {
                    Button("Show in Full File") { showInFullFile(peek.hit) }
                }
                if let ideName {
                    Button("Open in \(ideName)") { openInIDE(peek.hit) }
                }
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            if peek.lines.isEmpty {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(12)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(peek.lines, id: \.number) { line in
                            HStack(spacing: 10) {
                                Text("\(line.number)").foregroundStyle(.tertiary).frame(
                                    minWidth: 32, alignment: .trailing)
                                Text(line.text.isEmpty ? " " : line.text).fixedSize()
                            }
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(line.number == peek.hit.line ? SylvraColor.brandTint : .clear)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .frame(maxHeight: 320)
            }
            if let failure = peek.failure {
                Text(failure).font(.caption).foregroundStyle(.secondary).padding(8)
            }
        }
    }
}

/// The lookup over the diff, observed on its own (see `DiffScreenParts`).
struct SymbolLookupPanel: View {
    let model: DiffScreenModel
    let openInIDE: DiffOpenInIDE?

    var body: some View {
        if let lookup = model.symbolLookup {
            SymbolLookupView(
                lookup: lookup, changedPaths: Set(model.files.map(\.path)), ideName: openInIDE?.name,
                open: { hit in Task { await model.open(hit) } },
                showInFullFile: { hit in Task { await model.showInFullFile(hit) } },
                openInIDE: { hit in openInIDE?.open(hit.path, hit.line) },
                closePeek: model.closePeek, close: model.closeSymbolLookup
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

#Preview("Declarations") {
    var lookup = SymbolLookup(
        name: "total", purpose: .declaration, origin: DiffPlace(path: "Sources/Billing/Export.swift", line: 12))
    lookup.hits = [
        SymbolHit(
            path: "Sources/Billing/InvoiceService.swift", line: 7,
            text: "    func total(for invoice: Invoice) -> Decimal {",
            isDeclaration: true),
        SymbolHit(path: "Sources/Billing/Invoice.swift", line: 21, text: "    var total: Decimal", isDeclaration: true),
        SymbolHit(
            path: "Sources/Export/CSVEncoder.swift", line: 33, text: "        row.append(service.total(for: invoice))"),
    ]
    lookup.isSearchingRepository = true
    return SymbolLookupView(lookup: lookup, changedPaths: ["Sources/Billing/InvoiceService.swift"], ideName: "Xcode")
        .frame(width: 700)
        .padding()
}
