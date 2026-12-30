import XCTest
#if canImport(JournalCore)
@testable import JournalCore
#else
@testable import Lamplight
#endif

final class StarRatingTests: XCTestCase {
    private func runs(_ text: String) -> [StarRating.Run] {
        let doc = MarkdownDocument(text)
        return doc.lines.flatMap { StarRating.runs(in: doc, line: $0) }
    }

    private func tap(_ text: String, at offset: Int) -> String? {
        StarRating.tapped(in: text, at: offset, keeping: 0..<0)?.applied(to: text)
    }

    private func rate(_ text: String, total: Int, caret: Int) -> (text: String, caret: Int)? {
        guard let edit = MarkdownEditing.apply(.rating(total: total), to: text, selection: caret..<caret) else { return nil }
        return (edit.applied(to: text), edit.selection.lowerBound)
    }

    // MARK: Finding

    func testFindsARatingWithItsTotal() {
        XCTAssertEqual(runs("Energy ★★★☆☆"), [StarRating.Run(range: 7..<12, filled: 3)])
        XCTAssertEqual(runs("Energy ★★★☆☆").first?.total, 5)
        XCTAssertEqual(runs("☆☆☆").first?.filled, 0)
        XCTAssertEqual(runs("★★★★★★★★★★").first?.filled, 10)
        XCTAssertEqual(runs("- Food ★☆☆ and service ★★☆").map(\.filled), [1, 2])
        XCTAssertEqual(runs("## Sleep ★★☆☆").first?.total, 4)
    }

    func testOtherStarsAreOnlyText() {
        XCTAssertTrue(runs("★☆").isEmpty)
        XCTAssertTrue(runs("★☆★☆☆").isEmpty)
        XCTAssertTrue(runs("☆☆☆☆☆☆☆☆☆☆☆").isEmpty)
        XCTAssertTrue(runs("`☆☆☆`").isEmpty)
        XCTAssertTrue(runs("```\n☆☆☆\n```").isEmpty)
        XCTAssertTrue(runs("--- ☆☆☆ ---").isEmpty)
    }

    // MARK: Tapping

    func testTappingFillsUpToTheStar() {
        XCTAssertEqual(tap("Energy ☆☆☆☆☆", at: 9), "Energy ★★★☆☆")
        XCTAssertEqual(tap("Energy ★★★☆☆", at: 7), "Energy ★☆☆☆☆")
        XCTAssertEqual(tap("Energy ★★★☆☆", at: 11), "Energy ★★★★★")
    }

    func testTappingTheLastFilledStarClears() {
        XCTAssertEqual(tap("Energy ★★★☆☆", at: 9), "Energy ☆☆☆☆☆")
        XCTAssertEqual(tap("★☆☆", at: 0), "☆☆☆")
    }

    func testTappingElsewhereDoesNothing() {
        XCTAssertNil(tap("Energy ★★★☆☆", at: 6))
        XCTAssertNil(tap("Energy ★★★☆☆", at: 12))
        XCTAssertNil(tap("Energy ★★★☆☆", at: -1))
        XCTAssertNil(tap("★☆", at: 0))
    }

    func testTappingChangesOnlyThatRating() {
        let text = "A ☆☆☆\nB ★☆☆\n"
        XCTAssertEqual(tap(text, at: 10), "A ☆☆☆\nB ★★★\n")
        XCTAssertEqual(StarRating.tapped(in: text, at: 10, keeping: 3..<4)?.selection, 3..<4)
    }

    // MARK: Adding

    func testAddsStarsAfterTheLabel() {
        XCTAssertEqual(rate("Energy", total: 5, caret: 2)?.text, "Energy ☆☆☆☆☆")
        XCTAssertEqual(rate("Energy", total: 5, caret: 2)?.caret, 12)
        XCTAssertEqual(rate("Energy ", total: 3, caret: 7)?.text, "Energy ☆☆☆")
        XCTAssertEqual(rate("", total: 10, caret: 0)?.text, "☆☆☆☆☆☆☆☆☆☆")
        XCTAssertEqual(rate("a\r\nb", total: 3, caret: 0)?.text, "a ☆☆☆\r\nb")
    }

    func testChangesTheTotalOfStarsAlreadyThere() {
        XCTAssertEqual(rate("Energy ★★☆☆☆ ok", total: 10, caret: 0)?.text, "Energy ★★☆☆☆☆☆☆☆☆ ok")
        XCTAssertEqual(rate("★★★★☆", total: 3, caret: 5)?.text, "★★★")
        XCTAssertEqual(rate("A ☆☆☆ B ☆☆☆", total: 4, caret: 11)?.text, "A ☆☆☆ B ☆☆☆☆")
    }

