//
//  CaretRichEditBox.swift
//  WinUIBackend
//
//  Windows counterpart of AppKitBackend's CaretTextView.
//
//  WinUI's TextBox has no property for the caret's colour, and no way to hide
//  the built-in caret. So CaretTextEditor puts the TextBox in a Grid with a
//  transparent Canvas on top, and draws its own coloured bar on that Canvas,
//  exactly where the real caret is. The bar is wider than the real caret, so
//  it covers it.
//
//  The swift-winui bindings don't include RichEditBox, so text styling
//  (Markdown) isn't possible on Windows yet. CaretTextFormat and the format
//  providers are kept so app code compiles unchanged on both platforms.
//

import Foundation
import UWP
import WinAppSDK
import WinUI
import WindowsFoundation

// MARK: - Settings used by the app and by WinUIBackend

extension WinUIBackend {
    /// Mirrors AppKitBackend.useCaretEditor. When true, createTextEditor()
    /// wraps its TextBox in a CaretTextEditor.
    public static var useCaretEditor = false
}

public enum CaretRichEditBox {
    /// Colour of the custom caret. Cyan by default.
    public static var caretColor = UWP.Color(a: 255, r: 0, g: 255, b: 255)

    /// Set the caret colour from your app without importing UWP.
    public static func setCaretColor(red: UInt8, green: UInt8, blue: UInt8) {
        caretColor = UWP.Color(a: 255, r: red, g: green, b: blue)
    }

    /// Width of the custom caret in pixels.
    public static var caretWidth: Double = 2.5

    /// Blink like the macOS caret. Safe now that the built-in caret is
    /// covered (see hidesSystemCaret).
    public static var blinks = true

    /// Seconds the caret takes to glide to a new position, like on macOS.
    /// 0 = jump instantly.
    public static var slideDuration: Double = 0.35

    /// Hides WinUI's own caret by painting a bar in the background colour
    /// over it. WinUI has no API to hide or recolour its caret, so this is
    /// the only way. It can shave a pixel off the letters next to the caret.
    public static var hidesSystemCaret = true

    /// Width of the background-coloured cover. Make it wider if a sliver of
    /// the built-in caret still shows; narrower if it clips letters.
    public static var coverWidth: Double = 4

    /// Colour of the cover. nil = match the theme (white in light mode,
    /// black in dark mode), which is the text editor's background in
    /// SwiftCrossUI. Set it if you give the editor a different background.
    public static var coverColor: UWP.Color? = nil

    /// Experiment: WinUI may draw its caret in the inverse of the text box's
    /// background colour (WPF does). The editor's background is fully
    /// transparent either way, but its hidden colour is set so the inverse
    /// matches the window: transparent white in dark mode (caret turns black),
    /// transparent black in light mode (caret turns white). Turn off if it
    /// changes nothing.
    public static var tintSystemCaretToBackground = true

    public static func setCoverColor(red: UInt8, green: UInt8, blue: UInt8) {
        coverColor = UWP.Color(a: 255, r: red, g: green, b: blue)
    }

    /// Divides measured caret positions by the display scale (e.g. 1.25 at
    /// 125%). Fixes the cyan caret drifting right a bit more per character on
    /// scaled displays. Turn off if it makes the caret drift left instead.
    public static var correctForDisplayScale = true

    /// WinUI measures caret positions relative to the window, not the text
    /// box. This subtracts the text box's own position in the window, so the
    /// caret stays aligned wherever the editor sits (e.g. under the tab bar).
    /// Turn off if the cyan caret ends up too high or too far left.
    public static var caretRectIsWindowRelative = true

    /// Prints caret positions and measurement errors to the console.
    /// Turn off once the caret behaves.
    public static var debugLogging = false

    /// Nudge the caret if it sits slightly off the real one on your machine.
    public static var offsetX: Double = 2.5
    public static var offsetY: Double = 0

    /// Functions that receive the editor's text and return formatting.
    /// Stored for API compatibility with macOS; not applied on Windows yet.
    public static var formatProviders: [(String) -> [CaretTextFormat]] = []

    public static func addFormatProvider(_ provider: @escaping (String) -> [CaretTextFormat]) {
        formatProviders.append(provider)
    }
}

/// One formatting instruction, in UTF-16 offsets. nil means "leave unchanged".
public struct CaretTextFormat {
    public var start: Int
    public var end: Int
    public var bold: Bool?
    public var italic: Bool?
    public var size: Double?

    public init(start: Int, end: Int, bold: Bool? = nil, italic: Bool? = nil, size: Double? = nil) {
        self.start = start
        self.end = end
        self.bold = bold
        self.italic = italic
        self.size = size
    }
}

// MARK: - The editor widget

