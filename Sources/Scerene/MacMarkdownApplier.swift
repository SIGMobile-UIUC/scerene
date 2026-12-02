//
//  MacMarkdownApplier.swift
//  Scerene
//
//  macOS only: applies MarkdownStyler's spans to an NSTextView.
//

#if canImport(AppKit)
import AppKit

enum MacMarkdownApplier {
    static func apply(to textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let spans = MarkdownStyler.spans(for: textView.string)
        let fonts = NSFontManager.shared

        storage.beginEditing()
        defer { storage.endEditing() }

        for span in spans {
            let range = NSRange(location: span.start, length: span.end - span.start)
            guard NSMaxRange(range) <= storage.length else { continue }

            switch span.style {
            case .normal:
                storage.enumerateAttribute(.font, in: range) { value, subRange, _ in
                    let current = (value as? NSFont) ?? .systemFont(ofSize: NSFont.systemFontSize)
                    var plain = fonts.convert(current, toNotHaveTrait: [.boldFontMask, .italicFontMask])
                    plain = fonts.convert(plain, toSize: CGFloat(markdownBaseFontSize))
                    storage.addAttribute(.font, value: plain, range: subRange)
                }

            case .heading(let level):
                let font = NSFont.boldSystemFont(ofSize: CGFloat(fontSize(forHeading: level)))
                storage.addAttribute(.font, value: font, range: range)

            case .italic:
                addTrait(.italicFontMask, in: range, of: storage)

            case .bold:
                addTrait(.boldFontMask, in: range, of: storage)
            }
        }
    }

    private static func addTrait(_ trait: NSFontTraitMask, in range: NSRange, of storage: NSTextStorage) {
        storage.enumerateAttribute(.font, in: range) { value, subRange, _ in
            let current = (value as? NSFont) ?? .systemFont(ofSize: NSFont.systemFontSize)
            let converted = NSFontManager.shared.convert(current, toHaveTrait: trait)
            storage.addAttribute(.font, value: converted, range: subRange)
        }
    }
}
#endif