import UIKit
import XCTest
@testable import Lamplight

/// The templates button in the bar above the keyboard.
@MainActor
final class EditorTemplateTests: EditorTestCase {
    private func templatesButton(_ view: MarkdownUITextView) throws -> UIButton? {
        func find(in view: UIView) -> UIButton? {
            if let button = view as? UIButton, button.accessibilityLabel == "Add Template" { return button }
            return view.subviews.lazy.compactMap { find(in: $0) }.first
        }
        return find(in: try XCTUnwrap(view.inputAccessoryView, "The editor has no bar."))
    }

    private func actions(_ button: UIButton) throws -> [UIAction] {
        try XCTUnwrap(button.menu).children.compactMap { $0 as? UIAction }
    }

    func testNoTemplatesNoButton() throws {
        let view = try editorTextView(markdown: "")
        XCTAssertNil(try templatesButton(view))
    }

    func testChoosingATemplatePutsItInTheTextAtTheCaret() throws {
        let morning = EntryTemplate(name: "Morning", body: "## Slept\n\n## Today\n")
        let evening = EntryTemplate(name: "Evening", body: "- [ ] Dishes\n")
        let controller = MarkdownEditorController()
        var chosen: [String] = []
        let view = try editorTextView(
            markdown: "Before\n\nAfter", templates: [evening, morning], controller: controller,
            onAddTemplate: {
                chosen.append($0.name)
                controller.insertTemplate($0.body)
            }
        )
        XCTAssertTrue(view.becomeFirstResponder())
        settle(0.1)
        view.selectedRange = NSRange(location: 8, length: 0)

        let items = try actions(XCTUnwrap(templatesButton(view), "The bar has no templates button."))
        XCTAssertEqual(items.map(\.title), ["Evening", "Morning"], "The bar changed the order it was given.")
        items[0].performWithSender(nil, target: nil)
        settle()
        XCTAssertEqual(chosen, ["Evening"])
        XCTAssertEqual(view.text, "Before\n\n☐ Dishes\nAfter")
        XCTAssertTrue(view.isFirstResponder, "The keyboard went away.")
    }

    /// A template chosen in the middle of a "/" word would leave the word in the text.
    func testNoButtonWhileASlashCommandIsTyped() throws {
        let view = try editorTextView(markdown: "", templates: [EntryTemplate(name: "Morning")])
        XCTAssertTrue(view.becomeFirstResponder())
        settle(0.1)
        XCTAssertNotNil(try templatesButton(view))
        type("/", into: view)
        settle()
        XCTAssertNil(try templatesButton(view), "The button is there beside the slash commands.")
        view.deleteBackward()
        settle()
        XCTAssertNotNil(try templatesButton(view), "The button didn't come back.")
    }

    /// The button has to be there, a finger's size, and beside the "+", not scrolled out of sight.
    func testTheButtonHasItsPlaceInTheBar() throws {
        let bar = FormatBar()
        bar.showTemplates([EntryTemplate(name: "Morning")])
        bar.frame = CGRect(x: 0, y: 0, width: 375, height: 56)
        let host = UIView(frame: bar.frame)
        host.addSubview(bar)
        bar.widthAnchor.constraint(equalToConstant: 375).isActive = true
        host.layoutIfNeeded()

        func button(_ label: String, in view: UIView) -> UIButton? {
            if let found = view as? UIButton, found.accessibilityLabel == label { return found }
            return view.subviews.lazy.compactMap { button(label, in: $0) }.first
        }
        let add = try XCTUnwrap(button("Add", in: bar))
        let templates = try XCTUnwrap(button("Add Template", in: bar))
        let addFrame = add.convert(add.bounds, to: bar)
        let frame = templates.convert(templates.bounds, to: bar)
        XCTAssertEqual(frame.size, CGSize(width: 44, height: 44))
        XCTAssertEqual(frame.minX, addFrame.maxX, accuracy: 0.5)

        // It goes away with the last template, and comes back.
        bar.showTemplates([])
        XCTAssertNil(button("Add Template", in: bar))
        bar.showTemplates([EntryTemplate(name: "Evening")])
        XCTAssertEqual(button("Add Template", in: bar)?.menu?.children.map(\.title), ["Evening"])
    }
}