/// A TextBox with a custom caret drawn on top of it.
final class CaretTextEditor: WinUI.Grid {
    /// The real text box. WinUIBackend reads and writes text through this.
    let textBox: TextBox

    private let overlay = Canvas()
    private let caret = WinUI.Rectangle()
    private let caretBrush = SolidColorBrush()
    private let caretTransform = TranslateTransform()

    // Background-coloured bar that sits on the real caret to hide it.
    private let cover = WinUI.Rectangle()
    private let coverBrush = SolidColorBrush()
    private let coverTransform = TranslateTransform()

    private var blinkTimer: WinAppSDK.DispatcherQueueTimer?
    private var slideTimer: WinAppSDK.DispatcherQueueTimer?

    /// Shared by the text box's background and its hover/focus background
    /// resources, so changing its colour updates all three.
    private let backgroundBrush = SolidColorBrush()
    private var backgroundIsForDark: Bool?

    private var isFocused = false
    private var isSyncing = false
    private var hasPosition = false
    private var lastMoveTime = Date.distantPast

    // Slide animation state
    private var slideStartTime = Date.distantPast
    private var slideFrom = (x: 0.0, y: 0.0)
    private var slideTo = (x: 0.0, y: 0.0)

    init(textBox: TextBox) {
        self.textBox = textBox
        super.init()

        // Use one brush for every background state so its colour can be
        // changed later, once the editor knows whether it's in dark mode.
        if CaretRichEditBox.tintSystemCaretToBackground {
            backgroundBrush.color = UWP.Color(a: 0, r: 0, g: 0, b: 0)
            textBox.background = backgroundBrush
            _ = textBox.resources.insert("TextControlBackgroundPointerOver", backgroundBrush)
            _ = textBox.resources.insert("TextControlBackgroundFocused", backgroundBrush)
            updateBackgroundTint()
        }

        // Grid stretches both children to its size: text box below, overlay above.
        children.append(textBox)
        children.append(overlay)

        // Clicks and typing must go to the text box, not the overlay.
        overlay.isHitTestVisible = false
        caret.isHitTestVisible = false
        cover.isHitTestVisible = false

        // The cover goes in first so the cyan caret draws on top of it.
        coverBrush.color = coverColor()
        cover.fill = coverBrush
        cover.width = CaretRichEditBox.coverWidth
        cover.height = 16
        cover.renderTransform = coverTransform
        cover.opacity = 0
        overlay.children.append(cover)

        caretBrush.color = CaretRichEditBox.caretColor
        caret.fill = caretBrush
        caret.width = CaretRichEditBox.caretWidth
        caret.height = 16
        caret.renderTransform = caretTransform
        caret.opacity = 0
        overlay.children.append(caret)

        // Re-position whenever the caret could have moved.
        textBox.selectionChanged.addHandler { [weak self] _, _ in
            self?.scheduleSync()
        }
        textBox.textChanged.addHandler { [weak self] _, _ in
            self?.scheduleSync()
        }
        textBox.gotFocus.addHandler { [weak self] _, _ in
            guard let self else { return }
            self.isFocused = true
            self.lastMoveTime = Date()
            self.caret.opacity = 1
            self.scheduleSync()
        }
        textBox.lostFocus.addHandler { [weak self] _, _ in
            self?.isFocused = false
            self?.updateVisibility()
        }
        textBox.sizeChanged.addHandler { [weak self] _, _ in
            self?.scheduleSync(animated: false)
        }

        // Fires after the text box lays out new text but before that frame is
        // drawn, so the cover is already on the real caret when the frame
        // appears. Without this, fast typing shows the real caret for a frame.
        textBox.layoutUpdated.addHandler { [weak self] _, _ in
            guard let self, self.isFocused, !self.isSyncing else { return }
            self.syncPosition(animated: true)
        }

        startBlinkTimer()
    }

    deinit {
        try? blinkTimer?.stop()
        try? slideTimer?.stop()
    }

    // MARK: Positioning

    /// The text box updates its layout after these events fire, so wait
    /// one turn of the dispatcher queue before reading the caret position.
    private func scheduleSync(animated: Bool = true) {
        guard let queue = WinAppSDK.DispatcherQueue.getForCurrentThread() else {
            syncPosition(animated: animated)
            return
        }
        _ = try? queue.tryEnqueue { [weak self] in
            self?.syncPosition(animated: animated)
        }
    }