    func testStaysInRangeAndOutOfSpecialLines() {
        XCTAssertEqual(rate("", total: 99, caret: 0)?.text.count, 10)
        XCTAssertNil(rate("---", total: 5, caret: 0))
        XCTAssertNil(rate("--- Evening ---", total: 5, caret: 5))
        XCTAssertNil(rate("![](photos/A.jpg)", total: 5, caret: 0))
        XCTAssertNil(rate("```\nx\n```", total: 5, caret: 4))
    }

    func testSlashRating() {
        let edit = MarkdownEditing.intercept(text: "Energy /rating", range: 14..<14, replacement: " ")
        XCTAssertEqual(edit?.applied(to: "Energy /rating"), "Energy ☆☆☆☆☆")
    }

    // MARK: The file, titles and templates

    func testStarsAreTheSameInTheFileAndTheEditor() {
        let markdown = "- Energy ★★☆☆☆\n☆☆☆\n"
        XCTAssertEqual(EditorText.toMarkdown(EditorText.fromMarkdown(markdown)), markdown)
        XCTAssertEqual(MarkdownHTML.render("Energy ★★☆"), "<p>Energy ★★☆</p>")
    }

    func testWordsMakeTheTitleBeforeStars() {
        let answered = EntryText.summarize(body: "## Sleep\n★★★☆☆\n\n## Day\nA long walk.\n", answersFirst: true)
        XCTAssertEqual(answered.title, "A long walk.")
        XCTAssertEqual(answered.preview, "★★★☆☆")
        XCTAssertEqual(EntryText.summarize(body: "☆☆☆\n\nHello", answersFirst: false).title, "Hello")
        XCTAssertEqual(EntryText.summarize(body: "## Sleep\nEnergy ★★☆\n", answersFirst: true).title, "Energy ★★☆")
    }

    func testStarsNotFilledInAreLeftOutOfAnEntrysSummary() {
        let summary = EntryText.summarize(body: "Energy ☆☆☆\n\nA walk.\n", answersFirst: true)
        XCTAssertEqual(summary, EntrySummary(title: "A walk.", preview: "Energy"))
        XCTAssertEqual(EntryText.summarize(body: "☆☆☆\nA walk.\n", answersFirst: true).preview, "")
        XCTAssertEqual(EntryText.summarize(body: "- ☆☆☆\nA walk.\n", answersFirst: true).preview, "")
    }

    func testWordsBesideEmptyStarsStayInTheSummary() {
        let summary = EntryText.summarize(body: "Energy ☆☆☆☆☆ tired all day", answersFirst: true)
        XCTAssertEqual(summary.title, "Energy tired all day")
    }

    func testStarsAreNotWords() {
        XCTAssertEqual(Entry(journalID: UUID(), body: "Energy ★★☆ today").wordCount, 2)
    }

    private let template = "## Sleep\n☆☆☆☆☆\n\n## Day\n\n"

    func testAnUnratedTemplateHeadingIsRemoved() {
        let body = "## Sleep\n☆☆☆☆☆\n\n## Day\n\nA walk.\n"
        XCTAssertEqual(TemplateText.removingEmptyHeadings(from: body, template: template), "## Day\n\nA walk.\n")
    }

    func testARatedHeadingIsKept() {
        let body = "## Sleep\n★★☆☆☆\n\n## Day\n\n"
        XCTAssertEqual(TemplateText.removingEmptyHeadings(from: body, template: template), "## Sleep\n★★☆☆☆\n")
    }

    func testStarsThePersonAddedAreKept() {
        let body = "## Day\n\nCoffee ☆☆☆\n"
        XCTAssertEqual(TemplateText.removingEmptyHeadings(from: body, template: template), body)
    }

    func testOneRatedLineKeepsTheOthersUnderItsHeading() {
        let template = "--- Check in ---\nEnergy ☆☆☆\nMood ☆☆☆\n"
        let body = "--- Check in ---\nEnergy ★☆☆\nMood ☆☆☆\n"
        XCTAssertEqual(TemplateText.removingEmptyHeadings(from: body, template: template), body)
        XCTAssertEqual(TemplateText.removingEmptyHeadings(from: template, template: template), "")
    }

    func testTheCaretStartsAfterTheStars() {
        XCTAssertEqual(TemplateText.initialCaret(inEditorText: template), 15)
        XCTAssertEqual(TemplateText.initialCaret(inEditorText: "## Sleep\n☆☆☆"), 12)
        // Under a section too, so typing never lands on the section's own line.
        XCTAssertEqual(TemplateText.initialCaret(inEditorText: "--- In ---\nA ☆☆☆\nB ☆☆☆\n"), 23)
        // A heading with stars is the next question, not stars under this one.
        XCTAssertEqual(TemplateText.initialCaret(inEditorText: "## Day\n## Mood ☆☆☆\n\n"), 6)
    }
}
