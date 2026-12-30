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

    // MARK: The caret stays put while typing

    /// Where the caret and the page were at one moment.
    private struct Moment {
        let caret: CGFloat
        let offset: CGFloat
    }

    private func moment(_ view: UITextView) -> Moment {
        let end = view.selectedTextRange?.end ?? view.endOfDocument
        return Moment(caret: view.caretRect(for: end).minY, offset: view.contentOffset.y)
    }

    /// Types text a character at a time and looks at the caret and the page at once and again as they settle.
    /// Typing forward never moves the caret up, never moves it down more than a line, and never scrolls the page back.
    /// Returns a line of text for each character that broke that.
    private func jumps(typing text: String, into view: UITextView, before each: ((Int) -> Void)? = nil) -> [String] {
        let line = MarkdownStyler.bodyFont().lineHeight * 1.8
        var found: [String] = []
        for (number, character) in text.enumerated() {
            let before = moment(view)
            each?(number)
            view.insertText(String(character))
            var moments = [moment(view)]
            for _ in 0..<3 {
                settle(0.01)
                moments.append(moment(view))
            }
            for (index, now) in moments.enumerated() {
                let caret = now.caret - before.caret
                let page = now.offset - before.offset
                if caret < -2 || caret > line || page < -2 || page > line * 2 {
                    found.append(String(
                        format: "character %d (%@), look %d: caret moved %.0f, page moved %.0f",
                        number, character == "\n" ? "return" : String(character), index, caret, page
                    ) + " (" + reading("now", of: view).summary + ", page at "
                        + moments.map { String(format: "%.0f", $0.offset) }.joined(separator: " ") + ")")
                    break
                }
            }
        }
        return found
    }

    private func report(_ found: [String]) -> String {
        "\(found.count) jumps while typing.\n" + found.prefix(8).joined(separator: "\n")
    }

    /// Puts the caret after some text part way down the page, with that line near the middle of the screen.
    private func placeCaret(after marker: String, in view: UITextView) {
        let text = view.text as NSString
        let found = text.range(of: marker, options: .backwards)
        XCTAssertNotEqual(found.location, NSNotFound, "\(marker) isn't in the text.")
        view.selectedRange = NSRange(location: NSMaxRange(found), length: 0)
        settle(0.2)
        let caret = view.caretRect(for: view.selectedTextRange?.end ?? view.endOfDocument)
        view.setContentOffset(CGPoint(x: 0, y: max(0, caret.minY - 200)), animated: false)
        settle(0.2)
    }

    private static let sentence = "Then the rain started, and I watched it run down the glass for a while. It was warm inside."

    /// A long page, opened with the caret at its end the way the app opens it, and typed in straight away.
    func testTypingAtTheEndOfALongPageDoesNotJump() throws {
        let long = (0..<6).map { _ in Self.sectionedMarkdown() }.joined()
        let view = try editorTextView(markdown: long, wantsFocus: true)
        settle(0.3)
        XCTAssertTrue(view.isFirstResponder, "The text view didn't take focus.")
        let found = jumps(typing: Self.sentence + "\n\n" + Self.sentence, into: view)
        XCTAssertTrue(found.isEmpty, report(found))
    }

    func testTypingInTheMiddleOfALongPageDoesNotJump() throws {
        let long = (0..<6).map { _ in Self.sectionedMarkdown() }.joined() + "Look here.\n\n" + Self.sectionedMarkdown()
        let view = try editorTextView(markdown: long)
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "Look here.", in: view)
        let found = jumps(typing: " " + Self.sentence, into: view)
        XCTAssertTrue(found.isEmpty, report(found))
    }

    /// After a list marker, a bold word or a highlight, the letter typed next looks different from the one before it.
    func testTypingAfterAChangeOfStyleDoesNotJump() throws {
        let view = try editorTextView(markdown: Self.sectionedMarkdown() + "Look here.\n\n" + Self.sectionedMarkdown())
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "Look here.", in: view)
        let text = " A **bold** word and ==light== and *lean*, then\n- one\ntwo\n\nand `code` after."
        let found = jumps(typing: text, into: view)
        XCTAssertTrue(found.isEmpty, report(found))
    }

    /// The app looks for new files from iCloud now and then, which used to style the whole page again mid-word.
    func testTypingWhileFilesAreRefreshedDoesNotJump() throws {
        let long = (0..<6).map { _ in Self.sectionedMarkdown() }.joined() + "Look here.\n\n" + Self.sectionedMarkdown()
        let view = try editorTextView(markdown: long)
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "Look here.", in: view)
        let found = jumps(typing: " and then some more", into: view) { [self] number in
            if number % 5 == 4 { refreshFiles() }
        }
        XCTAssertTrue(found.isEmpty, report(found))
    }

    /// In focus mode the line being written stays at one height, and typing within it moves nothing.
    func testTypingInFocusModeDoesNotJump() throws {
        let long = (0..<3).map { _ in Self.sectionedMarkdown() }.joined() + "Look here.\n\n" + Self.sectionedMarkdown()
        let view = try editorTextView(markdown: long, focusMode: true)
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "Look here.", in: view)
        // The first letter brings the line to its place, which may scroll either way.
        view.insertText(" ")
        settle(0.2)
        let place = view.contentOffset.y
        view.insertText("a")
        settle(0.6)
        // The text view used to start a slow scroll of its own after each letter, which only showed after a pause.
        XCTAssertEqual(view.contentOffset.y, place, accuracy: 2, "The page drifted after a letter in focus mode.")
        let found = jumps(typing: Self.sentence, into: view)
        XCTAssertTrue(found.isEmpty, report(found))
    }

    /// Typing a letter should restyle the line it is on, not the whole page. Styling every line again throws away the
    /// text view's layout, and the caret is then placed by a guess at how tall the lines above it are.
    func testTypingRestylesOnlyTheLineItIsOn() throws {
        let view = try editorTextView(markdown: Self.sectionedMarkdown() + "Look here.\n\n" + Self.sectionedMarkdown())
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "Look here.", in: view)
        var most = 0
        let token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: view.textStorage, queue: nil
        ) { note in
            guard let storage = note.object as? NSTextStorage else { return }
            most = max(most, storage.editedRange.length)
        }
        defer { NotificationCenter.default.removeObserver(token) }
        type(" and more\n\nand more", into: view)
        settle()
        let length = (view.text as NSString).length
        XCTAssertGreaterThan(most, 0, "No edits were seen, so nothing was measured.")
        XCTAssertLessThan(most, 200, "One key press restyled \(most) of \(length) characters.")
    }

    /// Only the lines that change are styled while typing, so the page has to end up looking as it would if all of it
    /// were styled at once.
    func testAPageTypedInLooksTheSameAsOneStyledWhole() throws {
        let view = try editorTextView(markdown: Self.sectionedMarkdown() + "Look here.\n\n" + Self.sectionedMarkdown())
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "Look here.", in: view)
        type("\n# A heading\nwith **bold** words\n- one\ntwo\n\n\n--- Evening ---\n> said\n\n```\ncode", into: view)
        for _ in 0..<12 { view.deleteBackward() }
        type("\nand on", into: view)
        settle(0.1)

        let whole = NSTextStorage(string: view.text)
        MarkdownStyler.apply(to: whole, document: MarkdownDocument(view.text), selection: view.selectedRange)
        var differences: [String] = []
        for index in 0..<whole.length {
            let typed = view.textStorage.attributes(at: index, effectiveRange: nil)
            let wanted = whole.attributes(at: index, effectiveRange: nil)
            for key in [NSAttributedString.Key.font, .paragraphStyle, .kern, .foregroundColor] {
                var a = typed[key] as? NSObject
                var b = wanted[key] as? NSObject
                if let x = a as? UIColor, let y = b as? UIColor {
                    a = x.resolvedColor(with: view.traitCollection)
                    b = y.resolvedColor(with: view.traitCollection)
                }
                if a != b { differences.append("character \(index), \(key.rawValue)") }
            }
        }
        XCTAssertTrue(
            differences.isEmpty,
            "\(differences.count) differences.\n" + differences.prefix(6).joined(separator: "\n") + "\n" + view.text.suffix(1400)
        )
    }

    /// A photo's line is as tall as the photo. The line started after it is a line of text.
    func testTheLineAfterAPhotoIsAsTallAsText() throws {
        let photo = PhotoRef(fileName: "A.jpg", width: 1200, height: 900)
        let view = try editorTextView(markdown: "Before.\n![](photos/A.jpg)", photos: [photo])
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        settle(0.2)
        type("\n", into: view)
        settle()
        XCTAssertTrue(view.text.hasSuffix("\n"), "Return didn't add a line.")
        let empty = view.caretRect(for: view.endOfDocument)
        let line = MarkdownStyler.bodyFont().lineHeight
        XCTAssertLessThan(empty.height, line * 1.8, "The caret after a photo is \(empty.height) tall. A line is \(line).")
        type("a", into: view)
        settle()
        XCTAssertEqual(view.caretRect(for: view.endOfDocument).minY, empty.minY, accuracy: 3, "The caret moved when a letter was typed after a photo.")
    }

    /// The empty line at the end takes its size from what is typed next, which was the style of the line above.
    func testTheEmptyLineAfterAnyKindOfLineIsAsTallAsText() throws {
        for (name, start) in [
            ("heading", "Before.\n# A title"), ("section", "Before.\n--- Evening ---"), ("quote", "Before.\n> said"),
            ("bold", "Before.\n**loud**"), ("code", "Before.\n```\nx\n```"),
        ] {
            let view = try editorTextView(markdown: start)
            XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
            view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
            settle(0.1)
            type("\n\n", into: view)
            settle()
            let empty = view.caretRect(for: view.endOfDocument)
            type("a", into: view)
            settle()
            let typed = view.caretRect(for: view.endOfDocument)
            XCTAssertEqual(typed.minY, empty.minY, accuracy: 3, "After a \(name) the caret moved when a letter was typed.")
            XCTAssertEqual(typed.minX, empty.minX, accuracy: 20, "After a \(name) the line was indented until a letter was typed.")
            XCTAssertLessThan(empty.height, typed.height + 12, "After a \(name) the caret on the empty line is too tall.")
        }
    }

    /// A photo part way down a long page: Return, a letter and Backspace beside it leave the page where it is.
    func testTypingBesideAPhotoInTheMiddleDoesNotJump() throws {
        let photo = PhotoRef(fileName: "A.jpg", width: 1200, height: 300)
        let long = Self.sectionedMarkdown() + "Look here.\n![](photos/A.jpg)\n\n" + Self.sectionedMarkdown()
        let view = try editorTextView(markdown: long, photos: [photo])
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        placeCaret(after: "![](photos/A.jpg)", in: view)
        for (name, edit) in [
            ("Return", { view.insertText("\n") }), ("a letter", { view.insertText("a") }),
            ("Backspace", { view.deleteBackward() }),
        ] as [(String, () -> Void)] {
            let before = view.contentOffset.y
            edit()
            var furthest = abs(view.contentOffset.y - before)
            for _ in 0..<5 {
                settle(0.02)
                furthest = max(furthest, abs(view.contentOffset.y - before))
            }
            // A line may scroll into view, and the photo's own line may.
            XCTAssertLessThan(furthest, 300, "The page moved \(furthest) points after \(name) beside a photo.")
        }
    }

    /// Turning on focus mode on the last line brings that line to its place.
    func testFocusModeAtTheEndOfAPagePutsTheLineInItsPlace() throws {
        let view = try editorTextView(markdown: Self.sectionedMarkdown() + "The end.", focusMode: true, wantsFocus: true)
        settle(0.5)
        XCTAssertTrue(view.isFirstResponder, "The text view didn't take focus.")
        let caret = view.caretRect(for: view.endOfDocument).midY - view.contentOffset.y
        // The space under the last line lets it come up to just under the middle, a little lower than other lines sit.
        let place = caret / view.bounds.height
        XCTAssertTrue((0.35...0.5).contains(place), "The last line is \(Int(place * 100))% of the way down in focus mode.")
    }

    /// The caret included the space between lines, so it hung below the letters on every line of body text.
    func testCaretIsCenteredOnTheLettersAndKeepsItsHeight() throws {
        let markdown = Self.paragraph + "\n\n" + Self.paragraph + "\n\nA **bold** word here.\n- a list item\nThe last line."
        let view = try editorTextView(markdown: markdown)
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        let font = MarkdownStyler.bodyFont()
        let text = view.text as NSString
        var problems: [String] = []
        // Early in a wrapped paragraph, at its end, on the empty line after it, by bold text, in a list, at the end.
        for (name, place) in [
            ("the first line", 10), ("a wrapped line", (Self.paragraph as NSString).length - 10),
            ("a paragraph's end", (Self.paragraph as NSString).length),
            ("an empty line", (Self.paragraph as NSString).length + 1),
            ("a bold word", text.range(of: "bold").location + 4), ("a list item", text.range(of: "list item").location + 4),
            ("the last line", text.length),
        ] {
            view.selectedRange = NSRange(location: place, length: 0)
            settle(0.05)
            let caret = view.caretRect(for: try XCTUnwrap(view.selectedTextRange?.end))
            let layout = view.layoutManager
            let index = min(place, text.length - 1)
            var glyphs = NSRange()
            let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: index), effectiveRange: &glyphs)
            // An empty line has no letter to measure, so it is where a letter typed there would be.
            let isEmpty = name == "an empty line"
            let ascent = isEmpty ? font.ascender : layout.location(forGlyphAt: glyphs.location).y
            let baseline = view.textContainerInset.top + line.minY + ascent
            let letters = baseline - font.capHeight / 2
            if abs(caret.height - font.lineHeight) > 2 || abs(caret.midY - letters) > 2 {
                problems.append(String(
                    format: "%@: caret %.1f tall, centered at %.1f. A line is %.1f and the letters are centered at %.1f",
                    name, caret.height, caret.midY, font.lineHeight, letters
                ))
            }
        }
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))
    }

    /// Typing the first letter on an empty line in the middle of a page leaves the caret at the same height.
    func testCaretStaysLevelWhenAnEmptyLineGetsItsFirstLetter() throws {
        let view = try editorTextView(markdown: "One line.\n\nAnother line.")
        XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
        view.selectedRange = NSRange(location: 10, length: 0)
        settle(0.1)
        let empty = view.caretRect(for: try XCTUnwrap(view.selectedTextRange?.end))
        type("a", into: view)
        settle()
        let typed = view.caretRect(for: try XCTUnwrap(view.selectedTextRange?.end))
        XCTAssertEqual(empty.minY, typed.minY, accuracy: 1.5, "The caret moved with the first letter on an empty line.")
        XCTAssertEqual(empty.height, typed.height, accuracy: 1.5, "The caret changed height with the first letter.")
    }

    /// Beside a photo the caret is as tall as the photo, with words after it or without.
    func testCaretBesideAPhotoIsAsTallAsThePhoto() throws {
        let photo = PhotoRef(fileName: "A.jpg", width: 1200, height: 600)
        for markdown in ["Before.\n![](photos/A.jpg)\nAfter.", "Before.\n![](photos/A.jpg)"] {
            let view = try editorTextView(markdown: markdown, photos: [photo])
            XCTAssertTrue(view.becomeFirstResponder(), "The text view wouldn't take focus.")
            let place = NSMaxRange((view.text as NSString).range(of: "![](photos/A.jpg)"))
            view.selectedRange = NSRange(location: place, length: 0)
            settle(0.1)
            let caret = view.caretRect(for: try XCTUnwrap(view.selectedTextRange?.end))
            XCTAssertGreaterThan(caret.height, 150, "The caret beside a photo is only \(caret.height) tall in \(markdown).")
        }
    }

    /// The bar above the keyboard fits a phone and stays no wider than the text on an iPad.
    func testTheFormatBarIsAPillThatFits() throws {
        let view = try editorTextView(markdown: "Some words.")
        let bar = try XCTUnwrap(view.inputAccessoryView, "The editor has no bar above the keyboard.")
        for width in [CGFloat(320), 402, 1180] {
            let holder = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 100))
            holder.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
                bar.topAnchor.constraint(equalTo: holder.topAnchor),
            ])
            holder.layoutIfNeeded()
            let pill = try XCTUnwrap(bar.subviews.first { $0 is UIVisualEffectView })
            XCTAssertGreaterThanOrEqual(pill.frame.minX, 0, "At \(width) the pill starts off the screen.")
            XCTAssertLessThanOrEqual(pill.frame.maxX, width, "At \(width) the pill runs off the screen.")
            XCTAssertLessThanOrEqual(pill.frame.width, Theme.readingWidth, "At \(width) the pill is wider than the text.")
            XCTAssertGreaterThanOrEqual(pill.frame.width, min(width, Theme.readingWidth) - 40, "At \(width) the pill is too narrow.")
            bar.removeFromSuperview()
        }
    }
}
