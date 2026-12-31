// Model of SecretBar: it runs `bin/secret` and the store helper and parses their output.
// The app never calls the keychain itself and never reads a value into its memory (constitution
// 1.4.0, III): a value goes to the clipboard through `secret copy` (the helper marks it concealed)
// and in through stdin of `secret set`.
import AppIntents
import AppKit
import CoreSpotlight
import Foundation
import Observation
import ServiceManagement
import SwiftUI

// MARK: data

struct Secret: Identifiable, Hashable {
    let name: String
    let comment: String
    let expiry: String  // YYYY-MM-DD or empty
    var id: String { name }

    // Days from today to the expiry date; negative when it passed; nil without a date.
    func daysLeft(today: Date = Date()) -> Int? {
        guard let d = Parse.day(expiry) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        return cal.dateComponents([.day], from: cal.startOfDay(for: today), to: d).day
    }

    // The project: the text before ":" of the comment ("shop: password ..."), the convention of
    // the agent rules. Without it: Parse.other.
    var project: String { Parse.project(comment) }
}

enum ActivityKind: Hashable {
    case access(op: String, who: String, names: String, detail: String)
    case touchID(result: String, detail: String)  // asked, confirmed, refused
}

// The detail field of the access log (045): "sh in=shop yolo lease=A,B". The program comes first.
struct RunDetail: Equatable {
    var program = ""
    var folder = ""
    var yolo = false
    var lease = [String]()

    init(_ detail: String) {
        var rest = [Substring]()
        for t in detail.split(separator: " ") {
            if t == "yolo" { yolo = true }
            else if t.hasPrefix("lease=") { lease = t.dropFirst(6).split(separator: ",").map(String.init) }
            else if t.hasPrefix("in="), t.count > 3 { folder = String(t.dropFirst(3)) }
            else { rest.append(t) }
        }
        program = rest.joined(separator: " ")
    }

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]

    // For the owner: "shell command in shop", not "sh".
    var label: String {
        let p = Self.shells.contains(program) ? String(localized: "shell command") : program
        if p.isEmpty { return folder }
        return folder.isEmpty ? p : String(localized: "\(p) in \(folder)")
    }
}

struct ActivityEntry: Identifiable, Hashable {
    let id: String
    let time: Date?
    let kind: ActivityKind
}

enum Grace: Equatable {
    case off
    case active(left: Int, idle: Int, limit: Int)
}

// The agent lease (026): how many names it holds and when the earliest end comes (epoch seconds).
struct LeaseInfo: Equatable {
    let count: Int
    let end: Int
    var endDate: Date { Date(timeIntervalSince1970: TimeInterval(end)) }
}

struct Status: Equatable {
    var grace: Grace = .off
    var idle: Int?
    var lease: LeaseInfo?
    // YOLO (041): the count of secrets in the memory of the agent; nil when YOLO is off
    var yolo: Int?
}

struct CommandResult {
    let status: Int32
    let out: String
    let err: String
    var timedOut = false
    var ok: Bool { status == 0 }
    // The reason can be above the last line: "not confirmed", then "cannot read NAME".
    var refused: Bool { err.contains("not confirmed") }
    // The last line of stderr without the "secret: " prefix: the message for the user.
    var message: String {
        let line = err.split(separator: "\n").last.map(String.init) ?? out.split(separator: "\n").last.map(String.init) ?? ""
        return line.replacingOccurrences(of: "secret: ", with: "").replacingOccurrences(of: "secret-vault: ", with: "")
    }
}

// MARK: paths

