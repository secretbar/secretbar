// SecretBar (012, 014): the menu bar icon with the grace state, the main window, the quick panel
// on ⌥⌘S and the Spotlight actions. `--selftest` checks the parsers, `--snapshot DIR [--theme
// dark]` draws every screen to PNG with demo data, `--spotlight-check` counts the items of the
// app in the Spotlight index (015), `--spotlight-clear` empties it to check the repair (016),
// `--demo` runs the app with demo data and no commands for manual checks (044).
import AppKit
import CoreSpotlight
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !Store.isTool else { return }
        Notifier.shared.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.contains("--spotlight-check") {
            SpotlightCheck.run()
            return
        }
        if args.contains("--spotlight-clear") {
            CSSearchableIndex.default().deleteAllSearchableItems { error in
                print(error.map { "spotlight: error \($0.localizedDescription)" } ?? "spotlight: cleared")
                exit(error == nil ? 0 : 1)
            }
            return
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Task { @MainActor in
                Snapshot.run(to: args[i + 1])
                exit(0)
            }
            return
        }
        Task { @MainActor in
            followWindows()
            HotKey.shared.action = { QuickPanel.shared.toggle() }
            Store.shared.hotKeyOK = HotKey.shared.register()
            SecretShortcuts.updateAppShortcutParameters()
        }
    }

    // secretbar://open and secretbar://open/NAME from `secret open` (045). Any app or web page can
    // open such a link, so it only shows a known secret. It copies and changes nothing.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let link = urls.compactMap(Parse.link).first else { return }
        Task { @MainActor in
            if Store.shared.secrets.isEmpty { await Store.shared.refreshList() }
            let known = Store.shared.secrets.contains { $0.name == link.name }
            Navigation.shared.select(known ? link.name : nil)
        }
    }

    // The Dock icon was clicked without a window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        if !visible { Task { @MainActor in Navigation.shared.showMain() } }
        return !visible
    }

    // A Dock icon and a menu bar while a window is open; else only the icon in the menu bar (044).
    @MainActor
    private func followWindows() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { _ = NSApp.setActivationPolicy(.regular) }
        }
        center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated {
                let open = NSApp.windows.contains { $0 !== closing && $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }
                if !open, closing?.canBecomeMain == true { NSApp.setActivationPolicy(.accessory) }
            }
        }
    }
}

// The start: the windows of the command and the self-test need no SwiftUI and no Store (045).
@main
enum Launch {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if args.count > 1, args[1] == "--dialog" { exit(Dialog.run(Array(args.dropFirst(2)))) }
        if args.contains("--selftest") { exit(SelfTest.run() ? 0 : 1) }
        SecretBarApp.main()
    }
}

struct SecretBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let store = Store.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(store)
        } label: {
            MenuIcon()
        }
        .menuBarExtraStyle(.window)

        Window("SecretBar", id: "main") {
            MainWindow()
                .environment(store)
        }
        .defaultSize(width: 1080, height: 680)
        .defaultLaunchBehavior(.suppressed)
        .commands { SecretCommands() }

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}

// The label of the menu bar item. Its environment gives `openWindow` to the navigation at launch.
struct MenuIcon: View {
    private let store = Store.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Image(systemName: store.menuSymbol)
            .accessibilityLabel("SecretBar")
            .accessibilityValue(store.subtitle)
            .help(store.statusLine)
            .onAppear {
                Navigation.shared.openSettings = { openSettings() }
                Navigation.shared.openMain = { openWindow(id: "main") }
            }
    }
}

// Reads the index of this app only (CSSearchQuery sees the items of its own bundle). Prints
// "spotlight: N items" and exits 0 when N > 0. Names only, no values: the index has no values.
enum SpotlightCheck {
    static func run() {
        Task {
            guard let count = await SpotlightIndex.count() else { print("spotlight: error"); exit(2) }
            print("spotlight: \(count) items")
            exit(count > 0 ? 0 : 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { print("spotlight: timeout"); exit(2) }
    }
}

// The number of items of this app in the Spotlight index, nil on an error (016).
enum SpotlightIndex {
    static func count() async -> Int? {
        await withCheckedContinuation { done in
            let q = CSSearchQuery(queryString: "kMDItemDisplayName == \"*\"", queryContext: CSSearchQueryContext())
            let lock = NSLock()
            var n = 0
            q.foundItemsHandler = { items in lock.withLock { n += items.count } }
            var open = true
            func finish(_ result: Int?) {
                guard lock.withLock({ defer { open = false }; return open }) else { return }
                done.resume(returning: result)
            }
            q.completionHandler = { error in finish(error == nil ? lock.withLock { n } : nil) }
            q.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) { finish(nil); q.cancel() }
        }
    }
}
