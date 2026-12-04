//
//  TextField.swift
//  Scerene
//
//  Created by John on 11/3/26.
//

#if canImport(AppKitBackend)
import AppKitBackend
#elseif canImport(WinUIBackend)
import WinUIBackend
#endif
import SwiftCrossUI

struct TextField: View {
    /// Text owned by the caller (e.g. the selected tab in TabbedEditor).
    private let externalText: Binding<String>?

    /// Used only when no `text:` binding is passed in.
    @State private var ownText: String = ""

    // Views are re-created on every update, so register the
    // Markdown hook only once instead of on every init.
    private static var didRegisterMarkdownHook = false

    /// Editor that edits text you own, e.g. `TextField(normal: false, text: $myText)`.
    init(normal: Bool, text: Binding<String>) {
        self.externalText = text
        Self.configure(normal: normal)
    }

    /// Editor that keeps its own text.
    init(normal: Bool) {
        self.externalText = nil
        Self.configure(normal: normal)
    }

    var body: some View {
        TextEditor(text: externalText ?? $ownText)
    }

    private static func configure(normal: Bool) {
        #if canImport(AppKitBackend)
        if !normal {
            AppKitBackend.useCaretEditor = true
        }
        if !didRegisterMarkdownHook {
            CaretTextView.addTextEditListener(listener: MacMarkdownApplier.apply)
            didRegisterMarkdownHook = true
        }
        #elseif canImport(WinUIBackend)
        if !normal {
            WinUIBackend.useCaretEditor = true
        }
        if !didRegisterMarkdownHook {
            CaretRichEditBox.addFormatProvider(WindowsMarkdownFormats.formats)
            didRegisterMarkdownHook = true
        }
        #endif
    }
}