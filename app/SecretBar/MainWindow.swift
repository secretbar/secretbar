// The main window (014, 044): the sidebar, the list and the details in three system columns. Forms
// are sheets of this window, so the Touch ID window does not close them.
import AppKit
import SwiftUI

enum SidebarItem: Hashable {
    case all, expiring, project(String), activity
}

enum Sheet: Identifiable {
    case add, edit(Secret), rename(Secret)
    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let s): return "edit." + s.name
        case .rename(let s): return "rename." + s.name
        }
    }
}

// What the menu bar commands do in the front window.
struct WindowActions {
    let secret: Secret?
    let find: () -> Void
    let edit: (Secret) -> Void
    let rename: (Secret) -> Void
    let delete: (Secret) -> Void
}

extension FocusedValues {
    @Entry var windowActions: WindowActions?
}

struct MainWindow: View {
    @Environment(Store.self) private var store
    @State private var query = ""
    @State private var sheet: Sheet?
    @State private var deleting: Secret?
    @State private var activityID: String?
    @FocusState private var searchFocused: Bool

    private func takeAddRequest() {
        guard Navigation.shared.addPending else { return }
        Navigation.shared.addPending = false
        if sheet == nil { sheet = .add } else { Navigation.shared.addName = "" }
    }

    private func takeSearchRequest() {
        guard let term = Navigation.shared.searchPending else { return }
        Navigation.shared.searchPending = nil
        query = term
    }

    private func listed(_ item: SidebarItem) -> [Secret] {
        let base: [Secret]
        switch item {
        case .all: base = store.secrets
        case .expiring: base = store.expiring
        case .project(let p): base = store.secrets.filter { $0.project == p }
        case .activity: base = []
        }
        return store.filter(query, in: base)
    }

