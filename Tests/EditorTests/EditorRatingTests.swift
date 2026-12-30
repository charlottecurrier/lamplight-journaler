import UIKit
import XCTest
@testable import Lamplight

/// Stars in the real editor: adding them, and tapping one where it is drawn.
@MainActor
final class EditorRatingTests: EditorTestCase {
    private func coordinator(_ view: MarkdownUITextView) throws -> MarkdownEditor.Coordinator {
        try XCTUnwrap(view.delegate as? MarkdownEditor.Coordinator)
    }

    /// The middle of a character, in the text view.
    private func middle(of character: Int, in view: MarkdownUITextView) -> CGPoint {
        view.layoutManager.ensureLayout(for: view.textContainer)
        let glyphs = view.layoutManager.glyphRange(
            forCharacterRange: NSRange(location: character, length: 1), actualCharacterRange: nil
        )
        let box = view.layoutManager.boundingRect(forGlyphRange: glyphs, in: view.textContainer)
        return CGPoint(x: box.midX + view.textContainerInset.left, y: box.midY + view.textContainerInset.top)
    }

    private func keepPicture(_ name: String, of view: UIView) {
        guard let window = view.window else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTappingAStarFillsUpToIt() throws {
        let view = try editorTextView(markdown: "## Check in\n\nEnergy ☆☆☆☆☆\nSleep ☆☆☆☆☆☆☆☆☆☆\n")
        let editor = try coordinator(view)
        let text = view.text as NSString
        let first = text.range(of: "☆").location
        let caret = view.selectedRange

        XCTAssertTrue(editor.tapMark(at: middle(of: first + 2, in: view), in: view))
        settle()
        XCTAssertTrue(view.text.contains("Energy ★★★☆☆\n"), view.text)
        XCTAssertEqual(view.selectedRange, caret, "Tapping a star moved the caret.")

        // Every star can be hit, on a rating out of ten as well.
        let second = (view.text as NSString).range(of: "Sleep ").upperBound
        for star in 0..<10 {
            XCTAssertTrue(editor.tapMark(at: middle(of: second + star, in: view), in: view), "Star \(star + 1)")
            settle()
            let row = StarRating.text(filled: star + 1, total: 10)
            XCTAssertTrue(view.text.contains("Sleep \(row)\n"), view.text)
        }
        // The last filled star clears it.
        XCTAssertTrue(editor.tapMark(at: middle(of: second + 9, in: view), in: view))
        settle()
        XCTAssertTrue(view.text.contains("Sleep \(StarRating.text(total: 10))\n"), view.text)

        XCTAssertTrue(editor.tapMark(at: middle(of: second + 6, in: view), in: view))
        settle()
        keepPicture("ratings", of: view)
    }

    func testTappingTheLabelIsNotATapOnAStar() throws {
        let view = try editorTextView(markdown: "Energy ☆☆☆☆☆\n")
        XCTAssertFalse(try coordinator(view).tapMark(at: middle(of: 1, in: view), in: view))
        XCTAssertEqual(view.text, "Energy ☆☆☆☆☆\n")
    }

    func testStarsAreNotFilledInOnATemplate() throws {
        let view = try editorTextView(markdown: "Energy ☆☆☆☆☆\n")
        let editor = try coordinator(view)
        editor.parent.fillsStars = false
        XCTAssertFalse(editor.tapMark(at: middle(of: 9, in: view), in: view))
        XCTAssertEqual(view.text, "Energy ☆☆☆☆☆\n")
    }

    func testAddingARatingAndTypingAfterIt() throws {
        let view = try editorTextView(markdown: "")
        XCTAssertTrue(view.becomeFirstResponder())
        settle(0.1)
        type("Energy", into: view)
        try coordinator(view).apply(.rating(total: 7))
        settle()
        XCTAssertEqual(view.text, "Energy ☆☆☆☆☆☆☆")
        type("\nnext", into: view)
        settle()
        XCTAssertEqual(view.text, "Energy ☆☆☆☆☆☆☆\nnext")
        let font = view.textStorage.attribute(.font, at: view.textStorage.length - 1, effectiveRange: nil) as? UIFont
        XCTAssertEqual(font?.pointSize ?? 0, MarkdownStyler.bodyFont().pointSize, accuracy: 0.1)
    }
}