    /// Where the real caret is, in the text box's coordinates.
    ///
    /// The caret sits right after character `index - 1`, so we always ask for
    /// the trailing edge of the character before it. (Asking for the leading
    /// edge of the character after it can fail mid-text.)
    private func caretRect() -> WindowsFoundation.Rect? {
        let length = textBox.text.utf16.count
        let index = min(max(Int(textBox.selectionStart), 0), length)
        let fallbackHeight = Float(max(textBox.fontSize * 1.33, 16))

        // Where the text box's top-left corner is, in the same units WinUI
        // uses for its measurements.
        let start = textBoxOriginInMeasurementUnits()

        // Empty box, or caret before the first character: top-left corner.
        if length == 0 || index == 0 {
            var height = fallbackHeight
            if length > 0, let first = measure(index: 0, trailingEdge: true) {
                height = first.height
            }
            return WindowsFoundation.Rect(x: start.x, y: start.y, width: 0, height: height)
        }

        guard let before = measure(index: index - 1, trailingEdge: true) else {
            return nil
        }

        // Right after Enter: the character before the caret is a line break,
        // whose edge is on the line above. The caret is at the start of the
        // next line instead.
        let text = Array(textBox.text.utf16)
        let previous = text[index - 1]
        let isLineBreak = previous == 13 || previous == 10  // "\r" or "\n"
        if isLineBreak {
            return WindowsFoundation.Rect(
                x: start.x,
                y: before.y + before.height,
                width: 0,
                height: before.height
            )
        }

        // Start of a word-wrapped line: the previous character's edge is at the
        // end of the line above, but the caret shows at the start of the next.
        // If the next character is on a lower line, use its leading edge.
        if index < length,
           let after = measure(index: index, trailingEdge: false, quiet: true),
           after.y > before.y + before.height / 2
        {
            return after
        }

        return before
    }

    /// The text box's top-left corner in window coordinates (scaled units),
    /// or (0, 0) if caretRectIsWindowRelative is off.
    private func textBoxOriginInWindow() -> (x: Double, y: Double) {
        guard CaretRichEditBox.caretRectIsWindowRelative,
              let transform = try? textBox.transformToVisual(nil),
              let point = try? transform.transformPoint(WindowsFoundation.Point(x: 0, y: 0))
        else { return (0, 0) }
        return (Double(point.x), Double(point.y))
    }

    /// Same corner, but in the raw units getRectFromCharacterIndex returns
    /// (i.e. before dividing by the display scale).
    private func textBoxOriginInMeasurementUnits() -> (x: Float, y: Float) {
        let origin = textBoxOriginInWindow()
        let scale = displayScale()
        return (Float(origin.x * scale), Float(origin.y * scale))
    }

    /// The display scale WinUI renders at: 1.0 at 100%, 1.25 at 125%, etc.
    private func displayScale() -> Double {
        guard CaretRichEditBox.correctForDisplayScale,
              let root = textBox.xamlRoot else { return 1 }
        let scale = root.rasterizationScale
        return scale > 0 ? scale : 1
    }

    private func measure(index: Int, trailingEdge: Bool, quiet: Bool = false) -> WindowsFoundation.Rect? {
        do {
            return try textBox.getRectFromCharacterIndex(Int32(index), trailingEdge)
        } catch {
            if CaretRichEditBox.debugLogging && !quiet {
                print("[Caret] getRectFromCharacterIndex(\(index), \(trailingEdge)) failed: \(error)")
            }
            return nil
        }
    }

    private func syncPosition(animated: Bool) {
        // Changing sizes below can trigger another layout pass, which calls
        // back in here; don't re-enter.
        isSyncing = true
        defer { isSyncing = false }

        caretBrush.color = CaretRichEditBox.caretColor
        setSize(of: caret, width: CaretRichEditBox.caretWidth)
        updateBackgroundTint()

        guard let rect = caretRect() else {
            // Couldn't find the real caret: hide ours rather than leave it
            // in a stale spot.
            caret.opacity = 0
            cover.opacity = 0
            return
        }

        // On scaled displays the measurement comes back in physical pixels,
        // but the overlay is laid out in scaled units, so convert.
        let scale = displayScale()
        let origin = textBoxOriginInWindow()
        let caretX = Double(rect.x) / scale - origin.x
        let caretY = Double(rect.y) / scale - origin.y
        let caretHeight = Double(rect.height) / scale

        // Centre the bar on the caret's edge so it covers the built-in caret.
        let target = (
            x: caretX - CaretRichEditBox.caretWidth / 2 + CaretRichEditBox.offsetX,
            y: caretY + CaretRichEditBox.offsetY
        )
        setSize(of: caret, height: max(caretHeight, 1))

        // The cover jumps straight to the real caret (it never slides or
        // blinks), and is a little taller so no tip of the real caret shows.
        coverBrush.color = coverColor()
        setSize(of: cover, width: CaretRichEditBox.coverWidth, height: max(caretHeight, 1) + 2)
        coverTransform.x = caretX - CaretRichEditBox.coverWidth / 2 + CaretRichEditBox.offsetX
        coverTransform.y = target.y - 1

        let moved = !hasPosition || target.x != slideTo.x || target.y != slideTo.y
        if moved && CaretRichEditBox.debugLogging {
            print("[Caret] start=\(textBox.selectionStart) length=\(textBox.text.utf16.count) rect=(\(rect.x), \(rect.y), h \(rect.height)) scale=\(scale) editorAt=(\(origin.x), \(origin.y)) drawnAt=(\(caretX), \(caretY))")
        }
        if moved {
            lastMoveTime = Date()
            caret.opacity = 1  // stay solid right after moving
        }

        if animated && hasPosition && moved && CaretRichEditBox.slideDuration > 0 {
            startSlide(to: target)
        } else if moved {
            try? slideTimer?.stop()
            slideTo = target
            caretTransform.x = target.x
            caretTransform.y = target.y
        }

        hasPosition = true
        updateVisibility()
    }

