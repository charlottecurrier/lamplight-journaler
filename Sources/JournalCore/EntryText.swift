import Foundation

struct EntrySummary: Equatable {
    var title: String
    var preview: String
}

extension Entry {
    /// A title and short preview for list rows, taken from the text.
    ///
    /// For entries made from a template the body starts with a question heading.
    /// There the first answer line is the title, because every entry from that template shares the questions.
    func summary(maxPreview: Int = 180) -> EntrySummary {
        EntryText.summarize(body: body, answersFirst: templateID != nil, maxPreview: maxPreview)
    }

    var wordCount: Int {
        MediaLine.stripped(body).split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .filter { !StarRating.isOnlyStars($0) }
            .count
    }

    /// Case- and accent-insensitive match on the text and location name.
    func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if MediaLine.stripped(body).range(of: q, options: options) != nil { return true }
        if let name = location?.name, name.range(of: q, options: options) != nil { return true }
        return false
    }
}

enum EntryText {
    static func summarize(body: String, answersFirst: Bool, maxPreview: Int = 180) -> EntrySummary {
        // Each line as it is shown, and whether it holds a rating.
        let found = body
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !isSection($0) && !isPicture($0) }
            // Stars nobody filled in say nothing about an entry. The words beside them stay.
            .map { (text: answersFirst ? withoutEmptyRatings($0) : $0, rated: hasRating($0)) }
            .filter { !$0.text.isEmpty }
        let lines = found.map(\.text)
        guard !lines.isEmpty else { return EntrySummary(title: "", preview: "") }

        func isHeading(_ line: String) -> Bool { line.hasPrefix("#") }

        // Words make a better title than stars, so a rating is the title only if there is nothing else.
        var titleIndex = lines.firstIndex { !StarRating.isOnlyStars($0) } ?? 0
        if answersFirst, let firstAnswer = found.firstIndex(where: { !isHeading($0.text) && !$0.rated })
            ?? lines.firstIndex(where: { !isHeading($0) }) {
            titleIndex = firstAnswer
        }

        var restLines: [String] = []
        for (index, line) in lines.enumerated() where index != titleIndex {
            if answersFirst && isHeading(line) { continue }
            restLines.append(clean(line))
        }

        var preview = restLines.joined(separator: " ")
        if preview.count > maxPreview {
            preview = String(preview.prefix(maxPreview)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return EntrySummary(title: clean(lines[titleIndex]), preview: preview)
    }

    /// A line like "--- Evening ---". It divides an entry, so it is no use as a title or preview.
    static func isSection(_ line: String) -> Bool {
        guard line.hasPrefix("---") else { return false }
        let doc = MarkdownDocument(line)
        return doc.lines.count == 1 && doc.lines[0].kind == .section
    }

    /// A line like "![](photos/ABC.jpg)". It holds a picture, not words.
    static func isPicture(_ line: String) -> Bool {
        guard line.hasPrefix("![") else { return false }
        let doc = MarkdownDocument(line)
        return doc.lines.count == 1 && doc.lines[0].kind == .media
    }

    /// The line without any rating that has no star filled in.
    private static func withoutEmptyRatings(_ line: String) -> String {
        guard line.contains("\u{2606}") else { return line }
        let doc = MarkdownDocument(line)
        guard doc.lines.count == 1 else { return line }
        let unrated = StarRating.runs(in: doc, line: doc.lines[0]).filter { $0.filled == 0 }
        guard !unrated.isEmpty else { return line }
        var units = doc.units
        for run in unrated.reversed() {
            // One of the two spaces around the stars goes with them.
            let hasSpaces = run.range.lowerBound > 0 && units[run.range.lowerBound - 1] == 0x20
                && run.range.upperBound < units.count && units[run.range.upperBound] == 0x20
            units.removeSubrange(run.range.lowerBound..<(run.range.upperBound + (hasSpaces ? 1 : 0)))
        }
        let rest = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespaces)
        // Only a list, quote or heading mark is left: the line was nothing but stars.
        return rest.allSatisfy { "-*+>#[] ".contains($0) } ? "" : rest
    }

    private static func hasRating(_ line: String) -> Bool {
        guard line.contains("\u{2605}") || line.contains("\u{2606}") else { return false }
        let doc = MarkdownDocument(line)
        return doc.lines.count == 1 && !StarRating.runs(in: doc, line: doc.lines[0]).isEmpty
    }

    /// Removes heading marks, bullets and quote marks from the start of a line.
    private static func clean(_ line: String) -> String {
        var s = Substring(line)
        while s.hasPrefix("#") { s = s.dropFirst() }
        s = Substring(s.trimmingCharacters(in: .whitespaces))
        for marker in ["- ", "* ", "> "] where s.hasPrefix(marker) {
            s = s.dropFirst(marker.count)
            break
        }
        for box in ["[ ] ", "[x] ", "[X] "] where s.hasPrefix(box) {
            s = s.dropFirst(box.count)
            break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}
