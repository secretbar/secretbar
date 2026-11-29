// Quick search (⌥⌘S from any app), the global key and the navigation into the windows (014, 044).
import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

// MARK: navigation

// Opens the windows, optionally on one secret. SwiftUI gives `openWindow` and `openSettings` only
// to views, so the app keeps them here when the first view appears.
@MainActor
@Observable
final class Navigation {
    static let shared = Navigation()
    var selection: String?
    var sidebar: SidebarItem = .all

    // A click on a notification can start the app before the first view: the request waits (043).
    @ObservationIgnored private var mainPending = false
    @ObservationIgnored private var settingsPending = false
    @ObservationIgnored var openMain: (() -> Void)? { didSet { if mainPending, openMain != nil { showMain() } } }
    @ObservationIgnored var openSettings: (() -> Void)? { didSet { if settingsPending, openSettings != nil { showSettings() } } }

    func select(_ name: String?) {
        if let n = name { selection = n; sidebar = .all }
        showMain()
    }

    func show(_ item: SidebarItem) {
        sidebar = item
        showMain()
    }

    func showMain() {
        mainPending = openMain == nil
        guard let open = openMain else { return }
        NSApp.setActivationPolicy(.regular)
        open()
        NSApp.activate()
    }

    func showSettings() {
        settingsPending = openSettings == nil
        guard let open = openSettings else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        open()
    }

    // A search from Siri, Spotlight or Shortcuts (035): the main window puts it in its search field.
    var searchPending: String?
    func search(_ term: String) {
        searchPending = term
        show(.all)
    }

    // The main window takes the request on appear or on change and opens the add sheet (019).
    var addPending = false
    @ObservationIgnored var addName = ""
    func newSecret(name: String = "") {
        addName = name
        addPending = true
        showMain()
    }
}

// MARK: hot key

// Carbon RegisterEventHotKey: the only public API for a global key that works without the
// Accessibility permission, also in macOS 27.
final class HotKey {
    static let shared = HotKey()
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var action: (() -> Void)?

    // ⌥⌘S. False: another app holds the key.
    @discardableResult
    func register() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.shared.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x5342_4152), id: 1)  // "SBAR"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(cmdKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
        return status == noErr
    }
}

// MARK: quick search

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// The panel takes the keys and does not activate SecretBar, so the app of the user stays active
// and gets the focus back when the panel closes.
@MainActor
final class QuickPanel: NSObject, NSWindowDelegate {
    static let shared = QuickPanel()
    private var panel: KeyPanel?
    private static let size = NSSize(width: 640, height: 420)

    func toggle() {
        if let p = panel, p.isVisible { close(); return }
        show()
    }

    private func makePanel(_ content: NSView) -> KeyPanel {
        let rect = NSRect(origin: .zero, size: Self.size)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let p = KeyPanel(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            let glass = NSGlassEffectView(frame: rect)
            glass.cornerRadius = 26
            glass.contentView = content
            p.contentView = glass
            return p
        }
        #endif
        let p = KeyPanel(contentRect: rect, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.contentView = content
        return p
    }

    func show() {
        guard panel == nil else { panel?.makeKeyAndOrderFront(nil); return }
        let host = NSHostingView(rootView: QuickSearchView(close: { [weak self] in self?.close() }).environment(Store.shared))
        host.sizingOptions = []
        let p = makePanel(host)
        p.title = String(localized: "Quick Search")
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.animationBehavior = .utilityWindow
        p.delegate = self
        // in the upper third of the screen with the mouse, as Spotlight
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: f.midX - Self.size.width / 2, y: f.maxY - f.height * 0.2))
        }
        panel = p
        Store.shared.visibleWindows += 1
        p.makeKeyAndOrderFront(nil)
        Task { await Store.shared.refreshList() }
    }

    func close() {
        guard let p = panel else { return }
        panel = nil
        Store.shared.visibleWindows -= 1
        p.delegate = nil
        p.orderOut(nil)
    }

    nonisolated func windowDidResignKey(_ notification: Notification) {
        Task { @MainActor in self.close() }
    }
}

struct QuickSearchView: View {
    @Environment(Store.self) private var store
    let close: () -> Void
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            SecretPicker(query: $query, large: true) { name, value in
                close()  // the Touch ID window takes the focus anyway
                Task { await store.pick(name, value: value) }
            } onCreate: { name in
                close()
                Navigation.shared.newSecret(name: name)
            } onOpen: { name in
                close()
                Navigation.shared.select(name)
            } onCancel: {
                close()
            }
            Divider()
            HStack {
                Text("↩ copies the reference, ⇧↩ the value")
                Spacer()
                Label(store.statusLine, systemImage: store.isOpen ? "lock.open" : "lock").lineLimit(1)
                Button("New Secret", systemImage: "plus") {
                    let n = Parse.suggestedName(query) ?? ""
                    close()
                    Navigation.shared.newSecret(name: n)
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help("New secret (⌘N)").keyboardShortcut("n")
            }
            .font(.footnote).foregroundStyle(.secondary)
            .padding()
        }
        .padding(.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
