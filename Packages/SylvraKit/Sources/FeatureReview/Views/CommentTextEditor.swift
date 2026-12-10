import AppKit
import SwiftUI

/// The comment composer's text (pure): like `TextEditor`, but code can keep its long lines. Without `wrapsLines`
/// a line runs on and the field scrolls sideways (a suggestion stays the code it suggests), which SwiftUI's
/// `TextEditor` can't.
struct CommentTextEditor: NSViewRepresentable {
    @Binding var text: String
    var wrapsLines = true
    /// Takes the keyboard focus when it appears.
    var focusesOnAppear = false
    /// Whether the text has the keyboard focus (for the field's highlight).
    var isFocused: Binding<Bool>?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .textColor
        textView.textContainerInset = NSSize(width: 0, height: 2)
        // Code reads as typed: no curly quotes or dashes in a suggestion.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.string = text
        if focusesOnAppear {
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            let selection = textView.selectedRanges
            textView.string = text
            let length = (text as NSString).length
            textView.selectedRanges = selection.map {
                let range = $0.rangeValue
                let location = min(range.location, length)
                return NSValue(range: NSRange(location: location, length: min(range.length, length - location)))
            }
        }
        textView.isEditable = context.environment.isEnabled
        Self.setWraps(wrapsLines, textView: textView, in: scrollView)
    }

    private static func setWraps(_ wraps: Bool, textView: NSTextView, in scrollView: NSScrollView) {
        guard let container = textView.textContainer, container.widthTracksTextView != wraps else { return }
        let unlimited = CGFloat.greatestFiniteMagnitude
        scrollView.hasHorizontalScroller = !wraps
        textView.isHorizontallyResizable = !wraps
        textView.maxSize = NSSize(width: wraps ? scrollView.contentSize.width : unlimited, height: unlimited)
        container.widthTracksTextView = wraps
        container.containerSize = NSSize(width: wraps ? scrollView.contentSize.width : unlimited, height: unlimited)
        if wraps { textView.frame.size.width = scrollView.contentSize.width }
        textView.sizeToFit()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CommentTextEditor

        init(_ parent: CommentTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }

        func textDidBeginEditing(_ notification: Notification) { parent.isFocused?.wrappedValue = true }

        func textDidEndEditing(_ notification: Notification) { parent.isFocused?.wrappedValue = false }
    }
}

#Preview("Long code line") {
    @Previewable @State var text = """
        Rounding per line loses cents:
        ```suggestion
        let total = items.reduce(Decimal.zero) { $0 + $1.price * Decimal($1.quantity) }.rounded(scale: 2, mode: .bankers)
        ```
        """
    CommentTextEditor(text: $text, wrapsLines: false)
        .frame(width: 420, height: 120)
        .padding()
}
