// Shared pieces (the system search field, the picker, the row of a secret) and the window of the
// menu bar icon (014). System controls and text styles only (044).
import AppKit
import SwiftUI

// MARK: shared

// The time to the expiry date. The symbol and the text give the state, not only the color.
struct ExpiryLabel: View {
    let secret: Secret
    var body: some View {
        if let d = secret.daysLeft() {
            Group {
                if d < 0 {
                    Label("expired", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                } else if d <= 30 {
                    Label("\(d) d", systemImage: "clock").foregroundStyle(.orange)
                } else {
                    Text(secret.expiry).foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .help("Expires: \(secret.expiry)")
        }
    }
}

struct SecretRow: View {
    let secret: Secret
    var hasRefs = false

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading) {
                    Text(secret.name).monospaced().lineLimit(1).truncationMode(.middle)
                    if !secret.comment.isEmpty {
                        Text(secret.comment).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } icon: {
                Image(systemName: "key")
            }
            Spacer()
            if hasRefs {
                Image(systemName: "link").font(.caption).foregroundStyle(.secondary)
                    .help("Referenced in .env files").accessibilityLabel("Referenced in .env files")
            }
            ExpiryLabel(secret: secret)
        }
        .contentShape(Rectangle())
    }
}

// NSSearchField: `searchable` shows no field in a panel without a toolbar. The keys of the list
// (↑ ↓ ↩ esc) come from its field editor, so the focus stays in the field.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    var large = false
    let onMove: (Int) -> Void
    let onSubmit: (_ shift: Bool) -> Void
    var onCancel: (() -> Void)?

    final class Field: NSSearchField {
        private var token: NSObjectProtocol?

        // The menu bar window stays in memory: take the focus each time it opens.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let t = token { NotificationCenter.default.removeObserver(t); token = nil }
            guard let w = window else { return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.window?.makeFirstResponder(self) }
            }
            DispatchQueue.main.async { [weak self] in _ = self?.window?.makeFirstResponder(self) }
        }

        deinit { if let t = token { NotificationCenter.default.removeObserver(t) } }
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchField
        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            if let f = note.object as? NSSearchField { parent.text = f.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)),
                 #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                parent.onSubmit(Store.shiftDown)
            case #selector(NSResponder.cancelOperation(_:)):
                // the first esc clears the text as in each search field, the next one closes
                guard parent.text.isEmpty, let cancel = parent.onCancel else { return false }
                cancel()
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let f = Field()
        f.delegate = context.coordinator
        f.placeholderString = prompt
        f.setAccessibilityLabel(prompt)
        f.sendsSearchStringImmediately = true
        f.controlSize = .large
        #if compiler(>=6.2)
        if large, #available(macOS 26.0, *) { f.controlSize = .extraLarge }
        #endif
        f.font = .preferredFont(forTextStyle: large ? .title2 : .body)
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return f
    }

    func updateNSView(_ f: Field, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }
    }
}

// The search and the list of the menu window and of the quick search. ↩ or a click copies the
// reference, ⇧↩ or a ⇧-click copies the value (025).
struct SecretPicker: View {
    @Environment(Store.self) private var store
    @Binding var query: String
    var large = false
    let onPick: (_ name: String, _ value: Bool) -> Void
    let onCreate: (_ name: String) -> Void
    var onOpen: (String) -> Void
    var onCancel: (() -> Void)?
    @State private var selection: String?

    private var results: [Secret] { store.filter(query) }

    var body: some View {
        let results = results
        VStack(spacing: 0) {
            SearchField(text: $query, prompt: String(localized: "Search by name and comment"), large: large,
                        onMove: move, onSubmit: submit, onCancel: onCancel)
                .padding([.horizontal, .bottom])
            if results.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Found", systemImage: "magnifyingglass")
                } description: {
                    Text("Search looks at the name and the comment, in any keyboard layout")
                } actions: {
                    if let n = Parse.suggestedName(query) { Button("Create \(n)") { onCreate(n) } }
                }
            } else {
                ScrollViewReader { proxy in
                    List(results, selection: $selection) { s in
                        Button { onPick(s.name, Store.shiftDown) } label: { SecretRow(secret: s) }
                            .buttonStyle(.plain)
                            .help("Click copies the reference, ⇧-click the value")
                            .accessibilityHint("Copy the reference")
                            .contextMenu {
                                Button("Copy Reference secret:\(s.name)") { onPick(s.name, false) }
                                Button("Copy Value") { onPick(s.name, true) }
                                Button("Open in SecretBar") { onOpen(s.name) }
                            }
                    }
                    .scrollContentBackground(.hidden)
                    .onChange(of: selection) { _, s in if let s { proxy.scrollTo(s) } }
                }
            }
        }
        .onAppear { selection = results.first?.name }
        .onChange(of: query) { selection = self.results.first?.name }
        .onChange(of: store.secrets) {
            if !self.results.contains(where: { $0.name == selection }) { selection = self.results.first?.name }
        }
    }

    private func move(_ step: Int) {
        let r = results
        guard !r.isEmpty else { return }
        let i = r.firstIndex { $0.name == selection } ?? (step > 0 ? -1 : r.count)
        let name = r[min(max(i + step, 0), r.count - 1)].name
        selection = name
        AccessibilityNotification.Announcement(name).post()  // the focus stays in the search field
    }

    private func submit(_ value: Bool) {
        let r = results
        if let s = r.first(where: { $0.name == selection }) ?? r.first { onPick(s.name, value) }
        else if let n = Parse.suggestedName(query) { onCreate(n) }
    }
}

