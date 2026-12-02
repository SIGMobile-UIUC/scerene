//
//  WindowsMarkdownFormats.swift
//  Scerene
//
//  Windows only: turns MarkdownStyler's spans into CaretTextFormat values,
//  which WinUIBackend's CaretRichEditBox applies to its RichEditBox.
//  Your app never touches WinUI types directly.
//

#if canImport(WinUIBackend)
import WinUIBackend

enum WindowsMarkdownFormats {
    static func formats(for text: String) -> [CaretTextFormat] {
        MarkdownStyler.spans(for: text).map { span in
            switch span.style {
            case .normal:
                return CaretTextFormat(start: span.start, end: span.end,
                                       bold: false, italic: false, size: markdownBaseFontSize)
            case .heading(let level):
                return CaretTextFormat(start: span.start, end: span.end,
                                       bold: true, size: fontSize(forHeading: level))
            case .italic:
                return CaretTextFormat(start: span.start, end: span.end, italic: true)
            case .bold:
                return CaretTextFormat(start: span.start, end: span.end, bold: true)
            }
        }
    }
}
#endif