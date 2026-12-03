//
//  Tabs.swift
//  Scerene
//
//  Editor tabs, persisted to Application Support so they reopen with the app.
//  Works on macOS (AppKitBackend) and Windows (WinUIBackend).
//

#if canImport(AppKit)
import AppKit
#endif
#if os(Windows)
import ucrt
#endif
import Foundation
import SwiftCrossUI

struct EditorTab: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var text: String = ""
}

struct TabSession: Codable, Equatable {
    var tabs: [EditorTab]
    var selectedID: UUID?

    static let empty = TabSession(tabs: [EditorTab(title: "Untitled")], selectedID: nil)

    /// macOS: ~/Library/Application Support/Scerene/tabs.json
    /// Windows: %LOCALAPPDATA%\Scerene\tabs.json (or wherever Foundation maps
    /// Application Support to)
    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Scerene", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tabs.json")
    }

    static func load() -> TabSession {
        guard let data = try? Data(contentsOf: fileURL),
              let session = try? JSONDecoder().decode(TabSession.self, from: data),
              !session.tabs.isEmpty
        else { return .empty }
        return session
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    // MARK: Saving when the app quits

    /// Latest in-memory session, written to disk when the app quits.
    /// Not main-actor isolated, because Windows' exit hook may not run on
    /// the main actor. It's only written from the main thread.
    nonisolated(unsafe) static var current: TabSession?

    /// Call once at startup. Registers the platform's "app is quitting" hook.
    @MainActor static func installQuitHook() {
        guard !quitHookInstalled else { return }
        quitHookInstalled = true

        #if canImport(AppKit)
        // macOS: AppKit tells us right before the app terminates.
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            current?.save()
        }
        #elseif os(Windows)
        // Windows: WinUI has no "will terminate" notification, so use the C
        // runtime's exit hook. It runs when the app exits normally (e.g. the
        // last window is closed). The debounced autosave below covers any
        // case where it doesn't run.
        _ = atexit {
            TabSession.current?.save()
        }
        #endif
    }

    @MainActor private static var quitHookInstalled = false

    // MARK: Autosave while typing

    @MainActor private static var pendingSave: Task<Void, Never>?

    /// Saves `current` one second after the last change, so a crash or a
    /// missed quit hook loses at most a second of typing.
    @MainActor static func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            current?.save()
        }
    }
}

struct TabbedEditor: View {
    @State private var session = TabSession.load() {
        didSet {
            TabSession.current = session
            TabSession.scheduleSave()
        }
    }

    /// Becomes .inactive when you switch to another app or close the window.
    @Environment(\.appPhase) private var appPhase

    init() {
        TabSession.installQuitHook()
    }

    private var selectedIndex: Int {
        session.tabs.firstIndex { $0.id == session.selectedID } ?? 0
    }

    private var selectedText: Binding<String> {
        Binding(
            get: { session.tabs[selectedIndex].text },
            set: { newValue in
                session.tabs[selectedIndex].text = newValue
            }
        )
    }

    /// Only the set of tabs and the selection; text edits don't trigger a save.
    private var tabLayout: [UUID?] {
        session.tabs.map(\.id) + [session.selectedID]
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            TextField(normal: false, text: selectedText)
                .background(Color.black)
        }
        .onChange(of: tabLayout) { session.save() }
        // Save straight away when the app loses focus (switching apps,
        // closing the window). Works on both platforms.
        .onChange(of: appPhase) {
            if appPhase != .active {
                session.save()
            }
        }
    }

    private var tabBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(session.tabs) { tab in
                    TabButton(
                        title: tab.title,
                        isSelected: tab.id == session.tabs[selectedIndex].id,
                        onSelect: { session.selectedID = tab.id },
                        onClose: { close(tab.id) }
                    )
                }
                Button("+") { newTab() }
                    .buttonStyle(.plain)
                    .foregroundColor(.themeSecondary)
                    .padding(.horizontal, 10)
            }
            .padding(4)
        }
        .frame(height: 36)
    }

    private func newTab() {
        let tab = EditorTab(title: "Untitled")
        session.tabs.append(tab)
        session.selectedID = tab.id
    }

    private func close(_ id: UUID) {
        guard let index = session.tabs.firstIndex(where: { $0.id == id }) else { return }
        let wasSelected = index == selectedIndex
        session.tabs.remove(at: index)
        if session.tabs.isEmpty {
            session.tabs = [EditorTab(title: "Untitled")]
        }
        if wasSelected {
            session.selectedID = session.tabs[min(index, session.tabs.count - 1)].id
        }
    }
}

struct TabButton: View {
    let title: String
    let isSelected: Bool
    let onSelect: @MainActor @Sendable () -> Void
    let onClose: @MainActor @Sendable () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                Text(title)
                    .foregroundColor(isSelected ? .themeSecondary : .themeSecondary.opacity(0.6))
            }
            .buttonStyle(.plain)
            Button("×", action: onClose)
                .buttonStyle(.plain)
                .foregroundColor(.themeSecondary.opacity(isHovering || isSelected ? 0.8 : 0))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            isSelected ? Color.themeLink.opacity(0.35)
                : isHovering ? Color.themeLink.opacity(0.15) : Color.clear
        )
        .cornerRadius(6)
        .onHover { isHovering = $0 }
    }
}