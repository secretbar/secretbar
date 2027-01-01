// Spotlight and Shortcuts (014): each secret is an App Entity with its name and comment, and the
// action "Copy Secret" copies its value through `secret copy`. The index holds names and
// comments only; values never go there. Settings → "Show in Spotlight" turns it off.
import AppIntents
import CoreSpotlight
import SwiftUI

struct SecretEntity: AppEntity, IndexedEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Secret")
    static var defaultQuery = SecretQuery()

    let id: String
    let comment: String

    init(_ s: Secret) {
        id = s.name
        comment = s.comment
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", subtitle: comment.isEmpty ? nil : "\(comment)",
                              image: .init(systemName: "key.fill"))
    }

    // Words for the Spotlight search: the name, its parts and the comment.
    var attributeSet: CSSearchableItemAttributeSet {
        let a = CSSearchableItemAttributeSet(contentType: .text)
        a.displayName = id
        a.contentDescription = comment
        a.keywords = id.split(separator: "_").map(String.init) + [Parse.project(comment), "secret", "password", "секрет", "пароль",
            "Geheimnis", "Passwort", "mot de passe", "secreto", "contraseña", "segreto", "segredo", "palavra-passe", "sekret", "hasło"]
        return a
    }
}

struct SecretQuery: EntityStringQuery {
    @MainActor
    private func all() async -> [Secret] {
        if Store.shared.secrets.isEmpty { await Store.shared.refreshList() }
        return Store.shared.secrets
    }

    func entities(for identifiers: [String]) async throws -> [SecretEntity] {
        await all().filter { identifiers.contains($0.name) }.map(SecretEntity.init)
    }

    func entities(matching string: String) async throws -> [SecretEntity] {
        _ = await all()
        return await MainActor.run { () -> [Secret] in Store.shared.filter(string) }.map(SecretEntity.init)
    }

    func suggestedEntities() async throws -> [SecretEntity] {
        await all().map(SecretEntity.init)
    }
}

struct CopySecretIntent: AppIntent {
    static var title: LocalizedStringResource = "Copy Secret"
    static var description = IntentDescription("Copies the value of a secret to the clipboard. Touch ID works as in the terminal. The clipboard is cleared after 30 seconds.")
    static var openAppWhenRun = false

    @Parameter(title: "Secret")
    var secret: SecretEntity

    init() {}
    init(secret: SecretEntity) { self.secret = secret }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // the access log names the source: Spotlight or Shortcuts, not the user at the keyboard
        let ok = await Store.shared.copy(secret.id, via: "shortcuts")
        let dialog: IntentDialog = ok ? "\(secret.id) copied. The clipboard is cleared after 30 seconds." : "Could not copy \(secret.id)."
        return .result(dialog: dialog)
    }
}

// Copies secret:NAME for a .env file. It reads no value, so there is no Touch ID (044).
struct CopyReferenceIntent: AppIntent {
    static var title: LocalizedStringResource = "Copy Secret Reference"
    static var description = IntentDescription("Copies the reference secret:NAME for a .env file. It does not read the value.")

    @Parameter(title: "Secret")
    var secret: SecretEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        Store.shared.copyReference(secret.id, notify: false)
        return .result(value: "secret:\(secret.id)", dialog: "Reference secret:\(secret.id) copied")
    }
}

// Names and comments of the secrets that expired or expire in 30 days (044).
struct ExpiringSecretsIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Expiring Secrets"
    static var description = IntentDescription("Finds the secrets that expired or expire within 30 days. It gives names and comments, never values.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[SecretEntity]> & ProvidesDialog {
        await Store.shared.refreshList()
        let list = Store.shared.expiring
        let dialog: IntentDialog = list.isEmpty ? "No secrets expire in the next 30 days" : "Expire within 30 days: \(list.count)"
        return .result(value: list.map(SecretEntity.init), dialog: dialog)
    }
}

// Ends the grace, the leases and YOLO: it only reduces access (044).
struct LockIntent: AppIntent {
    static var title: LocalizedStringResource = "Lock SecretBar"
    static var description = IntentDescription("Locks the store. The next read asks for Touch ID. Agent leases and YOLO end.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ok = await Store.shared.lock(notify: false)
        let dialog: IntentDialog = ok ? "Locked" : "Could not lock the store"
        return .result(dialog: dialog)
    }
}

// Opens SecretBar on the details of the secret: the action for a Spotlight result.
struct OpenSecretIntent: OpenIntent {
    static var title: LocalizedStringResource = "Open in SecretBar"

    @Parameter(title: "Secret")
    var target: SecretEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.select(target.id)
        return .result()
    }
}

// "Search in SecretBar" from Siri, Spotlight and Shortcuts (035): the system search schema opens
// the main window with the term in the search field. The search sees names and comments only.
// The macro @AppIntent(schema:) is in the SDK of Xcode 26 and later (Swift 6.2).
#if compiler(>=6.2)
@AppIntent(schema: .system.search)
struct SearchSecretsIntent: ShowInAppSearchResultsIntent {
    static let searchScopes: [StringSearchScope] = [.general]

    var criteria: StringSearchCriteria

    @MainActor
    func perform() async throws -> some IntentResult {
        Navigation.shared.search(criteria.term)
        return .result()
    }
}
#endif

#if compiler(>=6.4)
// macOS 27 (035): the system asks the app to index its entities again, for example after it
// rebuilt the Spotlight index. updateSpotlight follows the "Show in Spotlight" switch.
@available(macOS 27.0, *)
extension SecretQuery: IndexedEntityQuery {
    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        await Store.shared.updateSpotlight()
    }

    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        await Store.shared.updateSpotlight()
    }
}
#endif

struct SecretShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CopySecretIntent(),
                    phrases: ["Copy \(\.$secret) with \(.applicationName)",
                              "Copy a secret with \(.applicationName)",
                              "Скопировать \(\.$secret) в \(.applicationName)",
                              "Скопировать секрет в \(.applicationName)",
                              "Kopiere \(\.$secret) mit \(.applicationName)",
                              "Kopiere ein Geheimnis mit \(.applicationName)",
                              "Copier \(\.$secret) avec \(.applicationName)",
                              "Copier un secret avec \(.applicationName)",
                              "Copiar \(\.$secret) con \(.applicationName)",
                              "Copiar un secreto con \(.applicationName)",
                              "Copia \(\.$secret) con \(.applicationName)",
                              "Copia un segreto con \(.applicationName)",
                              "Copiar \(\.$secret) com \(.applicationName)",
                              "Copiar um segredo com \(.applicationName)",
                              "Skopiuj \(\.$secret) w \(.applicationName)",
                              "Skopiuj sekret w \(.applicationName)"],
                    shortTitle: "Copy Secret",
                    systemImageName: "key.fill")
        AppShortcut(intent: LockIntent(),
                    phrases: ["Lock \(.applicationName)",
                              "Заблокировать \(.applicationName)",
                              "Sperre \(.applicationName)",
                              "Verrouiller \(.applicationName)",
                              "Bloquear \(.applicationName)",
                              "Blocca \(.applicationName)",
                              "Zablokuj \(.applicationName)"],
                    shortTitle: "Lock SecretBar",
                    systemImageName: "lock.fill")
    }
}