    private var events: [ActivityEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.activity }
        return store.activity.filter { $0.title.localizedStandardContains(q) || $0.subtitle.localizedStandardContains(q) }
    }

    private func emptyText(_ item: SidebarItem) -> LocalizedStringKey {
        switch item {
        case .expiring: return "No secrets expire in the next 30 days"
        case .project: return "No secrets in this project"
        default: return "No secrets yet. ⌘N adds one"
        }
    }

    private func title(_ item: SidebarItem) -> String {
        switch item {
        case .all: return "SecretBar"
        case .expiring: return String(localized: "Expiring")
        case .project(let p): return p
        case .activity: return String(localized: "Activity")
        }
    }

    var body: some View {
        @Bindable var nav = Navigation.shared
        let secrets = listed(nav.sidebar)
        // The details show only a secret of the current list (015).
        let selected = secrets.first { $0.name == nav.selection }
        NavigationSplitView {
            List(selection: $nav.sidebar) {
                Section("Secrets") {
                    Label("All", systemImage: "key").badge(store.secrets.count).tag(SidebarItem.all)
                    Label("Expiring", systemImage: "clock.badge.exclamationmark")
                        .badge(store.expiredCount + store.soonCount).tag(SidebarItem.expiring)
                }
                Section("Projects") {
                    ForEach(store.projects, id: \.name) { p in
                        Label { Text(verbatim: p.name) } icon: { Image(systemName: "folder") }
                            .badge(p.count).tag(SidebarItem.project(p.name))
                    }
                }
                Section("Log") {
                    Label("Activity", systemImage: "clock.arrow.circlepath").tag(SidebarItem.activity)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } content: {
            Group {
                if nav.sidebar == .activity {
                    ActivityList(entries: events, selection: $activityID)
                } else {
                    SecretList(secrets: secrets, searching: !query.isEmpty, emptyText: emptyText(nav.sidebar),
                               sheet: $sheet, deleting: $deleting)
                }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
            .navigationTitle(title(nav.sidebar))
            .navigationSubtitle(store.subtitle)
        } detail: {
            if nav.sidebar == .activity {
                if let e = events.first(where: { $0.id == activityID }) {
                    ActivityDetail(entry: e)
                } else {
                    ContentUnavailableView("Select an Event", systemImage: "clock.arrow.circlepath")
                }
            } else if let s = selected {
                SecretDetail(secret: s, sheet: $sheet, deleting: $deleting).id(s.name)
            } else {
                ContentUnavailableView("Select a Secret", systemImage: "key",
                                       description: Text("↩ copies the reference, ⇧↩ the value, ⌘N adds a secret"))
            }
        }
        .searchable(text: $query, prompt: "Search")
        .searchFocused($searchFocused)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if store.busy != nil { ProgressView().controlSize(.small) }
                Button(store.isOpen ? "Lock Now" : "Locked", systemImage: store.isOpen ? "lock.open" : "lock") { Task { await store.lock() } }
                    .help(store.statusLine).disabled(!store.isOpen)
                Button("New Secret", systemImage: "plus") { sheet = .add }
                    .help("New secret (⌘N)")
            }
        }
        .focusedSceneValue(\.windowActions, WindowActions(
            secret: nav.sidebar == .activity || sheet != nil ? nil : selected,
            find: { searchFocused = true },
            edit: { sheet = .edit($0) }, rename: { sheet = .rename($0) }, delete: { deleting = $0 }))
        .onAppear { takeAddRequest(); takeSearchRequest() }
        .onChange(of: nav.addPending) { takeAddRequest() }
        .onChange(of: nav.searchPending) { takeSearchRequest() }
        .sheet(item: $sheet) { s in
            switch s {
            case .add: EditorSheet(editing: nil)
            case .edit(let x): EditorSheet(editing: x)
            case .rename(let x): RenameSheet(secret: x)
            }
        }
        .alert("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { d in
            Button("Delete", role: .destructive) {
                Task { if await store.delete(d) { Navigation.shared.selection = nil } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { d in
            Text("Only a backup can restore it. References secret:\(d.name) will stop working.")
        }
        .frame(minWidth: 900, minHeight: 500)
        .onAppear { store.visibleWindows += 1; Task { await store.refreshAll() } }
        .onDisappear { store.visibleWindows -= 1 }
    }
}

// MARK: menu commands

struct SecretCommands: Commands {
    @FocusedValue(\.windowActions) private var window
    private var store: Store { .shared }

    var body: some Commands {
        let secret = window?.secret
        CommandGroup(replacing: .newItem) {
            Button("New Secret…") { Navigation.shared.newSecret() }.keyboardShortcut("n")
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { window?.find() }.keyboardShortcut("f").disabled(window == nil)
        }
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            Button("Refresh") { Task { await store.refreshAll() } }.keyboardShortcut("r")
        }
        CommandMenu("Secret") {
            Button("Copy Value") { if let s = secret { Task { await store.copy(s.name) } } }
                .keyboardShortcut("c", modifiers: [.command, .shift]).disabled(secret == nil)
            Button("Copy Reference") { if let s = secret { store.copyReference(s.name) } }
                .keyboardShortcut("c", modifiers: [.command, .option]).disabled(secret == nil)
            Divider()
            Button("Edit…") { if let s = secret { window?.edit(s) } }.keyboardShortcut("e").disabled(secret == nil)
            Button("Rename…") { if let s = secret { window?.rename(s) } }.disabled(secret == nil)
            Button("Delete…") { if let s = secret { window?.delete(s) } }
                .keyboardShortcut(.delete).disabled(secret == nil)
            Divider()
            Button("Quick Search") { QuickPanel.shared.toggle() }
            Button("Lock Now") { Task { await store.lock() } }.keyboardShortcut("l").disabled(!store.isOpen)
        }
    }
}

// MARK: list

struct SecretList: View {
    @Environment(Store.self) private var store
    let secrets: [Secret]
    let searching: Bool
    let emptyText: LocalizedStringKey
    @Binding var sheet: Sheet?
    @Binding var deleting: Secret?

    var body: some View {
        @Bindable var nav = Navigation.shared
        List(secrets, selection: $nav.selection) { s in
            SecretRow(secret: s, hasRefs: !(store.references[s.name] ?? []).isEmpty)
                .draggable("secret:\(s.name)")
        }
        .contextMenu(forSelectionType: String.self) { names in
            if let s = secrets.first(where: { names.contains($0.name) }) {
                SecretMenu(secret: s, sheet: $sheet, deleting: $deleting)
            }
        } primaryAction: { names in
            if let n = names.first { Task { await store.pick(n, value: Store.shiftDown) } }
        }
        .copyable(nav.selection.map { ["secret:\($0)"] } ?? [])
        .onKeyPress(keys: [.return]) { press in
            guard let n = nav.selection, secrets.contains(where: { $0.name == n }) else { return .ignored }
            Task { await store.pick(n, value: press.modifiers.contains(.shift)) }
            return .handled
        }
        .overlay {
            if secrets.isEmpty {
                if searching {
                    ContentUnavailableView("Nothing Found", systemImage: "magnifyingglass",
                                           description: Text("Search looks at the name and the comment, in any keyboard layout"))
                } else {
                    ContentUnavailableView("Empty", systemImage: "tray", description: Text(emptyText))
                }
            }
        }
    }
}

struct SecretMenu: View {
    @Environment(Store.self) private var store
    let secret: Secret
    @Binding var sheet: Sheet?
    @Binding var deleting: Secret?
    var body: some View {
        Button("Copy Value", systemImage: "doc.on.doc") { Task { await store.copy(secret.name) } }
        Button("Copy Reference secret:\(secret.name)", systemImage: "link") { store.copyReference(secret.name) }
        Divider()
        Button("Edit…", systemImage: "pencil") { sheet = .edit(secret) }
        Button("Rename…", systemImage: "character.cursor.ibeam") { sheet = .rename(secret) }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { deleting = secret }
    }
}

// MARK: details

struct SecretDetail: View {
    @Environment(Store.self) private var store
    let secret: Secret
    @Binding var sheet: Sheet?
    @Binding var deleting: Secret?

    var body: some View {
        Form {
            Section {
                LabeledContent("Name") { Text(secret.name).monospaced().textSelection(.enabled) }
                LabeledContent("Project", value: secret.project)
                LabeledContent("Expiry") {
                    if let d = secret.daysLeft() {
                        HStack {
                            Text(d < 0 ? "expired \(-d) d ago" : "in \(d) d")
                            ExpiryLabel(secret: secret)
                        }
                    } else {
                        Text("No expiry")
                    }
                }
            }
            Section("Comment") {
                Text(secret.comment.isEmpty ? String(localized: "No comment. Add what it is and where it is used, so that the agent understands it too.") : secret.comment)
                    .foregroundStyle(secret.comment.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
            }
            Section("Where It Is Used") {
                let refs = store.references[secret.name] ?? []
                if refs.isEmpty {
                    Text("No .env file of a project refers to secret:\(secret.name).").foregroundStyle(.secondary)
                }
                ForEach(refs, id: \.self) { r in
                    LabeledContent {
                        Button("Show in Finder", systemImage: "folder") {
                            let path = r.replacingOccurrences(of: "~/", with: Paths.home + "/", options: .anchored)
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Show in Finder")
                    } label: {
                        Label { Text(verbatim: r).textSelection(.enabled) } icon: { Image(systemName: "doc.text") }
                    }
                }
            }
            Section("How to Use") {
                CodeLine("secret run --mask \(secret.name) -- cmd")
                CodeLine("\(envKey)=secret:\(secret.name)")
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItemGroup {
                Button("Copy Reference", systemImage: "link") { store.copyReference(secret.name) }
                    .help("Copy secret:\(secret.name) for .env")
                Button("Copy Value", systemImage: "doc.on.doc") { Task { await store.copy(secret.name) } }
                    .help("Copy Value")
                Menu("Actions", systemImage: "ellipsis") {
                    Button("Edit…") { sheet = .edit(secret) }
                    Button("Rename…") { sheet = .rename(secret) }
                    Divider()
                    Button("Delete…", role: .destructive) { deleting = secret }
                }
                .help("Edit, rename, delete")
            }
        }
    }

    // The key in .env: the key of an existing reference, else the name without the project
    // prefix (SHOP_DB_PASSWORD → PASSWORD).
    private var envKey: String {
        if let k = store.envKeys[secret.name] { return k }
        let prefix = secret.project.uppercased().replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: " ", with: "_") + "_"
        if secret.name.hasPrefix(prefix), secret.name.count > prefix.count { return String(secret.name.dropFirst(prefix.count)) }
        return secret.name
    }
}

struct CodeLine: View {
    let text: String
    @State private var copied = false
    init(_ text: String) { self.text = text }
    var body: some View {
        LabeledContent {
            Button(copied ? "Copied" : "Copy line", systemImage: copied ? "checkmark" : "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy line")
        } label: {
            Text(verbatim: text).monospaced().textSelection(.enabled)
        }
    }
}

// MARK: sheets

struct EditorSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let editing: Secret?
    @State private var name = ""
    @State private var comment = ""
    @State private var hasExpiry = false
    @State private var expiry = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var generate = false
    @State private var value = ""
    @State private var length = 32.0
    @State private var charset = "alnum"
    @State private var saving = false

    private var expiryText: String {
        guard hasExpiry else { return "" }
        return Parse.dayFormat.string(from: expiry)
    }
    private var nameTaken: Bool { store.secrets.contains { $0.name == name } }
    private var nameOK: Bool { editing != nil || (Parse.validName(name) && !nameTaken) }
    private var canSave: Bool { nameOK && !saving && store.storeOn && (editing != nil || generate || !value.isEmpty) && !value.contains("\n") }

    var body: some View {
        Form {
            Section(editing?.name ?? String(localized: "New Secret")) {
                if editing == nil {
                    TextField("Name", text: $name, prompt: Text("PROJECT_WHAT"))
                        .monospaced()
                    if !name.isEmpty && !nameOK {
                        Text(nameTaken ? "This name already exists" : "Latin letters, digits, _ . -; the first is a letter or _")
                            .font(.callout).foregroundStyle(.red)
                    }
                }
                TextField("Comment", text: $comment, prompt: Text("project: what it is and where it is used"), axis: .vertical)
                    .lineLimit(2...5)
                Toggle("Expiry date", isOn: $hasExpiry)
                if hasExpiry { DatePicker("Expires", selection: $expiry, displayedComponents: .date) }
                if editing == nil {
                    Picker("Value", selection: $generate) {
                        Text("Type").tag(false)
                        Text("Generate").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if generate && editing == nil {
                    LabeledContent("Length") {
                        HStack { Slider(value: $length, in: 8...128, step: 1); Text("\(Int(length))").monospacedDigit() }
                    }
                    Picker("Characters", selection: $charset) {
                        Text("Letters and digits").tag("alnum")
                        Text("With symbols").tag("symbols")
                        Text("Hex").tag("hex")
                    }
                    Text("Nobody sees the value, not even you: copy it from the list.").font(.callout).foregroundStyle(.secondary)
                } else {
                    SecureField(editing == nil ? "Value" : "New value", text: $value,
                                prompt: Text(editing == nil ? "hidden input" : "empty keeps the current value"))
                }
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(editing == nil ? "Save" : "Apply") { Task { await save() } }.disabled(!canSave)
            }
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if editing == nil { name = Navigation.shared.addName; Navigation.shared.addName = "" }
            if let s = editing {
                comment = s.comment
                if let d = Parse.day(s.expiry) { hasExpiry = true; expiry = d }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let ok: Bool
        if let s = editing {
            ok = await store.update(s, comment: comment, expiry: expiryText, newValue: value)
        } else if generate {
            ok = await store.generate(name: name, comment: comment, expiry: expiryText, length: Int(length), charset: charset)
        } else {
            ok = await store.add(name: name, comment: comment, expiry: expiryText, value: value)
        }
        value = ""
        if ok {
            if editing == nil {
                Navigation.shared.selection = name
                store.copyReference(name, saved: true)
            }
            dismiss()
        }
    }
}

struct RenameSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let secret: Secret
    @State private var name = ""
    @State private var saving = false

    var body: some View {
        let refs = store.references[secret.name] ?? []
        Form {
            Section {
                LabeledContent("Name") { Text(verbatim: secret.name).monospaced() }
                TextField("New name", text: $name).monospaced()
            } footer: {
                Label(refs.isEmpty ? "No .env file refers to secret:\(secret.name)." : "Fix the references in \(refs.count) .env files yourself.",
                      systemImage: refs.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Rename") {
                    saving = true
                    Task {
                        defer { saving = false }
                        if await store.rename(secret, to: name) { Navigation.shared.selection = name; dismiss() }
                    }
                }
                .disabled(saving || !Parse.validName(name) || name == secret.name || store.secrets.contains { $0.name == name })
            }
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { name = secret.name }
    }
}

// MARK: activity

struct ActivityList: View {
    @Environment(Store.self) private var store
    let entries: [ActivityEntry]
    @Binding var selection: String?

    var body: some View {
        List(entries, selection: $selection) { e in
            Label {
                VStack(alignment: .leading) {
                    Text(verbatim: e.title).lineLimit(1)
                    Text(verbatim: e.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } icon: {
                Image(systemName: e.symbol)
            }
        }
        .overlay {
            if entries.isEmpty { ContentUnavailableView("No Activity", systemImage: "clock.arrow.circlepath") }
        }
        .task {
            store.refreshActivity()  // then Watcher tells about each new line
        }
    }
}

struct ActivityDetail: View {
    let entry: ActivityEntry

    var body: some View {
        Form {
            Section {
                LabeledContent("Event", value: entry.title)
                if let t = entry.time {
                    LabeledContent("Time", value: t.formatted(date: .abbreviated, time: .standard))
                }
                if case .access(_, _, _, let detail) = entry.kind {
                    let d = RunDetail(detail)
                    if !d.folder.isEmpty { LabeledContent("Folder", value: d.folder) }
                    if d.yolo { LabeledContent("Access without Touch ID", value: "YOLO") }
                    if !d.lease.isEmpty { LabeledContent("Leased", value: d.lease.joined(separator: ", ")) }
                }
            }
            switch entry.kind {
            case .access(_, _, let names, _):
                Section("Secrets") {
                    ForEach(Array(names.split(separator: " ").enumerated()), id: \.offset) { _, n in
                        Text(verbatim: String(n)).monospaced().textSelection(.enabled)
                    }
                }
            case .touchID:
                Section("Details") { Text(verbatim: entry.subtitle).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
    }
}

extension ActivityEntry {
    var symbol: String {
        switch kind {
        case .access(_, let who, _, _):
            switch who {
            case "agent": return "cpu"
            case "shortcuts": return "square.stack.3d.up"
            case "secretbar": return "lock.rectangle.stack"
            default: return "person"
            }
        case .touchID(let r, _): return r == "refused" ? "exclamationmark.lock" : "touchid"
        }
    }

    var title: String {
        switch kind {
        case .access(let op, let who, _, let detail):
            let w = ["agent": String(localized: "Agent"), "shortcuts": String(localized: "Spotlight or Shortcuts"), "secretbar": String(localized: "You · SecretBar")][who] ?? String(localized: "You")
            return [w, Self.operations[op] ?? op, RunDetail(detail).label].filter { !$0.isEmpty }.joined(separator: " · ")
        case .touchID(let r, _):
            return r == "asked" ? String(localized: "Touch ID asked") : r == "confirmed" ? String(localized: "Touch ID confirmed") : String(localized: "Touch ID refused")
        }
    }

    var subtitle: String {
        switch kind {
        case .access(_, _, let names, _): return names
        case .touchID(_, let d): return Self.describe(d)
        }
    }

    // Operations of the access log of `secret`.
    static let operations = ["run": String(localized: "run"), "get": String(localized: "read"), "copy": String(localized: "copy"),
                             "export": String(localized: "backup"), "restore": String(localized: "restore"),
                             "migrate": String(localized: "migration"), "gh": String(localized: "push to GitHub"),
                             "passwords-push": String(localized: "send to Passwords"),
                             "passwords-status": String(localized: "compare with Passwords"),
                             "passwords-pull": String(localized: "take from Passwords"),
                             "lease": String(localized: "lease"), "lease-revoke": String(localized: "Lease revoked"),
                             "yolo-on": String(localized: "YOLO is on"), "yolo-off": String(localized: "YOLO off")]

    // The agent log is in English: "use A B for sh", "confirmed after 0.7s", "refused after 3.1s".
    static func describe(_ d: String) -> String {
        if d.hasPrefix("use "), let r = d.range(of: " for ", options: .backwards) {
            let shell = "a shell command"
            var program = String(d[r.upperBound...])
            if program == shell || program.hasPrefix(shell + " in ") {
                program = RunDetail("sh" + program.dropFirst(shell.count).replacingOccurrences(of: " in ", with: " in=")).label
            }
            let names = String(d[d.index(d.startIndex, offsetBy: 4)..<r.lowerBound])
            return String(localized: "for \(program): \(names)")
        }
        if let r = d.range(of: " after "), let s = Double(d[r.upperBound...].prefix { $0.isNumber || $0 == "." }) {
            let t = s.formatted(.number.precision(.fractionLength(1)))
            return d.hasPrefix("confirmed") ? String(localized: "in \(t) s") : String(localized: "after \(t) s")
        }
        return d
    }
}