// MARK: menu bar window

// The active agent lease (026): the count of names and the end time, with a button to end it.
struct LeaseRow: View {
    @Environment(Store.self) private var store
    var body: some View {
        if let lease = store.status.lease {
            LabeledContent {
                Button("Revoke lease") { Task { await store.revokeLease() } }
            } label: {
                Label("Leased names: \(lease.count) · until \(lease.endDate.formatted(date: .omitted, time: .shortened))", systemImage: "key.fill")
            }
        }
    }
}

// YOLO (041): one switch. On: one Touch ID, then agents read every secret with no question.
struct YoloRow: View {
    @Environment(Store.self) private var store
    var body: some View {
        let count = store.status.yolo
        Toggle(isOn: Binding(get: { count != nil }, set: { v in Task { await store.setYolo(v) } })) {
            Label {
                VStack(alignment: .leading) {
                    Text("YOLO")
                    Group {
                        if let n = count {
                            Text("YOLO on: \(n) secrets, no Touch ID for agents").foregroundStyle(.red)
                        } else if store.problem == nil {
                            Text("Off: each read asks for Touch ID").foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                }
            } icon: {
                Image(systemName: count == nil ? "bolt.slash" : "bolt.fill")
                    .foregroundStyle(count == nil ? Color.secondary : Color.red)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
        .disabled(store.busy != nil || store.problem != nil)
        .help("One Touch ID, then agents read every secret with no question until YOLO is off")
    }
}

struct MenuBarView: View {
    @Environment(Store.self) private var store
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text("SecretBar").font(.headline)
                    Text(store.subtitle).font(.subheadline).lineLimit(2)
                        .foregroundStyle(store.problem != nil || store.feedback?.error == true ? Color.red : Color.secondary)
                }
                Spacer()
                if store.busy != nil { ProgressView().controlSize(.small) }
                if store.isOpen {
                    Button("Lock Now", systemImage: "lock") { Task { await store.lock() } }.help("Lock now")
                }
                Button("New Secret", systemImage: "plus") { Navigation.shared.newSecret(name: Parse.suggestedName(query) ?? "") }
                    .help("New secret (⌘N)").keyboardShortcut("n")
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .padding()

            SecretPicker(query: $query) { name, value in
                Task { await store.pick(name, value: value) }
            } onCreate: {
                Navigation.shared.newSecret(name: $0)
            } onOpen: {
                Navigation.shared.select($0)
            }

            Divider()
            VStack(alignment: .leading) {
                LeaseRow()
                YoloRow()
                if store.expiredCount + store.soonCount > 0 {
                    Button { Navigation.shared.show(.expiring) } label: {
                        Label(store.expiredCount > 0 ? "Expired: \(store.expiredCount)" : "Expire within 30 days: \(store.soonCount)",
                              systemImage: "exclamationmark.triangle.fill")
                    }
                    .buttonStyle(.link)
                }
            }
            .padding()

            Divider()
            HStack {
                Button("Open SecretBar") { Navigation.shared.showMain() }.keyboardShortcut("o")
                Spacer()
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Quick Search") { QuickPanel.shared.show() }
                    Button("Refresh") { Task { await store.refreshAll() } }
                    Button("Settings…") { Navigation.shared.showSettings() }.keyboardShortcut(",")
                    Divider()
                    Button("Quit SecretBar") { NSApp.terminate(nil) }.keyboardShortcut("q")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
            }
            .buttonStyle(.borderless)
            .padding()
        }
        .frame(width: 380, height: 540)
        .onAppear {
            store.visibleWindows += 1
            Task { await store.refreshList() }
        }
        .onDisappear { store.visibleWindows -= 1 }
    }
}