// Where the command lives. ~/.local/bin/secret is a symlink into the repository or into
// $(brew --prefix)/opt/secretbar/libexec (install.sh), so that root holds the helper and
// install.sh. SECRETBAR_ROOT overrides it. Only the first link is read (048): the opt link of
// Homebrew stays the same after an upgrade, the Cellar folder behind it does not.
enum Paths {
    static let home = NSHomeDirectory()
    static let root: String = {
        if let r = ProcessInfo.processInfo.environment["SECRETBAR_ROOT"], !r.isEmpty { return r }
        return rootOf(link: home + "/.local/bin/secret")
    }()
    static func rootOf(link: String) -> String {
        let url = URL(fileURLWithPath: link)
        var target = url
        if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: link) {
            target = URL(fileURLWithPath: dest, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
        }
        return target.deletingLastPathComponent().deletingLastPathComponent().path
    }
    static var secret: String { root + "/bin/secret" }
    // The helper of the Secure Enclave store (017, 018).
    static var store: String { root + "/build/secret-vault" }
    static var modeText: String {
        (try? String(contentsOfFile: mode, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    static let state = home + "/.local/state/secret"
    static var accessLog: String { state + "/access.log" }
    static let storeDir = home + "/.local/share/secret"
    static var agentLog: String { state + "/agent.log" }
    static var mode: String { state + "/store" }
    // Where SecretBar looks for references secret:NAME in .env files: the setting projectsDir
    // (defaults write local.secretcli.bar projectsDir ~/code), else the home folder (022).
    static var projects: String {
        guard let p = UserDefaults.standard.string(forKey: "projectsDir"), !p.isEmpty else { return home }
        let full = (p as NSString).expandingTildeInPath
        return FileManager.default.fileExists(atPath: full) ? full : home
    }
}

// MARK: process

// Runs a command off the main thread. CLAUDECODE goes away: the app works for a human, so the
// access log marks it "human" and `run` does not force the mask.
// `via` goes to the access log of `secret` as the source: "secretbar" or "shortcuts" (014).
// `timeout`: the agent answers one request at a time, so `status` waits while a Touch ID window is open.
func runCommand(_ path: String, _ args: [String], input: Data? = nil, via: String = "secretbar", timeout: Double? = nil) async -> CommandResult {
    await withCheckedContinuation { cont in
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env.removeValue(forKey: "CLAUDECODE")
            env["SECRET_VIA"] = via
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
            p.environment = env
            let out = Pipe(), err = Pipe(), inp = Pipe()
            p.standardOutput = out
            p.standardError = err
            p.standardInput = inp
            do { try p.run() } catch {
                cont.resume(returning: CommandResult(status: -1, out: "", err: "\(path): \(error.localizedDescription)"))
                return
            }
            let limit = DispatchWorkItem { if p.isRunning { p.terminate() } }
            if let t = timeout { DispatchQueue.global().asyncAfter(deadline: .now() + t, execute: limit) }
            // a command that ends before it reads its input must not end the app (SIGPIPE)
            _ = fcntl(inp.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            if let d = input { try? inp.fileHandleForWriting.write(contentsOf: d) }
            try? inp.fileHandleForWriting.close()
            var e = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async { e = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            let o = out.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            p.waitUntilExit()
            limit.cancel()
            cont.resume(returning: CommandResult(status: p.terminationStatus,
                                                 out: String(decoding: o, as: UTF8.self),
                                                 err: String(decoding: e, as: UTF8.self),
                                                 timedOut: timeout != nil && p.terminationReason == .uncaughtSignal))
        }
    }
}

// MARK: parsing (also checked by --selftest)

enum Parse {
    static func day(_ s: String) -> Date? {
        s.count == 10 ? dayFormat.date(from: s) : nil
    }
    // One for all: a new formatter for each secret made the list of expiring secrets slow.
    static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // The id of a log line: its text and its number among equal lines. It stays when the log grows.
    private static func lineID(_ kind: String, _ line: Substring, _ seen: inout [Substring: Int]) -> String {
        seen[line, default: 0] += 1
        return "\(kind)\(seen[line]!) \(line)"
    }

    // `secret-vault list`: NAME<TAB>COMMENT<TAB>EXPIRY, "-" for empty.
    static func list(_ text: String) -> [Secret] {
        text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 3, !f[0].isEmpty else { return nil }
            return Secret(name: f[0], comment: f[1] == "-" ? "" : f[1], expiry: f[2] == "-" ? "" : f[2])
        }
    }

    // `secret-vault status`: "ok off grace=N" or "ok active LEFT IDLE LIMIT grace=N".
    static func status(_ text: String) -> Status? {
        let f = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").map(String.init)
        guard f.first == "ok" else { return nil }
        var s = Status()
        var rest = [String]()
        // " lease=N:END" comes last and only when a lease exists (026)
        for t in f.dropFirst() {
            if t.hasPrefix("grace=") {
                s.idle = Int(t.dropFirst(6))
            } else if t.hasPrefix("yolo=") {
                s.yolo = Int(t.dropFirst(5))
            } else if t.hasPrefix("lease=") {
                let p = t.dropFirst(6).split(separator: ":").map(String.init)
                if p.count == 2, let n = Int(p[0]), let e = Int(p[1]), n > 0 { s.lease = LeaseInfo(count: n, end: e) }
            } else {
                rest.append(t)
            }
        }
        if rest.count == 4, rest[0] == "active", let l = Int(rest[1]), let i = Int(rest[2]), let m = Int(rest[3]) {
            s.grace = .active(left: l, idle: i, limit: m)
        }
        return s
    }

    // Access log of `secret`: TIME<TAB>OP<TAB>WHO<TAB>NAMES<TAB>DETAIL. No values in it.
    static func access(_ text: String) -> [ActivityEntry] {
        let iso = ISO8601DateFormatter()
        var seen = [Substring: Int]()
        return text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 4 else { return nil }
            return ActivityEntry(id: lineID("a", line, &seen), time: iso.date(from: f[0]),
                                 kind: .access(op: f[1], who: f[2], names: f[3], detail: f.count > 4 && f[4] != "-" ? f[4] : ""))
        }
    }

    // Agent log of the helper: "TIME pid=N touch id asked: REASON", "... touch id confirmed after 0.7s".
    static func touchID(_ text: String) -> [ActivityEntry] {
        let iso = ISO8601DateFormatter()
        var seen = [Substring: Int]()
        return text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
            guard parts.count == 3, parts[2].hasPrefix("touch id ") else { return nil }
            let rest = String(parts[2].dropFirst(9))
            let result: String, detail: String
            if rest.hasPrefix("asked: ") { result = "asked"; detail = String(rest.dropFirst(7)) }
            else if rest.hasPrefix("confirmed") { result = "confirmed"; detail = rest }
            else if rest.hasPrefix("refused") { result = "refused"; detail = rest }
            else { return nil }
            return ActivityEntry(id: lineID("t", line, &seen), time: iso.date(from: parts[0]), kind: .touchID(result: result, detail: detail))
        }
    }

    // Both logs, newest first.
    static func activity(access: String, agent: String, limit: Int) -> [ActivityEntry] {
        let all = Parse.access(access) + Parse.touchID(agent)
        // in the same second, the later line first
        let sorted = all.enumerated().sorted {
            let a = $0.element.time ?? .distantPast, b = $1.element.time ?? .distantPast
            return a == b ? $0.offset > $1.offset : a > b
        }
        return sorted.prefix(limit).map(\.element)
    }

    static let other = String(localized: "Other")

    // A search query as the name of a new secret: "shop db pass" → SHOP_DB_PASS (025).
    static func suggestedName(_ query: String) -> String? {
        let n = query.trimmingCharacters(in: .whitespaces).uppercased()
            .replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
        return validName(n) ? n : nil
    }

    static func project(_ comment: String) -> String {
        guard let r = comment.range(of: ":") else { return other }
        let p = comment[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        return p.isEmpty || p.count > 40 ? other : p
    }

    // secretbar://open or secretbar://open/NAME (045); nil: another link.
    static func link(_ url: URL) -> (name: String?, Void)? {
        guard url.scheme?.lowercased() == "secretbar", url.host() == "open" else { return nil }
        let name = String(url.path(percentEncoded: false).drop { $0 == "/" })
        if name.isEmpty { return (nil, ()) }
        return validName(name) ? (name, ()) : nil
    }

    // References KEY=secret:NAME in the text of a dotenv file: (key, name). The rules of parse_line
    // in bin/secret: quotes, spaces around the value, CRLF; a comment is not a reference.
    static func references(_ text: String) -> [(key: String, name: String)] {
        var out = [(key: String, name: String)]()
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            var value = line[line.index(after: eq)...].drop { $0 == " " || $0 == "\t" }
            if let q = value.first, q == "\"" || q == "'" { value = value.dropFirst() }
            guard value.hasPrefix("secret:") else { continue }
            let name = value.dropFirst(7).prefix { $0.isLetter || $0.isNumber || "_.-".contains($0) }
            var key = line[..<eq].trimmingCharacters(in: .whitespaces)
            if key.hasPrefix("export ") { key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            // the key goes to the card and to the clipboard: a variable name only, else no key
            // (a .env of a cloned repo can hold any text before =secret:)
            // ASCII checked by hand: `$` of a regex also matches before a final \r or \n
            if !Parse.isVariableName(key) { key = "" }
            if !name.isEmpty { out.append((key, String(name))) }
        }
        return out
    }

    // A shell variable name: [A-Za-z_][A-Za-z0-9_]*, 1...64 ASCII characters.
    static func isVariableName(_ s: String) -> Bool {
        let u = Array(s.utf8)
        guard (1...64).contains(u.count), !(48...57).contains(u[0]) else { return false }
        return u.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    // The same keys in the other layout: ЙЦУКЕН ↔ QWERTY (Mac "Russian" and "ABC"). nil when the
    // query has letters of both layouts or none to change.
    private static let en = Array("`qwertyuiop[]asdfghjkl;'zxcvbnm,.")
    private static let ru = Array("ёйцукенгшщзхъфывапролджэячсмитьбю")
    private static let enToRu = Dictionary(uniqueKeysWithValues: zip(en, ru))
    private static let ruToEn = Dictionary(uniqueKeysWithValues: zip(ru, en))

    static func swapLayout(_ q: String) -> String? {
        let s = q.lowercased()
        let hasRu = s.contains { ruToEn[$0] != nil }
        let hasEn = s.contains { $0.isLetter && enToRu[$0] != nil }
        guard hasRu != hasEn else { return nil }
        let map = hasRu ? ruToEn : enToRu
        return String(s.map { map[$0] ?? $0 })
    }

    static func validName(_ n: String) -> Bool {
        n.range(of: "^[A-Za-z_][A-Za-z0-9_.-]*$", options: .regularExpression) != nil && !n.hasPrefix("__secret-cli.")
    }
}

// MARK: store

@MainActor
@Observable
final class Store {
    // A run with --spotlight-check, --spotlight-clear or --snapshot is a tool, not the app: no
    // commands, no index updates, else the check itself rebuilds the index it checks (016).
    nonisolated static let isTool = CommandLine.arguments.contains { $0.hasPrefix("--spotlight-") || $0 == "--snapshot" || $0 == "--demo" }
    static let shared = Store(demo: isTool)

    var secrets: [Secret] = []
    var status = Status()
    var storeOn = true
    var activity: [ActivityEntry] = []
    var references: [String: [String]] = [:]  // NAME → .env files with secret:NAME
    var envKeys: [String: String] = [:]        // NAME → the key that holds secret:NAME
    var busy: String?
    var feedback: Feedback?
    var problem: String?
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    var hotKeyOK = true
    // Names and comments of the secrets in the Spotlight index; values never go there.
    var spotlight = UserDefaults.standard.object(forKey: "spotlight") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(spotlight, forKey: "spotlight")
            Task { await updateSpotlight() }
        }
    }

    // How many windows of the app are open: the poll is every 5 s with a window, every 30 s without.
    @ObservationIgnored var visibleWindows = 0 { didSet { if visibleWindows > 0 { Task { await refreshStatus() } } } }
    let demo: Bool
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var watcher: Watcher?
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var running = 0  // actions in progress; `busy` ends with the last one
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var known: Status?  // the last good status, for the notifications (043)

    // The result of the last action, for a few seconds (044).
    struct Feedback: Equatable {
        let id = UUID()
        let text: String
        let symbol: String
        let error: Bool
    }

    init(demo: Bool = false) {
        self.demo = demo
        if demo { loadDemo(); return }
        watcher = Watcher(paths: [Paths.state, Paths.storeDir]) { [weak self] files in
            Task { await self?.filesChanged(files) }
        }
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                await self.poll()
            }
        }
        Task {
            await refreshAll()
            await healSpotlight()
            await checkNotifications()
        }
    }

    // MARK: state

    var grace: Grace { status.grace }
    // A read is possible without a question: the grace time, YOLO or a lease. Lock ends all three.
    var isOpen: Bool { grace != .off || status.yolo != nil || status.lease != nil }
    var expiring: [Secret] {
        secrets.filter { ($0.daysLeft() ?? 99) <= 30 }.sorted { $0.expiry < $1.expiry }
    }
    var expiredCount: Int { secrets.filter { ($0.daysLeft() ?? 1) < 0 }.count }
    var soonCount: Int { secrets.filter { if let d = $0.daysLeft() { return d >= 0 && d <= 30 } else { return false } }.count }
    var needsAttention: Bool { problem != nil || expiredCount > 0 }
    var projects: [(name: String, count: Int)] {
        Dictionary(grouping: secrets, by: \.project).map { ($0.key, $0.value.count) }
            .sorted { $0.name == Parse.other ? false : $1.name == Parse.other ? true : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var menuSymbol: String {
        if let f = feedback { return f.error ? "exclamationmark.lock.fill" : "checkmark" }
        if needsAttention { return "lock.trianglebadge.exclamationmark.fill" }
        return isOpen ? "lock.open.fill" : "lock.fill"
    }

    var statusLine: String {
        if let p = problem { return p }
        if let n = status.yolo { return String(localized: "YOLO on: \(n) secrets, no Touch ID for agents") }
        switch grace {
        case .off:
            if let l = status.lease {
                return String(localized: "Leased names: \(l.count) · until \(l.endDate.formatted(date: .omitted, time: .shortened))")
            }
            return String(localized: "Closed · the next read asks for Touch ID")
        case .active(let left, _, _): return String(localized: "Open · \(Format.duration(left)) more without a question")
        }
    }

    // The result of the last action, else the state: the subtitle of the windows.
    var subtitle: String { feedback?.text ?? statusLine }

    // The name first, then the comment; then the same for the query in the other keyboard layout
    // (пшерги finds GITHUB, 015).
    func filter(_ query: String, in list: [Secret]? = nil) -> [Secret] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let base = list ?? secrets
        guard !q.isEmpty else { return base }
        var out = [Secret]()
        var seen = Set<String>()
        for term in [q, Parse.swapLayout(q)].compactMap({ $0 }) {
            let lname = base.filter { $0.name.lowercased().contains(term) }
            let lcomment = base.filter { $0.comment.lowercased().contains(term) }
            for s in lname + lcomment where seen.insert(s.name).inserted { out.append(s) }
        }
        return out
    }

    // MARK: refresh

    private func poll() async {
        tick += 1
        if visibleWindows > 0 || tick % 6 == 0 { await refreshStatus() }
        // not awaited: a question of the system must not stop the poll
        if tick % 720 == 0 { Task { await checkNotifications() } }  // every hour
        if tick % 120 == 0 { Task { await healSpotlight() } }  // every 10 minutes
    }

    // The command changed the store or wrote to a log (045).
    private func filesChanged(_ files: Set<String>) async {
        refreshActivity()
        await refreshStatus()
        if !files.isDisjoint(with: ["vault", "store"]) { await refreshList() }
    }

    func refreshAll() async {
        await refreshStatus()
        await refreshList()
        refreshActivity()
        refreshReferences()
    }

    // One request at a time; a call during a request makes one more after it.
    func refreshStatus() async {
        guard !demo else { return }
        if refreshing { refreshAgain = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            refreshAgain = false
            await readStatus()
        } while refreshAgain
    }

    private func readStatus() async {
        storeOn = Paths.modeText == "vault"
        guard storeOn else { status = Status(); problem = String(localized: "The Secure Enclave store is off. Run: secret migrate --backup FILE"); return }
        let r = await runCommand(Paths.store, ["status"], timeout: 5)
        if r.timedOut { return }  // a Touch ID window is open: the last state stays
        guard r.ok, let s = Parse.status(r.out) else {
            problem = String(localized: "The helper does not start. Run: \(Paths.root)/install.sh")
            status = Status()
            return
        }
        problem = nil
        if s != status { status = s }
        let events = AccessEvent.changes(from: known, to: s)
        known = s
        // not awaited: the permission question must not stop the poll
        if !events.isEmpty { Task { await Notifier.shared.handle(events) } }
    }

    func refreshList() async {
        guard !demo else { return }
        let r = await runCommand(Paths.store, ["list"], timeout: 10)
        guard r.ok else { return }
        let list = Parse.list(r.out)
        if list != secrets {
            secrets = list
            await updateSpotlight()
        }
    }

    func refreshActivity() {
        guard !demo else { return }
        Task.detached(priority: .userInitiated) {
            let list = Parse.activity(access: Store.tail(Paths.accessLog), agent: Store.tail(Paths.agentLog), limit: 40)
            await MainActor.run { if Store.shared.activity != list { Store.shared.activity = list } }
        }
    }

    // The last whole lines of a log, 64 KB at most.
    nonisolated static func tail(_ path: String, bytes: UInt64 = 65_536) -> String {
        guard let h = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0, start = size > bytes ? size - bytes : 0
        try? h.seek(toOffset: start)
        let text = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        guard start > 0 else { return text }
        return text.firstIndex(of: "\n").map { String(text[text.index(after: $0)...]) } ?? ""
    }

    // .env files under the projects folder, 4 levels deep, without node_modules, .git, venvs.
    func refreshReferences() {
        guard !demo else { return }
        scan?.cancel()
        scan = Task.detached(priority: .utility) {
            let (map, keys) = Store.scanReferences(root: Paths.projects)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                Store.shared.references = map
                Store.shared.envKeys = keys
            }
        }
    }

    nonisolated static func scanReferences(root: String) -> ([String: [String]], [String: String]) {
        var map = [String: [String]]()
        var keys = [String: String]()
        let skip: Set<String> = ["node_modules", ".git", ".venv", "venv", "site-packages", "Library", ".Trash", "OrbStack"]
        guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsPackageDescendants]) else { return (map, keys) }
        while !Task.isCancelled, let url = e.nextObject() as? URL {
            let name = url.lastPathComponent
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                if skip.contains(name) || e.level > 4 { e.skipDescendants() }
                continue
            }
            guard name == ".env" || name.hasPrefix(".env.") || name.hasSuffix(".env") else { continue }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let rel = url.path.replacingOccurrences(of: Paths.home + "/", with: "~/")
            for r in Parse.references(text) {
                map[r.name, default: []].append(rel)
                if keys[r.name] == nil, !r.key.isEmpty { keys[r.name] = r.key }
            }
        }
        return (map, keys)
    }

    // MARK: actions

    // The menu bar icon and the subtitles show the result. An error in a window is an alert of this
    // window. Without a window the result is a notification. `origin` is the window of the action:
    // the Touch ID window takes the focus, so the caller reads it before the command runs.
    func show(_ text: String, symbol: String = "checkmark.circle.fill", error: Bool = false, origin: NSWindow?, notify: Bool = true) {
        let f = Feedback(text: text, symbol: symbol, error: error)
        feedback = f
        Task {
            try? await Task.sleep(for: .seconds(error ? 5 : 3))
            if feedback == f { feedback = nil }
        }
        guard !demo else { return }
        if let w = origin, w.isVisible {
            AccessibilityNotification.Announcement(text).post()
            guard error, w.isSheet || w.styleMask.contains(.titled) else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "The action did not complete")
            alert.informativeText = text
            alert.beginSheetModal(for: w.attachedSheet ?? w, completionHandler: nil)
        } else if notify {
            Task { await Notifier.shared.result(text, error: error) }
        }
    }

    func show(_ text: String, symbol: String = "checkmark.circle.fill", error: Bool = false) {
        show(text, symbol: symbol, error: error, origin: NSApp.keyWindow)
    }

    @discardableResult
    private func perform(_ label: String, _ args: [String], input: Data? = nil, done: String, symbol: String = "checkmark.circle.fill",
                         refresh: Bool = true, via: String = "secretbar") async -> Bool {
        // Shortcuts shows its own dialog with the result.
        let origin = NSApp.keyWindow, notify = via != "shortcuts"
        busy = label
        running += 1
        defer { running -= 1; if running == 0 { busy = nil } }
        let r = await runCommand(Paths.secret, args, input: input, via: via)
        if r.ok {
            show(done, symbol: symbol, origin: origin, notify: notify)
            if refresh { await refreshList(); refreshReferences() }
            await refreshStatus()
            refreshActivity()
        } else {
            let m = r.message
            show(r.refused ? String(localized: "Touch ID not confirmed") : m.isEmpty ? String(localized: "Error") : m,
                 symbol: "xmark.octagon.fill", error: true, origin: origin, notify: notify)
        }
        return r.ok
    }

    // YOLO (041): on asks Touch ID once in the helper, off needs none. No intent for Shortcuts.
    func setYolo(_ on: Bool) async {
        guard !demo else { status.yolo = on ? secrets.count : nil; return }
        await perform("YOLO", ["yolo", on ? "on" : "off"],
                      done: on ? String(localized: "YOLO on: agents need no Touch ID") : String(localized: "YOLO off"),
                      symbol: on ? "bolt.fill" : "lock.fill", refresh: false)
    }

    // Ends all leases of the agent: `secret lease --revoke` (026). The row goes with the next status.
    func revokeLease() async {
        guard !demo else { status.lease = nil; return }
        await perform("Lease", ["lease", "--revoke"], done: String(localized: "Lease revoked"), symbol: "lock.fill", refresh: false)
    }

    @discardableResult
    func lock(notify: Bool = true) async -> Bool {
        guard !demo else { return true }
        let origin = NSApp.keyWindow
        busy = "Lock"
        running += 1
        let r = await runCommand(Paths.store, ["lock"])
        running -= 1
        if running == 0 { busy = nil }
        await refreshStatus()
        show(r.ok ? String(localized: "Locked") : r.message, symbol: "lock.fill", error: !r.ok, origin: origin, notify: notify)
        return r.ok
    }

    // The value goes from the agent to the clipboard inside `secret copy`; the app never sees it.
    @discardableResult
    func copy(_ name: String, via: String = "secretbar") async -> Bool {
        guard !demo else { return true }
        return await perform("Copy \(name)", ["copy", name, "30"], done: String(localized: "\(name) copied · cleared in 30 s"),
                             symbol: "doc.on.clipboard.fill", refresh: false, via: via)
    }

    // ↩ copies the reference, ⇧↩ the value (025).
    func pick(_ name: String, value: Bool) async {
        if value { await copy(name) } else { copyReference(name) }
    }
    static var shiftDown: Bool { NSEvent.modifierFlags.contains(.shift) }

    // saved: right after the add sheet (019), one message for both facts.
    func copyReference(_ name: String, saved: Bool = false, notify: Bool = true) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("secret:\(name)", forType: .string)
        show(saved ? String(localized: "\(name) saved · reference secret:\(name) copied") : String(localized: "Reference secret:\(name) copied"),
             symbol: "link", origin: NSApp.keyWindow, notify: notify)
    }

    func add(name: String, comment: String, expiry: String, value: String) async -> Bool {
        var args = ["set", "--new", "-c", comment]
        if !expiry.isEmpty { args += ["-x", expiry] }
        args.append(name)
        return await perform("Save \(name)", args, input: Data(value.utf8), done: String(localized: "\(name) saved"))
    }

    func generate(name: String, comment: String, expiry: String, length: Int, charset: String) async -> Bool {
        var args = ["gen", "-l", String(length), "-s", charset, "-c", comment]
        if !expiry.isEmpty { args += ["-x", expiry] }
        return await perform("Generate \(name)", args + [name], done: String(localized: "\(name) generated"))
    }

    func update(_ s: Secret, comment: String, expiry: String, newValue: String) async -> Bool {
        if comment != s.comment {
            guard await perform("Comment", ["note", s.name, comment], done: String(localized: "Saved")) else { return false }
        }
        if expiry != s.expiry {
            guard await perform("Expiry", ["expire", s.name, expiry.isEmpty ? "none" : expiry], done: String(localized: "Saved")) else { return false }
        }
        if !newValue.isEmpty {
            guard await perform("Value", ["set", s.name], input: Data(newValue.utf8), done: String(localized: "Value of \(s.name) replaced")) else { return false }
        }
        return true
    }

    func rename(_ s: Secret, to new: String) async -> Bool {
        await perform("Rename", ["mv", s.name, new], done: "\(s.name) → \(new)")
    }

    func delete(_ s: Secret) async -> Bool {
        await perform("Delete", ["rm", s.name], done: String(localized: "\(s.name) deleted"), symbol: "trash.fill")
    }

    func setGrace(_ seconds: Int) async {
        await perform("Grace", ["touchid", "grace", String(seconds)],
                      done: seconds == 0 ? String(localized: "Touch ID for each read") : String(localized: "No question for \(seconds / 60) idle min"), refresh: false)
    }

    func export(to url: URL, password: String) async -> Bool {
        await perform("Backup", ["export", "-f", "--pass-stdin", url.path], input: Data((password + "\n").utf8),
                      done: String(localized: "Backup saved: \(url.lastPathComponent)"), symbol: "externaldrive.fill.badge.checkmark", refresh: false)
    }

    func toggleLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            show(String(localized: "Open at login: \(error.localizedDescription)"), symbol: "xmark.octagon.fill", error: true)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Spotlight

    // Names and comments only, never values. Off: the index of the app is deleted.
    func updateSpotlight() async {
        guard !demo else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAllSearchableItems()
        guard spotlight else { return }
        let entities = secrets.map(SecretEntity.init)
        try? await index.indexAppEntities(entities)
        if !spotlight { try? await index.deleteAllSearchableItems() }  // turned off meanwhile
    }

    // The system can empty the index of the app after it was built, for example on a reinstall.
    // The list did not change, so updateSpotlight does not run again: compare the counts (016).
    func healSpotlight() async {
        guard !demo, spotlight, !secrets.isEmpty, let n = await SpotlightIndex.count(), n != secrets.count else { return }
        await updateSpotlight()
    }

    // MARK: notifications

    func checkNotifications() async {
        guard !demo else { return }
        let expired = secrets.filter { ($0.daysLeft() ?? 1) < 0 }
        let soon = secrets.filter { if let d = $0.daysLeft() { return d >= 0 && d <= 7 } else { return false } }
        if !expired.isEmpty {
            await Notifier.shared.daily(.expiry, key: "expired", title: String(localized: "Expired secrets: \(expired.count)"),
                                        body: expired.prefix(4).map(\.name).joined(separator: ", "))
        } else if !soon.isEmpty {
            await Notifier.shared.daily(.expiry, key: "soon", title: String(localized: "Secrets expire within 7 days: \(soon.count)"),
                                        body: soon.prefix(4).map(\.name).joined(separator: ", "))
        } else {
            Notifier.shared.remove(.expiry)
        }
        if let p = problem {
            await Notifier.shared.daily(.problem, key: "problem", title: "SecretBar", body: p)
        } else {
            Notifier.shared.remove(.problem)
        }
    }

    // MARK: demo (for --snapshot; no command runs)

    private func loadDemo() {
        let cal = Calendar.current
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        func day(_ n: Int) -> String { f.string(from: cal.date(byAdding: .day, value: n, to: Date())!) }
        secrets = [
            Secret(name: "SHOP_DB_PASSWORD", comment: "shop: PostgreSQL password of USER, works on both replicas", expiry: ""),
            Secret(name: "SHOP_DB_USER", comment: "shop: PostgreSQL login", expiry: ""),
            Secret(name: "SHOP_GRAFANA_PASSWORD", comment: "shop: Grafana password (admin)", expiry: day(5)),
            Secret(name: "SHOP_JWT_SECRET", comment: "shop: prod API JWT signing key", expiry: ""),
            Secret(name: "BILLING_API_TOKEN", comment: "billing: prod API token for the billing service", expiry: day(120)),
            Secret(name: "ETL_FERNET_KEY", comment: "etl: Fernet key of the local stack", expiry: ""),
            Secret(name: "GITHUB_TOKEN", comment: "GitHub personal token for gh", expiry: day(-3)),
            Secret(name: "JENKINS_ADMIN_PASSWORD", comment: "jenkins: admin password of the local Jenkins", expiry: ""),
            Secret(name: "WIKI_ADMIN_PASSWORD", comment: "wiki: prod wiki admin password", expiry: day(40)),
        ]
        status = Status(grace: .active(left: 1640, idle: 1800, limit: 26880), idle: 1800)
        references = ["SHOP_DB_PASSWORD": ["~/projects/shop/.env", "~/projects/shop-worker/.env"],
                      "BILLING_API_TOKEN": ["~/projects/billing/.env", "~/projects/billing-web/.env"]]
        let now = Date()
        activity = [
            ActivityEntry(id: "1", time: now.addingTimeInterval(-40), kind: .access(op: "run", who: "agent", names: "SHOP_DB_USER SHOP_DB_PASSWORD", detail: "sh")),
            ActivityEntry(id: "2", time: now.addingTimeInterval(-160), kind: .touchID(result: "confirmed", detail: "confirmed after 0.7s")),
            ActivityEntry(id: "3", time: now.addingTimeInterval(-162), kind: .touchID(result: "asked", detail: "use SHOP_DB_USER SHOP_DB_PASSWORD for sh")),
            ActivityEntry(id: "4", time: now.addingTimeInterval(-900), kind: .access(op: "copy", who: "human", names: "BILLING_API_TOKEN", detail: "")),
            ActivityEntry(id: "5", time: now.addingTimeInterval(-3600), kind: .access(op: "run", who: "agent", names: "ETL_FERNET_KEY", detail: "docker")),
        ]
    }
}

