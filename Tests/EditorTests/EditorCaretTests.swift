import UIKit
import XCTest
@testable import Lamplight

/// Types into the real editor and checks that the caret stays on screen and stays level with the text it belongs to.
@MainActor
final class EditorCaretTests: EditorTestCase {
    /// Return, and the other edits the editor makes itself, used to leave the new line below the visible page.
    func testCaretStaysInViewWhileTypingAtTheEnd() throws {
        let view = try editorTextView(markdown: Self.sectionedMarkdown())
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        view.scrollRangeToVisible(view.selectedRange)
        settle(0.2)

        var readings: [Reading] = []
        let sentence = "Then the rain started, and I watched it run down the glass for a while. "
        for round in 1...6 {
            type(sentence, into: view)
            settle()
            readings.append(reading("round \(round), after a sentence", of: view))
            type("\n", into: view)
            settle()
            readings.append(reading("round \(round), after a line break", of: view))
            type("\n", into: view)
            settle()
            readings.append(reading("round \(round), after a second line break", of: view))
        }
        let bad = readings.filter { !$0.isInView }
        XCTAssertTrue(
            bad.isEmpty,
            "\(bad.count) of \(readings.count) readings had the caret out of view.\n" + bad.prefix(4).map(\.summary).joined(separator: "\n")
        )
    }

    /// The text view draws a caret as tall as the whole line, which includes the space a heading or a section title
    /// has above it. The caret hung above the text.
    func testCaretIsLevelWithTheTextOnEveryKindOfLine() throws {
        let view = try editorTextView(markdown: Self.sectionedMarkdown())
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        let text = view.text as NSString
        var problems: [String] = []
        for (name, marker) in [
            ("first section title", "Part 1"), ("later section title", "Part 3"), ("heading", "Things I noticed"),
            ("list item", "the neighbour's radio"), ("paragraph", "the point of it."),
        ] {
            let found = text.range(of: marker)
            XCTAssertNotEqual(found.location, NSNotFound, "\(marker) isn't in the sample text.")
            let end = found.location + found.length
            view.selectedRange = NSRange(location: end, length: 0)
            settle(0.1)
            guard let endPosition = view.position(from: view.beginningOfDocument, offset: end),
                  let startPosition = view.position(from: view.beginningOfDocument, offset: end - 1),
                  let letterRange = view.textRange(from: startPosition, to: endPosition)
            else { continue }
            let caret = view.caretRect(for: endPosition)
            let letter = view.firstRect(for: letterRange)
            if caret.minY < letter.minY - 3 || caret.maxY > letter.maxY + 3 {
                problems.append(String(
                    format: "%@: caret %.0f to %.0f, the last letter %.0f to %.0f",
                    name, caret.minY, caret.maxY, letter.minY, letter.maxY
                ))
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))
    }

