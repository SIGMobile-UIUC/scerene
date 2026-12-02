//
//  MarkdownStyling.swift
//  Scerene
//
//  Platform-neutral Markdown parsing. Compiles on macOS and Windows.
//  Produces style spans as UTF-16 offsets, which both NSTextStorage (macOS)
//  and RichEditBox (Windows) use for their character positions.
//

import Foundation
import Markdown

// MARK: - Style spans

enum MarkdownStyle {
    case normal
    case heading(level: Int)
    case italic
    case bold
}

struct StyleSpan {
    let style: MarkdownStyle
    let start: Int  // UTF-16 offset
    let end: Int    // UTF-16 offset
}

let markdownBaseFontSize: Double = 16

func fontSize(forHeading level: Int) -> Double {
    switch level {
    case 1: return 30
    case 2: return 26
    case 3: return 22
    default: return markdownBaseFontSize
    }
}

// MARK: - Collector (moved unchanged from TextField.swift)

struct HeadingRangeCollector: MarkupWalker {
    var normalDetails: [(text: String, range: SourceRange?)] = []
    var rangeDetails: [(level: Int, text: String, range: SourceRange?)] = []
    var italicDetails: [(text: String, range: SourceRange?)] = []
    var boldDetails: [(text: String, range: SourceRange?)] = []

    // Automatically called by the walker whenever a heading node is encountered
    mutating func visitHeading(_ heading: Heading) {
        let headingText = heading.format().trimmingCharacters(in: .whitespacesAndNewlines)

        var level = 0
        if headingText[index: heading.level] == " " {       // Only change the heading level
            level = heading.level                           // if we have a space between our hashtag and other stuff
        }

        rangeDetails.append((
            level: level,               // The number of hashtags
            text: headingText,          // The actual text, may do post-processing on this
            range: heading.range        // The range within the string. 1:1..<1:10, for example, denotes
                                        // the first ten characters of the first line
        ))
        descendInto(heading)
    }

    // Visit italicized text
    mutating func visitEmphasis(_ emphasis: Emphasis) -> () {
        italicDetails.append((
            text: emphasis.format(),
            range: emphasis.range
        ))
        descendInto(emphasis)
    }

    // Visit bolded text
    mutating func visitStrong(_ strong: Strong) -> () {
        boldDetails.append((
            text: strong.format(),
            range: strong.range
        ))
        descendInto(strong)
    }

    // Visit normal text
    mutating func visitText(_ text: Markdown.Text) -> () {
        normalDetails.append((
            text: text.format(),
            range: text.range
        ))
    }
}

// MARK: - Styler

enum MarkdownStyler {
    /// Parses `text` and returns spans in the order they should be applied:
    /// normal first, then headings, then italic, then bold.
    static func spans(for text: String) -> [StyleSpan] {
        var collector = HeadingRangeCollector()
        collector.visit(Document(parsing: text))

        // RichEditBox uses "\r" line breaks; .newlines covers "\r" and "\n".
        let lines = text.components(separatedBy: .newlines)

        // Convert a Markdown line:column location into a UTF-16 offset.
        func offset(_ location: SourceLocation) -> Int? {
            guard location.line >= 1, location.line <= lines.count else { return nil }
            var total = 0
            for i in 0..<(location.line - 1) {
                total += lines[i].utf16.count + 1   // +1 for the line break
            }
            let column = max(0, location.column - 1)
            guard column <= lines[location.line - 1].utf16.count else { return nil }
            return total + column
        }

        func span(_ style: MarkdownStyle, _ range: SourceRange?) -> StyleSpan? {
            guard let range,
                  let start = offset(range.lowerBound),
                  let end = offset(range.upperBound) else { return nil }
            return StyleSpan(style: style, start: start, end: max(start, end))
        }

        return collector.normalDetails.compactMap { span(.normal, $0.range) }
             + collector.rangeDetails.compactMap { span(.heading(level: $0.level), $0.range) }
             + collector.italicDetails.compactMap { span(.italic, $0.range) }
             + collector.boldDetails.compactMap { span(.bold, $0.range) }
    }
}