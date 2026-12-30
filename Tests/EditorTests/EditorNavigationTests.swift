import UIKit
import XCTest
@testable import Lamplight

/// Moves the caret around a long page with the up and down arrows, the way someone does when writing in a template,
/// and checks that the page stays where the caret is.
@MainActor
final class EditorNavigationTests: EditorTestCase {
    private struct Step {
        let number: Int
        let direction: String
        /// Where the page was before the caret moved.
        let offsetBefore: CGFloat
        /// How far the page moved by itself when only the caret moved, before anything scrolled to it.
        let movedByItself: CGFloat
        /// Where the page was after the view scrolled to the caret, and once everything had settled.
        let offsetAfterScroll: CGFloat
        let offsetSettled: CGFloat
        /// How many characters of the text had their style rewritten by moving the caret.
        let restyled: Int
        let reading: Reading
        /// Where the blinking caret is actually drawn, if the text view lets us find it.
        let drawnCaret: CGRect?
    }

    /// Counts the characters whose style is rewritten, from the text storage's own notices.
    private final class StyleEdits {
        private(set) var characters = 0
        private var token: NSObjectProtocol?

        init(_ storage: NSTextStorage) {
            token = NotificationCenter.default.addObserver(
                forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
            ) { [weak self] note in
                guard let storage = note.object as? NSTextStorage else { return }
                self?.characters += storage.editedRange.length
            }
        }

        func take() -> Int {
            defer { characters = 0 }
            return characters
        }

        deinit { if let token { NotificationCenter.default.removeObserver(token) } }
    }

    /// One press of an arrow key. The caret moves, and then the view scrolls to it, as the text view does.
    private func arrow(_ direction: UITextLayoutDirection, in view: UITextView, edits: StyleEdits) -> (before: CGFloat, moved: CGFloat, restyled: Int)? {
        guard let current = view.selectedTextRange?.end,
              let next = view.position(from: current, in: direction, offset: 1),
              let range = view.textRange(from: next, to: next) else { return nil }
        let before = view.contentOffset.y
        _ = edits.take()
        view.selectedTextRange = range
        let moved = view.contentOffset.y - before
        let restyled = edits.take()
        view.scrollRectToVisible(view.caretRect(for: next).insetBy(dx: 0, dy: -8), animated: false)
        return (before, moved, restyled)
    }

    private func drawnCaret(in view: UITextView) -> CGRect? {
        let interaction = view.interactions.compactMap { $0 as? UITextSelectionDisplayInteraction }.first
        guard let cursor = interaction?.cursorView, !cursor.isHidden else { return nil }
        return cursor.convert(cursor.bounds, to: view)
    }

    private func walk(_ direction: UITextLayoutDirection, steps: Int, in view: UITextView) -> [Step] {
        let edits = StyleEdits(view.textStorage)
        var taken: [Step] = []
        for number in 1...steps {
            guard let result = arrow(direction, in: view, edits: edits) else { break }
            let afterScroll = view.contentOffset.y
            settle(0.1)
            // The text view moves the caret it draws a moment after the selection, and on a slow machine a tenth of
            // a second isn't always enough. Give it up to a second to arrive. A caret that is drawn in the wrong
            // place stays there, and is still reported.
            var waited = 0.0
            while waited < 1.0, let drawn = drawnCaret(in: view),
                  abs(drawn.midY - reading("step \(number)", of: view).caret.midY) > 4 {
                settle(0.1)
                waited += 0.1
            }
            taken.append(Step(
                number: number,
                direction: direction == .down ? "down" : "up",
                offsetBefore: result.before,
                movedByItself: result.moved,
                offsetAfterScroll: afterScroll,
                offsetSettled: view.contentOffset.y,
                restyled: result.restyled,
                reading: reading("step \(number)", of: view),
                drawnCaret: drawnCaret(in: view)
            ))
        }
        return taken
    }

    /// Opens a long page with the caret in the title of the second section, which is part way down.
    private func openInTheMiddle() throws -> MarkdownUITextView {
        let view = try editorTextView(markdown: Self.sectionedMarkdown())
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        let title = (view.text as NSString).range(of: "Part 2")
        view.selectedRange = NSRange(location: title.location + title.length, length: 0)
        // The text view lays out only what it needs, so the page isn't as tall as it will be until the caret is found.
        view.layoutManager.ensureLayout(for: view.textContainer)
        view.layoutIfNeeded()
        let caret = view.caretRect(for: view.selectedTextRange?.end ?? view.endOfDocument)
        view.setContentOffset(CGPoint(x: 0, y: max(0, caret.minY - 150)), animated: false)
        settle(0.3)
        return view
    }

    func testArrowingDoesNotMoveThePageOnItsOwn() throws {
        let view = try openInTheMiddle()
        XCTAssertGreaterThan(view.contentOffset.y, 100, "The page didn't start part way down.")
        let steps = walk(.down, steps: 45, in: view) + walk(.up, steps: 45, in: view)

        // Moving down may scroll the page down and never up. Moving up is the other way round. And nothing moves the
        // page before the view scrolls to the caret, not even for a moment.
        let wrongWay = steps.filter { step in
            let change = step.offsetSettled - step.offsetBefore
            return step.direction == "down" ? change < -1 : change > 1
        }
        let atOnce = steps.filter { abs($0.movedByItself) > 1 }
        let lost = steps.filter { !$0.reading.isInView }
        var report = "\(steps.count) steps; \(wrongWay.count) where the page went the wrong way; "
        report += "\(atOnce.count) where it moved at once on its own (first by \(Int(atOnce.first?.movedByItself ?? 0))); "
        report += "\(lost.count) with the caret out of view.\n"
        report += wrongWay.prefix(3).map {
            String(format: "  wrong way, %@ %d: from %.0f to %.0f", $0.direction, $0.number, $0.offsetBefore, $0.offsetSettled)
        }.joined(separator: "\n")
        report += lost.prefix(3).map { "\n  out of view, \($0.direction) \($0.number): " + $0.reading.summary }.joined()
        XCTAssertTrue(wrongWay.isEmpty && atOnce.isEmpty && lost.isEmpty, report)
    }