    /// On a page with no text the caret was drawn at the text view's small default size until a letter was typed.
    func testCaretOnAnEmptyPageIsAsTallAsItIsAfterTyping() throws {
        let view = try editorTextView(markdown: "")
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        settle(0.2)
        let empty = view.caretRect(for: view.endOfDocument)

        type("a", into: view)
        settle()
        let typed = view.caretRect(for: view.endOfDocument)
        let line = MarkdownStyler.bodyFont().lineHeight
        XCTAssertGreaterThan(typed.height, 10, "The caret after a letter has no height, so there is nothing to compare.")
        XCTAssertGreaterThanOrEqual(
            empty.height, line - 1,
            "The caret on an empty page is \(empty.height) tall. A line of text is \(line), and the caret after a letter \(typed.height)."
        )
        XCTAssertLessThanOrEqual(empty.height, typed.height + 2, "The caret on an empty page is taller than after a letter.")

        // Emptied again, by the editor's own Backspace, it stays that tall.
        view.deleteBackward()
        settle()
        XCTAssertEqual(view.text, "")
        XCTAssertGreaterThanOrEqual(view.caretRect(for: view.endOfDocument).height, line - 1, "The caret shrank when the page was emptied.")
    }
    /// A photo's line is as tall as the photo. The caret on that line, and on the empty line after it at the end of
    /// the page, was drawn as tall as the photo.
    func testCaretBesideAPhotoIsNoTallerThanALineOfText() throws {
        let photo = PhotoRef(fileName: "window.jpg", width: 1200, height: 900)
        let view = try editorTextView(
            markdown: "Some words before the picture.\n\n![](photos/window.jpg)\n", photos: [photo]
        )
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        settle(0.3)
        let text = view.text as NSString
        let picture = text.range(of: "![](photos/window.jpg)")
        XCTAssertNotEqual(picture.location, NSNotFound, "The picture's line isn't in the editor's text.")

        // The line really is as tall as a photo, or this test shows nothing.
        let glyph = view.layoutManager.glyphIndexForCharacter(at: picture.location)
        let fragment = view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        XCTAssertGreaterThan(fragment.height, 150, "The picture's line isn't tall, so the photo isn't being laid out.")

        let line = MarkdownStyler.bodyFont().lineHeight
        let limit = line + UIFontMetrics.default.scaledValue(for: 7) + 9
        var problems: [String] = []
        let places = [
            ("the empty line after the photo", text.length),
            ("the end of the photo's line", picture.location + picture.length),
            ("the start of the photo's line", picture.location),
        ]
        for (name, offset) in places {
            view.selectedRange = NSRange(location: offset, length: 0)
            settle(0.1)
            guard let position = view.position(from: view.beginningOfDocument, offset: offset) else { continue }
            let caret = view.caretRect(for: position)
            if caret.height > limit {
                problems.append(String(format: "%@: the caret is %.0f tall, a line of text is %.0f", name, caret.height, line))
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))

        // Typing on the line after the photo keeps an ordinary caret.
        view.selectedRange = NSRange(location: text.length, length: 0)
        type("After", into: view)
        settle()
        let typed = view.caretRect(for: view.endOfDocument)
        XCTAssertLessThanOrEqual(typed.height, limit, "The caret after typing below the photo is \(typed.height) tall.")
    }
    /// After Return at the end of a heading or a section title, on the last line of the page, the caret was as tall
    /// as the line before it and the space above that, until a letter was typed. No photo was needed.
    func testCaretOnTheEmptyLastLineIsNoTallerThanALineOfText() throws {
        let line = MarkdownStyler.bodyFont().lineHeight
        var problems: [String] = []
        let pages = [
            ("a heading", "Some words first.\n\n# A big heading\n"),
            ("a smaller heading", "Some words first.\n\n### A smaller heading\n"),
            ("a section title", "Some words first.\n\n--- Evening ---\n"),
            ("a paragraph", "Some words first.\n"),
        ]
        for (name, markdown) in pages {
            let view = try editorTextView(markdown: markdown)
            XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
            view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
            settle(0.2)
            let empty = view.caretRect(for: view.endOfDocument)
            type("a", into: view)
            settle()
            let typed = view.caretRect(for: view.endOfDocument)
            if empty.height > line + UIFontMetrics.default.scaledValue(for: 7) + 9 {
                problems.append(String(
                    format: "after %@: the caret on the empty line is %.0f tall, a line of text is %.0f, after a letter %.0f",
                    name, empty.height, line, typed.height
                ))
            }
            // The letter lands where the caret was, not above or below it.
            if abs(empty.minY - typed.minY) > 6 {
                problems.append(String(
                    format: "after %@: the caret was at %.0f and moved to %.0f when a letter was typed", name, empty.minY, typed.minY
                ))
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))
    }

    /// The same by typing it, the way it happens: a heading, then Return.
    func testCaretAfterTypingAHeadingAndReturnIsNoTallerThanALineOfText() throws {
        let view = try editorTextView(markdown: "Some words first.\n")
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        settle(0.2)
        type("# A heading typed just now", into: view)
        settle()
        type("\n", into: view)
        settle(0.2)
        let line = MarkdownStyler.bodyFont().lineHeight
        let caret = view.caretRect(for: view.selectedTextRange?.end ?? view.endOfDocument)
        XCTAssertLessThanOrEqual(
            caret.height, line + UIFontMetrics.default.scaledValue(for: 7) + 9,
            "After a heading and Return the caret is \(caret.height) tall. A line of text is \(line)."
        )
    }
}
