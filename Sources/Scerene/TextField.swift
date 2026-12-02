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
    @State var textInput: String = ""

    // Views are re-created on every update, so register the
    // Markdown hook only once instead of on every init.
    private static var didRegisterMarkdownHook = false

    init(normal: Bool) {
        #if canImport(AppKitBackend)
        if !normal {
            AppKitBackend.useCaretEditor = true
        }
        if !Self.didRegisterMarkdownHook {
            CaretTextView.addTextEditListener(listener: MacMarkdownApplier.apply)
            Self.didRegisterMarkdownHook = true
        }
        #elseif canImport(WinUIBackend)
        if !normal {
            WinUIBackend.useCaretEditor = true
        }
        if !Self.didRegisterMarkdownHook {
            CaretRichEditBox.addFormatProvider(WindowsMarkdownFormats.formats)
            Self.didRegisterMarkdownHook = true
        }
        #endif
    }

    var body: some View {
        TextEditor(text: $textInput)
    }
}