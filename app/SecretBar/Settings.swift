// The settings window (044): the system `Settings` scene with tabs, ⌘, in the menu.
import AppKit
import SwiftUI
import UserNotifications

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Touch ID", systemImage: "touchid") { TouchIDSettings() }
            Tab("Notifications", systemImage: "bell.badge") { NotificationSettings() }
            Tab("Backup", systemImage: "externaldrive") { BackupSettings() }
            Tab("Advanced", systemImage: "gearshape.2") { AdvancedSettings() }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { store.launchAtLogin }, set: { store.toggleLaunchAtLogin($0) }))
                LabeledContent("Quick search", value: store.hotKeyOK ? "⌥⌘S" : String(localized: "⌥⌘S is used by another app"))
            }
            Section {
                Toggle("Show in Spotlight", isOn: $store.spotlight)
            } footer: {
                Text("The Spotlight index gets only names and comments, never values. Turning it off erases the index.")
            }
        }
    }
}

struct TouchIDSettings: View {
    @Environment(Store.self) private var store
    @State private var minutes = 30

    var body: some View {
        Form {
            Section {
                Picker("No question after Touch ID", selection: $minutes) {
                    Text("Ask every time").tag(0)
                    Text("5 idle minutes").tag(5)
                    Text("15 idle minutes").tag(15)
                    Text("30 idle minutes").tag(30)
                    Text("60 idle minutes").tag(60)
                }
                .onChange(of: minutes) { _, m in
                    guard m * 60 != (store.status.idle ?? -1) else { return }
                    Task {
                        await store.setGrace(m * 60)
                        readMinutes()
                    }
                }
                LabeledContent("Now", value: store.statusLine)
            } footer: {
                Text("Idle time is the time without requests for secrets. The limit is 8 hours. A screen lock or sleep ends it at once. A change needs Touch ID.")
            }
            Section { YoloRow() }
        }
        .onAppear(perform: readMinutes)
    }

    // Also after a refused Touch ID: the picker goes back to the real value.
    private func readMinutes() {
        if let i = store.status.idle { minutes = i / 60 }
    }
}

struct NotificationSettings: View {
    @Environment(Store.self) private var store
    @AppStorage("notifyExpiry") private var notifyExpiry = true
    @AppStorage("notifyAccess") private var notifyAccess = true
    @State private var denied = false

    private func readPermission() async {
        guard !store.demo else { return }
        denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    var body: some View {
        Form {
            Section {
                Toggle("Expiring secrets", isOn: $notifyExpiry)
                    .onChange(of: notifyExpiry) { _, on in if !on { Notifier.shared.remove(.expiry) } }
                Toggle("YOLO and agent leases", isOn: $notifyAccess)
                    .onChange(of: notifyAccess) { _, on in
                        if !on { Notifier.shared.remove(.yolo); Notifier.shared.remove(.lease) }
                    }
            } footer: {
                Text("Notifications have names only, never values.")
            }
            Section {
                if denied {
                    Label("Notifications are off for SecretBar in System Settings.", systemImage: "bell.slash")
                }
                Button("Open Notification Settings…") { Notifier.openSystemSettings() }
            }
        }
        .task { await readPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await readPermission() }
        }
    }
}

struct BackupSettings: View {
    @Environment(Store.self) private var store
    @State private var url: URL?
    @State private var password = ""
    @State private var repeated = ""

    var body: some View {
        Form {
            Section {
                if let file = url {
                    LabeledContent("File", value: file.path)
                    SecureField("Backup password", text: $password, prompt: Text("12 characters or more"))
                    SecureField("Repeat the password", text: $repeated)
                    HStack {
                        Spacer()
                        Button("Cancel", role: .cancel, action: reset)
                        Button("Save Backup") {
                            Task {
                                let ok = await store.export(to: file, password: password)
                                password = ""; repeated = ""
                                if ok { url = nil }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(password.count < 12 || password != repeated || store.busy != nil)
                    }
                } else {
                    Button("Save a Backup…", action: chooseFile)
                }
            } footer: {
                Text("All secrets in one file, AES-256 under a separate password. The items are bound to this Mac: only a backup moves them to another Mac.")
            }
        }
        .onDisappear(perform: reset)
    }

    private func reset() { url = nil; password = ""; repeated = "" }

    // The system panel, as a sheet of the settings window.
    private func chooseFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "secrets-\(Date().formatted(.iso8601.year().month().day())).bak"
        panel.directoryURL = URL(fileURLWithPath: Paths.home)
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { if $0 == .OK { url = panel.url } }
    }
}

struct AdvancedSettings: View {
    @Environment(Store.self) private var store

    var body: some View {
        Form {
            LabeledContent("Store", value: store.storeOn ? "Secure Enclave" : String(localized: "file keychain"))
            LabeledContent("Secrets", value: store.secrets.count, format: .number)
            LabeledContent("Command") { Text(verbatim: Paths.secret).textSelection(.enabled) }
            HStack {
                Button("Agent Log") { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.agentLog)) }
                Button("Project Folder") { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.root)) }
            }
        }
    }
}
