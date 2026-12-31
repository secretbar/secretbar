// Notifications (043): expiry, agent access (YOLO and leases) and problems of the store. They have
// names only, never values. An action can only reduce access: turn YOLO off or revoke the lease.
import AppKit
import UserNotifications

// MARK: types

// One type of notification. The raw value is the category, the thread and the identifier, so a new
// notification replaces the old one of its type.
enum Notice: String, CaseIterable {
    case expiry, yolo, lease, problem, result

    enum Action: String {
        case yoloOff, revokeLease
    }

    // The switches in the settings; nil: always on.
    var setting: String? {
        switch self {
        case .expiry: return "notifyExpiry"
        case .yolo, .lease: return "notifyAccess"
        case .problem, .result: return nil
        }
    }

    var enabled: Bool {
        guard let key = setting else { return true }
        return UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    var sidebar: SidebarItem {
        switch self {
        case .expiry: return .expiring
        case .yolo, .lease: return .activity
        case .problem, .result: return .all
        }
    }

    var category: UNNotificationCategory {
        var actions = [UNNotificationAction]()
        if self == .yolo {
            actions = [UNNotificationAction(identifier: Action.yoloOff.rawValue, title: String(localized: "Turn Off YOLO"),
                                            options: .destructive, icon: .init(systemImageName: "bolt.slash"))]
        } else if self == .lease {
            actions = [UNNotificationAction(identifier: Action.revokeLease.rawValue, title: String(localized: "Revoke Lease"),
                                            options: .destructive, icon: .init(systemImageName: "lock"))]
        }
        // with hidden previews the system shows the placeholder, not the names
        return UNNotificationCategory(identifier: rawValue, actions: actions, intentIdentifiers: [],
                                      hiddenPreviewsBodyPlaceholder: String(localized: "Open SecretBar to see the details"),
                                      options: [])
    }
}

// What changed in the access of agents. A pure function, also checked by --selftest.
enum AccessEvent: Equatable {
    case yoloOn(Int), yoloOff, lease(LeaseInfo), leaseEnded

    // The first state after the launch (old is nil) makes no new notification. It only removes the
    // ones that are not true now.
    static func changes(from old: Status?, to new: Status) -> [AccessEvent] {
        var out = [AccessEvent]()
        if let n = new.yolo {
            if let old, old.yolo == nil { out.append(.yoloOn(n)) }
        } else if old == nil || old?.yolo != nil {
            out.append(.yoloOff)
        }
        if let l = new.lease {
            // the end comes from two clocks: some seconds are not a change
            if let old, old.lease?.count != l.count || abs((old.lease?.end ?? 0) - l.end) > 5, l.count >= (old.lease?.count ?? 0) { out.append(.lease(l)) }
        } else if old == nil || old?.lease != nil {
            out.append(.leaseEnded)
        }
        return out
    }
}

// MARK: notifier

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private var center: UNUserNotificationCenter { .current() }

    // Before the launch ends, else the system drops the click that started the app.
    func start() {
        center.delegate = self
        center.setNotificationCategories(Set(Notice.allCases.map(\.category)))
    }

    // The system asks the person at the first notification, when the reason is clear. True: the
    // system accepted the notification.
    @discardableResult
    func post(_ notice: Notice, title: String, body: String, sound: Bool = true) async -> Bool {
        guard notice.enabled else { return false }
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined:
            guard (try? await center.requestAuthorization(options: [.alert, .sound, .providesAppNotificationSettings])) == true else { return false }
        case .denied: return false
        default: break
        }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.categoryIdentifier = notice.rawValue
        c.threadIdentifier = notice.rawValue
        if sound { c.sound = .default }
        do { try await center.add(UNNotificationRequest(identifier: notice.rawValue, content: c, trigger: nil)) } catch { return false }
        return true
    }

    // One notification for each key and day. The mark is stored only after a success.
    func daily(_ notice: Notice, key: String, title: String, body: String) async {
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let k = "notified." + key
        guard UserDefaults.standard.double(forKey: k) < today else { return }
        if await post(notice, title: title, body: body) { UserDefaults.standard.set(today, forKey: k) }
    }

    // The result of an action without a window: from the quick search, for example (044). It goes
    // away when the clipboard is cleared.
    private var resultTask: Task<Void, Never>?
    func result(_ text: String, error: Bool) async {
        resultTask?.cancel()
        guard await post(.result, title: error ? String(localized: "The action did not complete") : "SecretBar", body: text, sound: error) else { return }
        resultTask?.cancel()
        resultTask = Task {
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { remove(.result) }
        }
    }

    func remove(_ notice: Notice) {
        center.removePendingNotificationRequests(withIdentifiers: [notice.rawValue])
        center.removeDeliveredNotifications(withIdentifiers: [notice.rawValue])
    }

    // In the active app the window already shows the state.
    func handle(_ events: [AccessEvent]) async {
        for e in events {
            switch e {
            case .yoloOn(let n):
                guard !NSApp.isActive else { continue }
                await post(.yolo, title: String(localized: "YOLO is on"),
                           body: String(localized: "Agents can read \(n) secrets without Touch ID."))
                if Store.shared.status.yolo == nil { remove(.yolo) }  // it went off during the permission question
            case .lease(let l):
                guard !NSApp.isActive else { continue }
                await post(.lease, title: String(localized: "Agent lease is active"),
                           body: String(localized: "Leased names: \(l.count) · until \(l.endDate.formatted(date: .omitted, time: .shortened))"),
                           sound: false)
                if Store.shared.status.lease == nil { remove(.lease) }
            case .yoloOff: remove(.yolo)
            case .leaseEnded: remove(.lease)
            }
        }
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: delegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let action = response.actionIdentifier
        let notice = Notice(rawValue: response.notification.request.content.categoryIdentifier)
        Task { @MainActor in
            switch Notice.Action(rawValue: action) {
            case .yoloOff: await Store.shared.setYolo(false)
            case .revokeLease: await Store.shared.revokeLease()
            case nil:
                if action == UNNotificationDefaultActionIdentifier {
                    Navigation.shared.sidebar = notice?.sidebar ?? .all
                    Navigation.shared.showMain()
                }
            }
            done()
        }
    }

    // The button of SecretBar in the system settings.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        Task { @MainActor in
            Navigation.shared.showSettings()
        }
    }
}