    // MARK: Slide animation

    private func startSlide(to target: (x: Double, y: Double)) {
        slideFrom = (caretTransform.x, caretTransform.y)
        slideTo = target
        slideStartTime = Date()

        if slideTimer == nil {
            slideTimer = makeTimer(milliseconds: 16) { [weak self] in
                self?.slideStep()
            }
        }
        try? slideTimer?.start()
    }

    private func slideStep() {
        let duration = max(CaretRichEditBox.slideDuration, 0.001)
        let progress = min(Date().timeIntervalSince(slideStartTime) / duration, 1)
        let eased = 1 - pow(1 - progress, 3)  // ease-out

        caretTransform.x = slideFrom.x + (slideTo.x - slideFrom.x) * eased
        caretTransform.y = slideFrom.y + (slideTo.y - slideFrom.y) * eased

        if progress >= 1 {
            try? slideTimer?.stop()
        }
    }

    // MARK: Blinking and visibility

    private func startBlinkTimer() {
        blinkTimer = makeTimer(milliseconds: 500) { [weak self] in
            self?.blinkTick()
        }
        try? blinkTimer?.start()
    }

    private func blinkTick() {
        // Nothing to draw while the box doesn't have focus.
        guard isFocused else { return }

        // Catch caret moves that fire no event, such as scrolling.
        syncPosition(animated: true)

        guard shouldShowCaret else { return }
        let solidAfterMove = Date().timeIntervalSince(lastMoveTime) < 0.5
        if !CaretRichEditBox.blinks || solidAfterMove {
            caret.opacity = 1
        } else {
            caret.opacity = caret.opacity > 0 ? 0 : 1
        }
    }

    /// Only show the caret when the box has focus and nothing is selected.
    private var shouldShowCaret: Bool {
        isFocused && hasPosition && textBox.selectionLength == 0
    }

    /// Hides the caret when it shouldn't show. Turning it back on is left to
    /// moves, focus and the blink timer, so this never undoes a blink.
    private func updateVisibility() {
        if !shouldShowCaret {
            caret.opacity = 0
        } else if !CaretRichEditBox.blinks {
            caret.opacity = 1
        }
        cover.opacity = (shouldShowCaret && CaretRichEditBox.hidesSystemCaret) ? 1 : 0
    }

    /// Keeps the background fully transparent, but picks its hidden colour so
    /// WinUI's caret (if it's drawn as the inverse) matches the window.
    private func updateBackgroundTint() {
        guard CaretRichEditBox.tintSystemCaretToBackground else { return }
        let isDark = textBox.actualTheme == .dark
        guard isDark != backgroundIsForDark else { return }
        backgroundIsForDark = isDark
        let level: UInt8 = isDark ? 255 : 0
        backgroundBrush.color = UWP.Color(a: 0, r: level, g: level, b: level)
    }

    /// The colour that hides the real caret: the editor's background.
    private func coverColor() -> UWP.Color {
        if let color = CaretRichEditBox.coverColor {
            return color
        }
        return textBox.actualTheme == .dark
            ? UWP.Color(a: 255, r: 0, g: 0, b: 0)
            : UWP.Color(a: 255, r: 255, g: 255, b: 255)
    }

    // MARK: Helpers

    /// Only touches width/height when they change, so syncing doesn't keep
    /// triggering new layout passes.
    private func setSize(of rect: WinUI.Rectangle, width: Double? = nil, height: Double? = nil) {
        if let width, rect.width != width {
            rect.width = width
        }
        if let height, rect.height != height {
            rect.height = height
        }
    }

    private func makeTimer(milliseconds: Int64, _ action: @escaping () -> Void) -> WinAppSDK.DispatcherQueueTimer? {
        guard let queue = WinAppSDK.DispatcherQueue.getForCurrentThread(),
              let timer = try? queue.createTimer() else { return nil }
        // TimeSpan counts in 100-nanosecond units.
        timer.interval = WindowsFoundation.TimeSpan(duration: milliseconds * 10_000)
        timer.isRepeating = true
        timer.tick.addHandler { _, _ in action() }
        return timer
    }
}