// MARK: format

enum Format {
    static func duration(_ seconds: Int) -> String {
        if seconds >= 3600 { return String(localized: "\(seconds / 3600) h \(seconds % 3600 / 60) min") }
        if seconds >= 60 { return String(localized: "\(seconds / 60) min") }
        return String(localized: "\(seconds) s")
    }
}

// MARK: selftest

// `SecretBar --selftest`: the parsers, without the interface (tests/run.sh, 012, 014).
enum SelfTest {
    @MainActor
    static func run() -> Bool {
        var failed = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok    " : "FAIL  ") + name)
            if !ok { failed += 1 }
        }
        let list = Parse.list("A_ONE\tкоммент\t-\nB_TWO\t-\t2030-01-01\nbad line\n")
        check("list: two rows", list.count == 2)
        check("list: comment kept", list.first?.comment == "коммент")
        check("list: empty comment", list.last?.comment == "")
        check("list: expiry", list.last?.expiry == "2030-01-01")
        check("status: off", Parse.status("ok off grace=1800\n") == Status(grace: .off, idle: 1800))
        check("status: active", Parse.status("ok active 1799 1800 28799 grace=1800") == Status(grace: .active(left: 1799, idle: 1800, limit: 28799), idle: 1800))
        check("status: no policy", Parse.status("ok off grace=none")?.idle == nil)
        check("status: error", Parse.status("err") == nil)
        check("status: lease", Parse.status("ok off grace=1800 lease=2:1900000000") == Status(grace: .off, idle: 1800, lease: LeaseInfo(count: 2, end: 1900000000)))
        check("status: active and lease", Parse.status("ok active 1799 1800 28799 grace=none lease=1:1900000000") == Status(grace: .active(left: 1799, idle: 1800, limit: 28799), idle: nil, lease: LeaseInfo(count: 1, end: 1900000000)))
        check("status: no lease", Parse.status("ok off grace=1800")?.lease == nil)
        check("status: yolo", Parse.status("ok off grace=1800 yolo=3")?.yolo == 3)
        check("status: lease and yolo", Parse.status("ok off grace=1800 lease=1:1900000000 yolo=4") == Status(grace: .off, idle: 1800, lease: LeaseInfo(count: 1, end: 1900000000), yolo: 4))
        check("status: no yolo", Parse.status("ok off grace=1800")?.yolo == nil)
        let yolo = Status(yolo: 3), lease = Status(lease: LeaseInfo(count: 2, end: 1900000000))
        let longer = Status(lease: LeaseInfo(count: 2, end: 1900003600)), fewer = Status(lease: LeaseInfo(count: 1, end: 1900000000))
        check("events: the first state only cleans up", AccessEvent.changes(from: nil, to: Status()) == [.yoloOff, .leaseEnded])
        check("events: the first state with yolo posts nothing", AccessEvent.changes(from: nil, to: yolo) == [.leaseEnded])
        check("events: yolo on", AccessEvent.changes(from: Status(), to: yolo) == [.yoloOn(3)])
        check("events: yolo off", AccessEvent.changes(from: yolo, to: Status()) == [.yoloOff])
        check("events: a new count of yolo is quiet", AccessEvent.changes(from: yolo, to: Status(yolo: 4)).isEmpty)
        check("events: lease on", AccessEvent.changes(from: Status(), to: lease) == [.lease(LeaseInfo(count: 2, end: 1900000000))])
        check("events: lease extended", AccessEvent.changes(from: lease, to: longer) == [.lease(LeaseInfo(count: 2, end: 1900003600))])
        check("events: fewer leased names are quiet", AccessEvent.changes(from: lease, to: fewer).isEmpty)
        check("events: lease ended", AccessEvent.changes(from: lease, to: Status()) == [.leaseEnded])
        check("events: no change", AccessEvent.changes(from: yolo, to: yolo).isEmpty)
        let access = "2026-10-07T12:00:00Z\tget\thuman\tA\t-\n2026-10-07T12:01:00Z\trun\tagent\tA B\tsh\n"
        let agent = "2026-10-07T12:00:30Z pid=5 touch id asked: use A for sh\n2026-10-07T12:00:31Z pid=5 touch id confirmed after 0.7s\n2026-10-07T12:00:32Z pid=5 preload: 3 values\n"
        let a = Parse.activity(access: access, agent: agent, limit: 10)
        check("activity: merged, newest first", a.count == 4 && a.first?.kind == .access(op: "run", who: "agent", names: "A B", detail: "sh"))
        check("activity: touch id", a[1].kind == .touchID(result: "confirmed", detail: "confirmed after 0.7s"))
        check("activity: limit", Parse.activity(access: access, agent: agent, limit: 2).count == 2)
        check("project: prefix", Parse.project("etl-pilot: пароль") == "etl-pilot")
        check("project: none", Parse.project("GitHub token") == Parse.other)
        check("detail: shell, folder and yolo", { let d = RunDetail("sh in=shop yolo"); return d.program == "sh" && d.folder == "shop" && d.yolo && d.lease.isEmpty }())
        check("detail: leases", RunDetail("node lease=A_ONE,B_TWO").lease == ["A_ONE", "B_TWO"])
        check("detail: an old line stays", RunDetail("psql").label == "psql" && RunDetail("").label.isEmpty)
        check("detail: the shell has no technical name", !RunDetail("sh").label.isEmpty && RunDetail("sh").label != "sh" && RunDetail("sh in=shop").label.contains("shop"))
        check("touch id: a shell command in a folder", ActivityEntry.describe("use A for a shell command in shop").contains(RunDetail("sh in=shop").label))
        func link(_ s: String) -> (name: String?, Void)? { URL(string: s).flatMap(Parse.link) }
        check("link: the window", link("secretbar://open") != nil && link("secretbar://open")?.name == nil)
        check("link: a secret", link("secretbar://open/SHOP_DB_PASSWORD")?.name == "SHOP_DB_PASSWORD")
        check("link: others are refused", link("secretbar://copy/A") == nil && link("https://open/A") == nil && link("secretbar://open/a%20b") == nil)
        check("dialog: unknown kinds are refused", DialogRequest.parse([]) == nil && DialogRequest.parse(["get", "A"]) == nil
              && DialogRequest.parse(["password"]) == nil && DialogRequest.parse(["ask", "A B"]) == nil && DialogRequest.parse(["github", "A"]) == nil)
        check("dialog: ask has a hidden field and the name", { let r = DialogRequest.parse(["ask", "SHOP_KEY", "the text"]); return r?.input == true && r?.title.contains("SHOP_KEY") == true && r?.text.hasSuffix("the text") == true && r?.text != "the text" }())
        check("dialog: no control or bidi characters of the caller", DialogRequest.plain("a\nb\u{202E}c\u{7}") == "a b c " && DialogRequest.plain(String(repeating: "x", count: 900)).count == 401)
        check("dialog: passwords asks for the code and shows the names", { let r = DialogRequest.parse(["passwords", "push", "SHOP_KEY", "BILLING_KEY"]); return r?.code == true && r?.input == true && r?.text.contains("SHOP_KEY, BILLING_KEY") == true }())
        check("dialog: passwords refuses a bad action or name", DialogRequest.parse(["passwords", "push"]) == nil && DialogRequest.parse(["passwords", "delete", "A"]) == nil && DialogRequest.parse(["passwords", "pull", "a b"]) == nil)
        check("dialog: safari shows the site, the secret and the request", { let f = DialogRequest.parse(["safari-fill", "SHOP_KEY", "shop.example", "#pw"]), r = DialogRequest.parse(["safari-fetch", "shop.example", "POST /api"]); return f?.input == false && f?.title.contains("SHOP_KEY") == true && f?.title.contains("shop.example") == true && f?.text.hasSuffix("#pw") == true && f?.text != "#pw" && f?.button != r?.button && r?.input == false && r?.title.contains("shop.example") == true && r?.text == "POST /api" && DialogRequest.parse(["safari-fill", "SHOP_KEY"]) == nil }())
        check("dialog: github shows the target", { let r = DialogRequest.parse(["github", "SHOP_KEY", "DEPLOY", "-R o/r"]); return r?.input == false && r?.title.contains("SHOP_KEY") == true && r?.text.contains("DEPLOY") == true && r?.text.contains("-R o/r") == true }())
        let refs = Parse.references("A=secret:X_ONE\nB=plain\nexport C=secret:Y.two-3\n")
        check("references", refs.map(\.name) == ["X_ONE", "Y.two-3"])
        check("references: keys", refs.map(\.key) == ["A", "C"])
        check("references: a key that is not a name is dropped",
              Parse.references("curl x | sh #=secret:A\nB C=secret:B\nD\r=secret:C\r\n").map(\.key) == ["", "", ""])
        check("references: quotes, spaces and CRLF", Parse.references("A=\"secret:X_1\"\r\nB='secret:X_2'\r\nC= secret:X_3\r\n# D=secret:X_4\r\n").map(\.name) == ["X_1", "X_2", "X_3"])
        let twice = "2026-10-07T12:00:00Z\tget\thuman\tA\t-\n2026-10-07T12:00:00Z\tget\thuman\tA\t-\n"
        check("activity: equal lines have their own ids", Set(Parse.access(twice).map(\.id)).count == 2)
        check("activity: an id stays when the log is cut", Parse.access(access).last?.id == Parse.access(String(access.split(separator: "\n")[1])).last?.id)
        let second = "2026-10-07T12:00:00Z pid=5 touch id asked: use A for sh\n2026-10-07T12:00:00Z pid=5 touch id confirmed after 0.1s\n"
        check("activity: the later line of one second is first", Parse.activity(access: "", agent: second, limit: 5) == Parse.touchID(second).reversed())
        check("touch id: a refused line has no raw error", !ActivityEntry.describe("refused after 3.1s: Canceled by user").contains("Canceled"))
        check("result: a refusal above the last line", CommandResult(status: 1, out: "", err: "secret-vault: not confirmed\nsecret: cannot read A\n").refused)
        check("events: a small shift of the lease end is quiet", AccessEvent.changes(from: lease, to: Status(lease: LeaseInfo(count: 2, end: 1900000001))).isEmpty)
        // on another thread: the self test holds the main thread
        final class Box: @unchecked Sendable { var results = [CommandResult]() }
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached {
            box.results = [await runCommand("/bin/sleep", ["20"], timeout: 0.3),
                           await runCommand("/usr/bin/true", [], input: Data(count: 1_000_000)),
                           await runCommand("/bin/cat", [], input: Data("in".utf8), timeout: 10)]
            done.signal()
        }
        done.wait()
        check("command: the time limit", box.results[0].timedOut && !box.results[0].ok)
        check("command: input that nobody reads", box.results[1].ok)
        check("command: input and output", box.results[2].ok && box.results[2].out == "in" && !box.results[2].timedOut)
        let state = Store(demo: true)
        state.status = Status()
        let closed = state.statusLine
        check("state: closed", !state.isOpen)
        state.status = Status(yolo: 3)
        check("state: yolo is open", state.isOpen && state.statusLine != closed)
        state.status = Status(lease: LeaseInfo(count: 2, end: 1900000000))
        check("state: a lease is open", state.isOpen && state.statusLine != closed)
        check("variable name", Parse.isVariableName("JENKINS_ADMIN_PASSWORD") && Parse.isVariableName("_a1"))
        check("variable name: rejects", !Parse.isVariableName("A\r") && !Parse.isVariableName("A\n") && !Parse.isVariableName("1A")
              && !Parse.isVariableName("") && !Parse.isVariableName("ИМЯ") && !Parse.isVariableName(String(repeating: "A", count: 65)))
        check("layout: ru to en", Parse.swapLayout("пшерги") == "github")
        check("layout: en to ru", Parse.swapLayout("ctrhtn") == "секрет")
        check("layout: underscore kept", Parse.swapLayout("сщтт_") == "conn_")
        check("layout: mixed is left", Parse.swapLayout("gitхаб") == nil)
        check("layout: digits only", Parse.swapLayout("123") == nil)
        check("name: valid", Parse.validName("SHOP_DB_PASSWORD"))
        check("name: reserved", !Parse.validName("__secret-cli.policy"))
        check("name: space", !Parse.validName("A B"))
        check("suggested name", Parse.suggestedName(" shop db-pass ") == "SHOP_DB_PASS")
        check("suggested name: invalid", Parse.suggestedName("1abc") == nil && Parse.suggestedName("") == nil && Parse.suggestedName("пароль") == nil)
        check("days: past is negative", (Secret(name: "X", comment: "", expiry: "2000-01-01").daysLeft() ?? 0) < 0)
        check("days: none", Secret(name: "X", comment: "", expiry: "").daysLeft() == nil)
        let store = Store(demo: true)
        check("filter: name before comment", store.filter("password").first?.name == "SHOP_DB_PASSWORD")
        check("filter: by comment", store.filter("jwt").map(\.name) == ["SHOP_JWT_SECRET"])
        check("filter: other layout", store.filter("зфыыцщкв").first?.name == "SHOP_DB_PASSWORD")
        check("filter: no duplicates", Set(store.filter("pass").map(\.name)).count == store.filter("pass").count)
        let many = (0..<2000).map { Secret(name: "PROJECT\($0 % 40)_KEY_\($0)", comment: "project\($0 % 40): ключ номер \($0)", expiry: "") }
        let t0 = Date()
        for q in ["key_19", "ключ", "лун", "zzz"] { _ = store.filter(q, in: many) }
        let ms = Date().timeIntervalSince(t0) * 1000 / 4
        check("filter: 2000 secrets under 50 ms (\(Int(ms)) ms)", ms < 50)
        print("selftest: \(failed == 0 ? "passed" : "\(failed) failed")")
        return failed == 0
    }
}