    /// Moving the caret should restyle the lines it leaves and enters, not the whole page. Rewriting all of the text
    /// throws away the text view's layout for every line each time.
    func testArrowingRestylesOnlyTheLinesItTouches() throws {
        let view = try openInTheMiddle()
        let length = (view.text as NSString).length
        let steps = walk(.down, steps: 45, in: view) + walk(.up, steps: 45, in: view)
        let whole = steps.filter { $0.restyled > length / 3 }
        let most = steps.map(\.restyled).max() ?? 0
        let report = "The text is \(length) characters. \(whole.count) of \(steps.count) caret moves rewrote more than "
            + "a third of it; the most was \(most)."
        XCTAssertTrue(whole.isEmpty, report)
    }

    func testTheDrawnCaretStaysOnItsLineWhileArrowing() throws {
        let view = try openInTheMiddle()
        let steps = walk(.down, steps: 45, in: view) + walk(.up, steps: 45, in: view)
        guard steps.contains(where: { $0.drawnCaret != nil }) else {
            // The text view keeps its caret to itself. Nothing to compare.
            throw XCTSkip("The drawn caret couldn't be found.")
        }
        let off = steps.filter { step in
            guard let drawn = step.drawnCaret else { return false }
            return abs(drawn.midY - step.reading.caret.midY) > 4
        }
        let report = "\(off.count) of \(steps.count) steps had the drawn caret away from where the text is.\n"
            + off.prefix(4).map { step in
                String(
                    format: "  %@ %d: drawn %.0f to %.0f, text caret %.0f to %.0f", step.direction, step.number,
                    step.drawnCaret?.minY ?? 0, step.drawnCaret?.maxY ?? 0, step.reading.caret.minY, step.reading.caret.maxY
                )
            }.joined(separator: "\n")
        XCTAssertTrue(off.isEmpty, report)
    }

    // PROBE: temporary, to see who moves the page.
    private func trace(_ view: UITextView, _ body: (_ note: @escaping (String) -> Void) -> Void) -> String {
        var log: [String] = []
        let start = Date()
        let stamp = { String(format: "%.3f", Date().timeIntervalSince(start)) }
        let watch = view.observe(\.contentOffset, options: [.old, .new]) { _, change in
            guard let old = change.oldValue?.y, let new = change.newValue?.y, abs(new - old) > 0.3 else { return }
            let stack = Thread.callStackSymbols.dropFirst(4).prefix(16).map { line in
                line.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).prefix(3).joined(separator: " ").prefix(70)
            }
            log.append(stamp() + " offset \(old) -> \(new) :: " + stack.joined(separator: " < "))
        }
        body { log.append(stamp() + " " + $0) }
        watch.invalidate()
        return log.joined(separator: "\n")
    }

    func testProbeArrows() throws {
        let view = try openInTheMiddle()
        var bad = 0
        let log = trace(view) { note in
            let edits = StyleEdits(view.textStorage)
            for number in 1...45 {
                _ = self.arrow(.down, in: view, edits: edits)
                let r0 = self.reading("sync", of: view)
                self.settle(0.1)
                let r = self.reading("step \(number)", of: view)
                if !r.isInView { bad += 1 }
                note((r.isInView ? "ok " : "BAD ") + r0.summary + " | " + r.summary + " size \(view.contentSize.height)")
            }
        }
        XCTFail("PROBE arrows, bad \(bad)\n" + log)
    }

    func testProbeFocus() throws {
        let long = (0..<3).map { _ in Self.sectionedMarkdown() }.joined() + "Look here.\n\n" + Self.sectionedMarkdown()
        let view = try editorTextView(markdown: long, focusMode: true)
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: NSMaxRange((view.text as NSString).range(of: "Look here.")), length: 0)
        settle(0.5)
        let log = trace(view) { note in
            for character in " Then the rain" {
                view.insertText(String(character))
                note("typed \(character), offset \(view.contentOffset.y)")
                self.settle(0.03)
            }
            self.settle(1)
            note("a second later, offset \(view.contentOffset.y)")
        }
        XCTFail("PROBE focus\n" + log)
    }

    func testProbePhoto() throws {
        let photo = PhotoRef(fileName: "A.jpg", width: 1200, height: 900)
        let view = try editorTextView(markdown: "Before.\n![](photos/A.jpg)", photos: [photo])
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        settle(0.2)
        let state = {
            let style = view.typingAttributes[.paragraphStyle] as? NSParagraphStyle
            return "font \(String(describing: (view.typingAttributes[.font] as? UIFont)?.pointSize)) min \(String(describing: style?.minimumLineHeight)) caret \(view.caretRect(for: view.endOfDocument)) extra \(view.layoutManager.extraLineFragmentRect) text \(view.text.debugDescription)"
        }
        var log = [state()]
        view.insertText("\n"); log.append(state())
        settle(0.2); log.append(state())
        view.typingAttributes = MarkdownStyler.baseAttributes(); log.append("set: " + state())
        settle(0.2); log.append(state())
        XCTFail("PROBE photo\n" + log.joined(separator: "\n"))
    }
}
