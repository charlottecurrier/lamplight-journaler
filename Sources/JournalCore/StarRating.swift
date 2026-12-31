import Foundation

/// A rating is a run of stars in the text, some of them filled in: "Energy ★★★☆☆". The number of stars is the total.
///
/// It is plain text, the same in the file and in the editor, so it reads the same in any Markdown app. A template
/// holds the empty stars, and tapping a star in an entry fills the stars up to it.
enum StarRating {
    static let filled: UInt16 = 0x2605 // ★
    static let empty: UInt16 = 0x2606 // ☆

    /// How many stars a rating can be out of.
    static let totals = 3...10
    static let usualTotal = 5

    /// One rating in the text.
    struct Run: Equatable {
        /// The stars, as UTF-16 offsets. Each star is one unit.
        var range: Range<Int>
        var filled: Int
        var total: Int { range.count }
    }

    static func text(filled count: Int = 0, total: Int) -> String {
        let total = max(0, total)
        let count = min(max(count, 0), total)
        return String(repeating: "\u{2605}", count: count) + String(repeating: "\u{2606}", count: total - count)
    }

    // MARK: Finding ratings

    /// The ratings on a line. Filled stars come first and there are 3 to 10 in all: anything else is only text.
    /// Stars in code are code.
    static func runs(in doc: MarkdownDocument, line: MDLine) -> [Run] {
        switch line.kind {
        case .blank, .divider, .section, .media, .fence, .code: return []
        default: break
        }
        var found: [Run] = []
        var i = line.content.lowerBound
        let end = line.content.upperBound
        while i < end {
            guard isStar(doc.units[i]) else {
                i += 1
                continue
            }
            let start = i
            while i < end, doc.units[i] == filled { i += 1 }
            let count = i - start
            while i < end, doc.units[i] == empty { i += 1 }
            // A filled star after an empty one: not a rating. Skip the rest of these stars.
            let isMixed = i < end && isStar(doc.units[i])
            while i < end, isStar(doc.units[i]) { i += 1 }
            let range = start..<i
            let isCode = line.inlines.contains { $0.style.contains(.code) && $0.range.overlaps(range) }
            if !isMixed, !isCode, totals.contains(range.count) {
                found.append(Run(range: range, filled: count))
            }
        }
        return found
    }

    /// True for a line with a rating on it that hasn't been given: no star is filled in.
    static func isUnrated(_ doc: MarkdownDocument, _ line: MDLine) -> Bool {
        let ratings = runs(in: doc, line: line)
        return !ratings.isEmpty && ratings.allSatisfy { $0.filled == 0 }
    }

    /// True for a word that is only stars.
    static func isOnlyStars<S: StringProtocol>(_ word: S) -> Bool {
        !word.isEmpty && word.utf16.allSatisfy(isStar)
    }

    private static func isStar(_ unit: UInt16) -> Bool { unit == filled || unit == empty }

    // MARK: Changing a rating

    /// Fills the stars up to the one at `offset`. Tapping the last filled star empties them all, so a rating given by
    /// mistake can be taken back. Nil if there is no rating there.
    static func tapped(in text: String, at offset: Int, keeping selection: Range<Int>) -> TextEdit? {
        // Quick look first: most taps are not on a star.
        let units = Array(text.utf16)
        guard units.indices.contains(offset), isStar(units[offset]) else { return nil }
        let doc = MarkdownDocument(text)
        let line = doc.lines[doc.lineIndex(containing: offset)]
        guard let run = runs(in: doc, line: line).first(where: { $0.range.contains(offset) }) else { return nil }
        let wanted = offset - run.range.lowerBound + 1
        let count = wanted == run.filled ? 0 : wanted
        return TextEdit(
            range: run.range, replacement: self.text(filled: count, total: run.total), selection: selection
        )
    }

    /// Puts an empty rating at the end of the caret's line, after any label already there. If the line has a rating,
    /// its total changes instead, and the stars filled in stay as far as they fit.
    static func insertionEdit(total: Int, in doc: MarkdownDocument, selection: Range<Int>) -> TextEdit? {
        let total = min(max(total, totals.lowerBound), totals.upperBound)
        let line = doc.lines[doc.lineIndex(containing: selection.lowerBound)]
        switch line.kind {
        case .divider, .section, .media, .fence, .code: return nil
        default: break
        }

        let ratings = runs(in: doc, line: line)
        // The rating the caret is at, or the last one before it, or the first.
        if let run = ratings.last(where: { $0.range.lowerBound <= selection.lowerBound }) ?? ratings.first {
            let caret = run.range.lowerBound + total
            return TextEdit(
                range: run.range, replacement: text(filled: run.filled, total: total), selection: caret..<caret
            )
        }

        var end = line.range.upperBound
        if end > line.range.lowerBound, doc.units[end - 1] == 0x0D { end -= 1 } // Windows line ending
        let needsSpace = end > line.range.lowerBound && doc.units[end - 1] != 0x20
        let stars = (needsSpace ? " " : "") + text(total: total)
        let caret = end + stars.utf16.count
        return TextEdit(range: end..<end, replacement: stars, selection: caret..<caret)
    }
}
