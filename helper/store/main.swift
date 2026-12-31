// secret-vault: the Secure Enclave store of secret (017, 018), see plan 017.
import AppKit
import CoreGraphics
import Foundation
import LocalAuthentication
import Security
import CryptoKit

#if SECRET_TEST
// Test build only: one account per test run, the state in the test directory, Touch ID from a file.
let testEnv = ProcessInfo.processInfo.environment
let account = "secret-cli-test." + (testEnv["SECRET_TEST_STORE"] ?? "default")
let stateDir = testEnv["SECRET_TEST_STATE"] ?? (NSTemporaryDirectory() + "secret-store-test")
#else
let account = "secret-cli"
let stateDir = NSHomeDirectory() + "/.local/state/secret"
#endif
let defaultGrace = 1800
let maxGrace = 3600
let idleSeconds = 30.0
let socketPath = stateDir + "/vault-agent.sock"
let lockPath = stateDir + "/vault-agent.lock"
#if SECRET_TEST
let vaultPath = stateDir + "/vault-" + (testEnv["SECRET_TEST_STORE"] ?? "default")
#else
let vaultPath = NSHomeDirectory() + "/.local/share/secret/vault"
#endif
let noDialog = !(ProcessInfo.processInfo.environment["SECRET_NO_DIALOG"] ?? "").isEmpty

let maxLogSize = 1_000_000

// A failed write must not stop the agent: FileHandle.write raises an exception that Swift cannot
// catch, so on a full disk every lease would be gone (052).
func eventLog(_ message: String) {
    let path = stateDir + "/agent.log"
    if let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int, size > maxLogSize {
        rename(path, path + ".1")
    }
    let stamp = ISO8601DateFormatter().string(from: Date())
    let line = Data("\(stamp) pid=\(getpid()) \(message)\n".utf8)
    if !FileManager.default.fileExists(atPath: path) {
        FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    guard let h = FileHandle(forWritingAtPath: path) else { return }
    _ = try? h.seekToEnd()
    try? h.write(contentsOf: line)
    try? h.close()
}

func valueTouch(_ what: String) {
    #if SECRET_TEST
    guard let log = testEnv["SECRET_TEST_VALUE_LOG"] else { return }
    if !FileManager.default.fileExists(atPath: log) { FileManager.default.createFile(atPath: log, contents: nil) }
    if let h = FileHandle(forWritingAtPath: log) { h.seekToEndOfFile(); h.write(Data("\(CommandLine.arguments.dropFirst().first ?? "-") \(what)\n".utf8)); h.closeFile() }
    #endif
}

func warn(_ line: String) { fputs(line + "\n", stderr) }

func fail(_ message: String, _ code: Int32 = 1) -> Never {
    warn("secret-vault: " + message)
    exit(code)
}

func usage() -> Never {
    fail("""
        usage: secret-vault list | has NAME | read REASON NAME... | write | attrs REASON NAME COMMENT EXPIRY
               delete NAME... | policy init [N] | policy show | policy grace N | lock | grace-status
               ping | kind | clip | status | repair | pq | pq-status
               lease REASON SECONDS NAME... | lease-status | lease-revoke
               yolo REASON | yolo-off | yolo-status
        """, 64)
}

// MARK: hex

func hex(_ data: Data) -> String { data.isEmpty ? "-" : data.map { String(format: "%02x", $0) }.joined() }
func hex(_ text: String) -> String { hex(Data(text.utf8)) }

// Digits only: UInt8("+f", radix: 16) is 15, so the text goes byte by byte.
func unhex(_ text: Substring) -> Data? {
    if text == "-" { return Data() }
    func digit(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x61...0x66: return c - 0x61 + 10
        case 0x41...0x46: return c - 0x41 + 10
        default: return nil
        }
    }
    let t = Array(text.utf8)
    guard t.count % 2 == 0 else { return nil }
    var bytes = [UInt8]()
    bytes.reserveCapacity(t.count / 2)
    for i in stride(from: 0, to: t.count, by: 2) {
        guard let a = digit(t[i]), let b = digit(t[i + 1]) else { return nil }
        bytes.append(a << 4 | b)
    }
    return Data(bytes)
}

func unhexText(_ text: Substring) -> String? { unhex(text).map { String(decoding: $0, as: UTF8.self) } }

// MARK: Touch ID

#if SECRET_TEST
// Test build only: the answer comes from a file. The release build has no such path.
func confirm(_ context: LAContext, _ reason: String) -> Bool {
    if let log = testEnv["SECRET_TEST_AUTH_LOG"] {
        if !FileManager.default.fileExists(atPath: log) { FileManager.default.createFile(atPath: log, contents: nil) }
        if let h = FileHandle(forWritingAtPath: log) { h.seekToEndOfFile(); h.write(Data((reason + "\n").utf8)); h.closeFile() }
    }
    guard let file = testEnv["SECRET_TEST_AUTH"], let answer = try? String(contentsOfFile: file, encoding: .utf8) else { return false }
    return answer.trimmingCharacters(in: .whitespacesAndNewlines) == "allow"
}
#endif

// MARK: agent socket

func makeAddress(_ path: String) -> sockaddr_un {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { fail("socket path too long: \(path)") }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        raw.copyBytes(from: bytes)
        raw[bytes.count] = 0
    }
    return addr
}

func connectAgent() -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var addr = makeAddress(socketPath)
    let r = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    if r != 0 { close(fd); return nil }
    return fd
}

func writeLine(_ fd: Int32, _ line: String) -> Bool {
    let data = Array((line + "\n").utf8)
    var sent = 0
    while sent < data.count {
        let n = data[sent...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        if n < 0 && errno == EINTR { continue }
        if n <= 0 { return false }
        sent += n
    }
    return true
}

let maxLine = 64 << 20

// One line: each side of the socket sends one line and then waits. With SECONDS, a peer that does
// not finish its line in this time gets nil.
func readLine(_ fd: Int32, seconds: TimeInterval? = nil) -> String? {
    let end = seconds.map { monotonic() + $0 }
    var data = [UInt8]()
    var chunk = [UInt8](repeating: 0, count: 65536)
    while data.count <= maxLine {
        if let end = end {
            let left = end - monotonic()
            guard left > 0 else { return nil }
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let r = poll(&p, 1, Int32(left * 1000) + 1)
            if r < 0 && errno == EINTR { continue }
            guard r > 0 else { return nil }
        }
        let n = read(fd, &chunk, chunk.count)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { return nil }
        if let k = chunk[0..<n].firstIndex(of: 0x0a) {
            data.append(contentsOf: chunk[0..<k])
            return String(decoding: data, as: UTF8.self)
        }
        data.append(contentsOf: chunk[0..<n])
    }
    return nil
}

// The process behind the socket is this helper, by its signature. Any program of the user can bind
// the socket path, so a value goes only to an agent that passes this check (052).
func agentIsOurs(_ fd: Int32) -> Bool {
    var token = audit_token_t()
    var size = socklen_t(MemoryLayout<audit_token_t>.size)
    guard getsockopt(fd, 0 /* SOL_LOCAL */, 6 /* LOCAL_PEERTOKEN */, &token, &size) == 0 else { return false }
    let attrs = [kSecGuestAttributeAudit: withUnsafeBytes(of: &token) { Data($0) }] as CFDictionary
    var me: SecCode?, meStatic: SecStaticCode?, requirement: SecRequirement?, peer: SecCode?
    guard SecCodeCopySelf([], &me) == errSecSuccess, let me = me,
          SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic = meStatic,
          SecCodeCopyDesignatedRequirement(meStatic, [], &requirement) == errSecSuccess, let requirement = requirement,
          SecCodeCopyGuestWithAttributes(nil, attrs, [], &peer) == errSecSuccess, let peer = peer else { return false }
    return SecCodeCheckValidity(peer, [], requirement) == errSecSuccess
}

func ensureStateDir() {
    try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
}

func agentEnvironment() -> [String] {
    ProcessInfo.processInfo.environment.filter { (name, _) in
        #if SECRET_TEST
        if name.hasPrefix("SECRET_TEST_") || name == "LLVM_PROFILE_FILE" { return true }
        #endif
        return ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"].contains(name)
    }.map { "\($0.key)=\($0.value)" }
}

// The agent runs in its own session: a shell that ends the command group does not stop it.
func spawnAgent() {
    guard let path = Bundle.main.executablePath else { fail("cannot find the helper path") }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    // the agent lives for hours: it gets no open files and no variables of the command that
    // started it, which can be a program with secrets in its environment (052)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    for fd: Int32 in 0...2 {
        posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", fd == 0 ? O_RDONLY : O_WRONLY, 0)
    }
    posix_spawn_file_actions_addchdir_np(&actions, "/")
    var pid: pid_t = 0
    let argv: [UnsafeMutablePointer<CChar>?] = [strdup(path), strdup("agent"), nil]
    let envp: [UnsafeMutablePointer<CChar>?] = agentEnvironment().map { strdup($0) } + [nil]
    let r = posix_spawn(&pid, path, &actions, &attr, argv, envp)
    argv.forEach { free($0) }
    envp.forEach { free($0) }
    posix_spawn_file_actions_destroy(&actions)
    posix_spawnattr_destroy(&attr)
    guard r == 0 else { fail("cannot start the agent: \(r)") }
}

// Send one request to the agent, start it when it is not running. Prints the error and exits
// with its code when the agent answers "err".
// An agent at the end of its grace can close a connection without an answer: then the request
// goes again, to a new agent. Read and attrs are safe to repeat.
func request(_ line: String) -> [Substring] {
    ensureStateDir()
    var answer: String?
    for _ in 0..<3 {
        var fd = connectAgent()
        if fd == nil {
            spawnAgent()
            for _ in 0..<150 {
                usleep(20_000)
                fd = connectAgent()
                if fd != nil { break }
            }
        }
        guard let f = fd else { fail("cannot connect to the agent") }
        if writeLine(f, line) { answer = readLine(f) }
        close(f)
        if answer != nil { break }
        usleep(50_000)
    }
    guard let answer = answer else { fail("no answer from the agent") }
    let fields = answer.split(separator: "\t", omittingEmptySubsequences: false)
    if fields.first == "err" {
        let code = fields.count > 1 ? Int32(fields[1]) ?? 1 : 1
        fail(fields.count > 2 ? String(fields[2]) : "agent error", code)
    }
    return Array(fields.dropFirst())
}

// MARK: agent

// Clocks: monotonic counts the sleep of the Mac, uptime does not. A gap between them is a sleep.
func monotonic() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1e9 }
func uptime() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

#if SECRET_TEST
let maxSession = TimeInterval(testEnv["SECRET_TEST_MAX_GRACE"].flatMap { Int($0) } ?? 8 * 3600)
let contextFresh = TimeInterval(testEnv["SECRET_TEST_CONTEXT_FRESH"].flatMap { Int($0) } ?? 480)
// The lease limit (026): 24 hours; the test build takes it from the environment.
let maxLease = TimeInterval(testEnv["SECRET_TEST_MAX_LEASE"].flatMap { Int($0) } ?? 24 * 3600)
// Test build only: the screen lock is a flag of the agent (test-lock, test-unlock).
var testScreenLocked = false
#else
// The lease limit (026): 24 hours.
let maxLease: TimeInterval = 24 * 3600
let maxSession: TimeInterval = 8 * 3600
// The keychain takes a confirmed context for about 10 minutes (research 010 R11).
let contextFresh: TimeInterval = 480
#endif

func screenLocked() -> Bool {
    #if SECRET_TEST
    return testScreenLocked
    #else
    guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
    return (d["CGSSessionScreenIsLocked"] as? Bool) ?? false
    #endif
}

// Grace is sliding (010): each served request moves the end to now + idle, but not past
// maxSession from the Touch ID. A locked screen, a sleep or `lock` ends it at once.
// The keychain takes a context for about 10 minutes only, so the agent keeps the values it read
// (R11). A value goes out of memory when its item has a new persistent reference.
// A lease (026): an explicit set of names, held for up to 24 hours. It keeps the values in memory
// and survives a locked screen and a sleep, which end only the grace. The end is on the monotonic
// clock, which counts the sleep of the Mac. A value goes out when its item has a new reference.
struct Lease { var ref: Data; var value: Data; var end: TimeInterval }

// YOLO (041): the owner's choice, all names with no term. One new Touch ID reads every value;
// then reads need no question, also with a locked screen and after a sleep. A write gives the
// new value to the agent (yolo-put). `yolo-off`, `lock`, a policy change and the end of the
// process end it.
final class Agent {
    var leases = [String: Lease]()
    var yolo = false
    var yoloValues = [String: (ref: Data, value: Data)]()
    var context: LAContext?
    var contextAt: TimeInterval = 0
    var cache = [String: (ref: Data, value: Data)]()
    var idle: TimeInterval = 0
    var confirmedAt: TimeInterval = 0
    var deadline: TimeInterval = 0
    var startedAt = monotonic()
    var lastMono = monotonic()
    var lastUptime = uptime()
    var listenFD: Int32 = -1
    var ownSocket: UInt64?
    var source: DispatchSourceRead?
    var timer: DispatchSourceTimer?

    // A confirmed context: the one in grace, or a new one after Touch ID.
    func authorized(_ reason: String, _ nodialog: Bool) -> Result<LAContext, AgentError> {
        if let c = context, monotonic() < deadline { return .success(c) }
        context?.invalidate()
        context = nil
        if nodialog { return .failure(AgentError(code: 5, message: "Touch ID confirmation needed, SECRET_NO_DIALOG is set")) }
        let c: LAContext
        switch confirmedContext(reason) {
        case .failure(let e): return .failure(e)
        case .success(let x): c = x
        }
        context = c
        idle = TimeInterval(grace(c))
        confirmedAt = monotonic()
        contextAt = confirmedAt
        deadline = confirmedAt + idle
        cache.removeAll()
        if idle > 0 { preload(c) }
        return .success(c)
    }

    func preload(_ c: LAContext) {
        if let (d, k, _) = try? readDoc() {
            for it in d.items {
                valueTouch("read " + it.n)
                if let v = try? unseal(it.v, it.n, k.se, k.kse, c) { cache[it.n] = (Data(it.r.utf8), v) }
            }
        }
        eventLog("preload: \(cache.count) values")
    }

    // The value of NAME: from memory, or from the keychain with a context that is still new.
    func value(_ name: String, _ reason: String, _ nodialog: Bool) -> Result<Data, AgentError> {
        let found: (VaultDoc, VaultKeys, VaultHeader)?
        do { found = try readDoc() } catch { return .failure(AgentError(code: 1, message: vaultMessage(error))) }
        guard let (_, k, _) = found, let item = found?.0.items.first(where: { $0.n == name }) else {
            return .failure(AgentError(code: 3, message: "not found: \(name)"))
        }
        let ref = Data(item.r.utf8)
        if let e = cache[name], e.ref == ref { return .success(e.value) }
        if monotonic() - contextAt > contextFresh {
            if nodialog { return .failure(AgentError(code: 5, message: "Touch ID confirmation needed, SECRET_NO_DIALOG is set")) }
            let c: LAContext
            switch confirmedContext(reason) {
            case .failure(let e): return .failure(e)
            case .success(let x): c = x
            }
            context?.invalidate()
            context = c
            contextAt = monotonic()
        }
        guard let c = context else { return .failure(AgentError(code: 1, message: "no context")) }
        do {
            valueTouch("read " + name)
            let v = try unseal(item.v, name, k.se, k.kse, c)
            cache[name] = (ref, v)
            return .success(v)
        } catch { return .failure(AgentError(code: 1, message: "cannot read \(name): \(error)")) }
    }

    func extend() {
        guard context != nil else { return }
        deadline = min(monotonic() + idle, confirmedAt + maxSession)
    }

    // Grace from the policy, read with the confirmed context. No policy, an item without
    // protection or a value over the limit: 0.
    func grace(_ c: LAContext) -> Int {
        guard let g = (try? keys())?.grace, g >= 0, g <= maxGrace else { return 0 }
        return g
    }

    func handle(_ line: String) -> (String, Bool) {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard let op = f.first else { return ("err\t64\tempty request", false) }
        switch op {
        case "lock":
            return ("ok", true)
        case "status":
            let now = monotonic()
            expireLeases()
            do { try verifyLeases(); try verifyYolo() } catch { return ("err\t1\t\(vaultMessage(error))", false) }
            let leaseEnd: Int = leases.isEmpty ? 0 : epoch(leases.values.map { $0.end }.min() ?? now)
            let l = (leases.isEmpty ? "" : "\tlease=\(leases.count):\(leaseEnd)") + (yolo ? "\tyolo=\(yoloValues.count)" : "")
            guard context != nil, now < deadline else { return ("ok\toff" + l, false) }
            return ("ok\tactive\t\(Int(deadline - now))\t\(Int(idle))\t\(Int(confirmedAt + maxSession - now))" + l, false)
        case "read" where f.count == 4:
            guard let reason = unhexText(f[2]) else { return ("err\t64\tbad request", false) }
            guard let names = parseNames(f[3]) else { return ("err\t64\tbad request", false) }
            let nodialog = f[1] == "1"
            // leased names first: same reference, not expired (R4)
            expireLeases()
            if !leases.isEmpty || yolo {
                do { try verifyLeases(); try verifyYolo() } catch { return ("err\t1\t\(vaultMessage(error))", false) }
            }
            var missing = [String]()
            for n in names where leases[n] == nil && yoloValues[n] == nil && !missing.contains(n) { missing.append(n) }
            // a locked screen: nobody sees a Touch ID window, so names outside the lease fail at once
            if !missing.isEmpty && screenLocked() { return ("err\t6\tnot leased: " + missing.joined(separator: ", "), false) }
            if !missing.isEmpty, case .failure(let e) = authorized(reason, nodialog) { return ("err\t\(e.code)\t\(e.message)", false) }
            var values = [String](), sources = [String]()
            for n in names {
                if let l = leases[n] {
                    values.append(hex(l.value)); sources.append("l")
                    continue
                }
                if let y = yoloValues[n] {
                    values.append(hex(y.value)); sources.append("y")
                    continue
                }
                switch value(n, reason, nodialog) {
                case .failure(let e): return ("err\t\(e.code)\t\(e.message)", false)
                case .success(let v): values.append(hex(v)); sources.append("g")
                }
            }
            if !missing.isEmpty { extend() }
            return ("ok\t" + values.joined(separator: ",") + "\t" + sources.joined(separator: ","), false)
        case "lease" where f.count == 5:
            return lease(nodialog: f[1] == "1", reasonHex: f[2], seconds: f[3], namesHex: f[4])
        case "lease-status":
            expireLeases()
            do { try verifyLeases() } catch { return ("err\t1\t\(vaultMessage(error))", false) }
            return ("ok\t" + leases.sorted { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }
                .map { (kv) -> String in let e: Int = epoch(kv.value.end); return "\(hex(kv.key)):\(e)" }.joined(separator: ","), false)
        case "revoke":
            leases.removeAll()
            return ("ok", false)
        case "yolo" where f.count == 3:
            return yoloOn(nodialog: f[1] == "1", reasonHex: f[2])
        case "yolo-off":
            let was = yolo
            yolo = false
            yoloValues.removeAll()
            if was { eventLog("yolo: off") }
            return ("ok", false)
        case "yolo-status":
            guard yolo else { return ("ok\toff", false) }
            do { try verifyYolo() } catch { return ("err\t1\t\(vaultMessage(error))", false) }
            return ("ok\ton\t\(yoloValues.count)", false)
        case "yolo-put" where f.count == 4:
            // a new value from a write of this user (041); kept only for the reference in the store file
            guard yolo else { return ("ok", false) }
            guard let n = unhexText(f[1]), !n.hasPrefix("__secret-cli."), let ref = unhex(f[2]), let v = unhex(f[3]) else { return ("err\t64\tbad request", false) }
            guard let item = (try? readDoc())?.0.items.first(where: { $0.n == n }), Data(item.r.utf8) == ref else { return ("ok", false) }
            yoloValues[n] = (ref, v)
            return ("ok", false)
        #if SECRET_TEST
        case "test-lock":
            testScreenLocked = true
            dropGrace()
            expireLeases()
            return ("ok", leases.isEmpty && !yolo)
        case "test-unlock":
            testScreenLocked = false
            return ("ok", false)
        case "test-sleep":
            dropGrace()
            expireLeases()
            return ("ok", leases.isEmpty && !yolo)
        #endif
        default:
            return ("err\t64\tunknown request", false)
        }
    }

    func parseNames(_ list: Substring) -> [String]? {
        var names = [String]()
        for h in list.split(separator: ",") {
            guard let n = unhexText(h), !n.hasPrefix("__secret-cli.") else { return nil }
            names.append(n)
        }
        return names
    }

    func epoch(_ end: TimeInterval) -> Int { Int(Date().timeIntervalSince1970 + (end - monotonic())) }

    func expireLeases() {
        let now = monotonic()
        leases = leases.filter { $0.value.end > now }
    }

    // A leased name leaves the lease when its item has another reference or is gone (R4).
    func verifyLeases() throws {
        guard !leases.isEmpty else { return }
        let refs = Dictionary((try readDoc()?.0.items ?? []).map { ($0.n, Data($0.r.utf8)) }, uniquingKeysWith: { $1 })
        leases = leases.filter { refs[$0.key] == $0.value.ref }
    }

    // A YOLO name leaves memory when its item has another reference or is gone.
    func verifyYolo() throws {
        guard !yoloValues.isEmpty else { return }
        let refs = Dictionary((try readDoc()?.0.items ?? []).map { ($0.n, Data($0.r.utf8)) }, uniquingKeysWith: { $1 })
        yoloValues = yoloValues.filter { refs[$0.key] == $0.value.ref }
    }

    // YOLO on (041): always a new Touch ID, grace does not stand in for it. All values are read now.
    func yoloOn(nodialog: Bool, reasonHex: Substring) -> (String, Bool) {
        guard let reason = unhexText(reasonHex) else { return ("err\t64\tbad request", false) }
        if screenLocked() { return ("err\t6\tyolo needs Touch ID: the screen is locked", false) }
        if nodialog { return ("err\t5\tTouch ID confirmation needed, SECRET_NO_DIALOG is set", false) }
        let c: LAContext
        switch confirmedContext(reason) {
        case .failure(let e): return ("err\t\(e.code)\t\(e.message)", false)
        case .success(let x): c = x
        }
        defer { c.invalidate() }
        var fresh = [String: (ref: Data, value: Data)]()
        do {
            if let (d, k, _) = try readDoc() {
                for it in d.items {
                    valueTouch("read " + it.n)
                    fresh[it.n] = (Data(it.r.utf8), try unseal(it.v, it.n, k.se, k.kse, c))
                }
            }
        } catch { return ("err\t1\tcannot read the secrets: \(error)", false) }
        yoloValues = fresh
        yolo = true
        eventLog("yolo: on, \(fresh.count) values")
        return ("ok\t\(fresh.count)", false)
    }

    // A new lease (026): always a new Touch ID, grace does not stand in for it. The values are
    // read now, with the new context, and kept in memory until the end.
    func lease(nodialog: Bool, reasonHex: Substring, seconds: Substring, namesHex: Substring) -> (String, Bool) {
        guard let reason = unhexText(reasonHex), let names = parseNames(namesHex), !names.isEmpty else { return ("err\t64\tbad request", false) }
        guard let secs = Int(seconds), secs >= 1, TimeInterval(secs) <= 24 * 3600 else { return ("err\t64\tlease: --for must be 1m..24h", false) }
        if screenLocked() { return ("err\t6\tlease needs Touch ID: the screen is locked", false) }
        if nodialog { return ("err\t5\tTouch ID confirmation needed, SECRET_NO_DIALOG is set", false) }
        do {
            let before = try readDoc()
            for n in names where before?.0.items.contains(where: { $0.n == n }) != true { return ("err\t3\tnot found: \(n)", false) }
        } catch { return ("err\t1\t\(vaultMessage(error))", false) }
        let c: LAContext
        switch confirmedContext(reason) {
        case .failure(let e): return ("err\t\(e.code)\t\(e.message)", false)
        case .success(let x): c = x
        }
        defer { c.invalidate() }
        let end = monotonic() + min(TimeInterval(secs), maxLease)
        var fresh = [String: Lease]()
        do {
            guard let (d, k, _) = try readDoc() else { return ("err\t3\tthe store is empty", false) }
            for n in names {
                guard let item = d.items.first(where: { $0.n == n }) else { return ("err\t3\tnot found: \(n)", false) }
                valueTouch("read " + n)
                fresh[n] = Lease(ref: Data(item.r.utf8), value: try unseal(item.v, n, k.se, k.kse, c), end: end)
            }
        } catch { return ("err\t1\tcannot read the secrets: \(error)", false) }
        expireLeases()
        for (n, l) in fresh {
            // a name that is leased already keeps the later end
            var x = l
            if let old = leases[n], old.end > x.end { x.end = old.end }
            leases[n] = x
        }
        eventLog("lease: \(names.count) names, \(Int(end - monotonic()))s")
        let endEpoch: Int = epoch(end)
        return ("ok\t\(endEpoch)", false)
    }

    // The grace ends, the leases stay: a locked screen, a sleep, the end of the idle time.
    func dropGrace() {
        context?.invalidate()
        context = nil
        cache.removeAll()
        startedAt = monotonic()
    }

    // The agent goes on only for a lease.
    func endGrace() {
        dropGrace()
        expireLeases()
        if leases.isEmpty && !yolo { stop() }
    }

    // End of grace: the deadline passed, the Mac slept, or the screen is locked. Without a
    // context and without a lease the agent ends after idleSeconds.
    func check() {
        let mono = monotonic(), up = uptime()
        let slept = (mono - lastMono) - (up - lastUptime) > 2
        lastMono = mono
        lastUptime = up
        expireLeases()
        // no command reaches an agent without its socket, so `lock` could not end it
        if socketFile() != ownSocket { eventLog("the socket is gone: the agent ends"); stop() }
        // nothing to end without a grace context: the agent then ends after idleSeconds (or lives on for a lease)
        if (slept || screenLocked()) && context != nil { endGrace() }
        if context != nil {
            if mono >= deadline { endGrace() }
        } else if leases.isEmpty && !yolo && mono - startedAt >= idleSeconds {
            stop()
        }
    }

    func serve() {
        let client = accept(listenFD, nil, nil)
        guard client >= 0 else { return }
        defer { close(client) }
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { return }
        guard let line = readLine(client, seconds: 2) else { return }
        check()  // a request right after a wake or a lock gets no old grace
        let (answer, exitNow) = handle(line)
        _ = writeLine(client, answer)
        if exitNow { close(client); stop() }
        if context == nil { startedAt = monotonic() }
    }

    // The inode of the socket path, nil when there is no file.
    func socketFile() -> UInt64? {
        var st = stat()
        return lstat(socketPath, &st) == 0 ? UInt64(st.st_ino) : nil
    }

    func run() -> Never {
        ensureStateDir()
        let lockFD = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(0) }  // another agent runs
        unlink(socketPath)
        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = makeAddress(socketPath)
        let old = umask(0o077)
        let b = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        umask(old)
        guard listenFD >= 0, b == 0, listen(listenFD, 16) == 0 else { exit(1) }
        ownSocket = socketFile()
        let src = DispatchSource.makeReadSource(fileDescriptor: listenFD, queue: .main)
        src.setEventHandler { [unowned self] in self.serve() }
        src.resume()
        source = src
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [unowned self] in self.check() }
        t.resume()
        timer = t
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [unowned self] _ in self.endGrace() }
        RunLoop.main.run()
        stop()
    }

    func stop() -> Never {
        if socketFile() == ownSocket { unlink(socketPath) }  // first: new clients start a new agent
        cache.removeAll()
        leases.removeAll()
        yoloValues.removeAll()
        context?.invalidate()
        close(listenFD)
        exit(0)
    }
}

struct AgentError: Error { let code: Int32; let message: String }

// An agent holds this lock for its whole life.
func agentRuns() -> Bool {
    let fd = open(lockPath, O_RDWR)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    return flock(fd, LOCK_EX | LOCK_NB) != 0
}

// lock, revoke, yolo-off: the values must be out of memory when the command ends. Without a socket
// the agent ends by itself in about a second; an agent that stays is an error, not a success (052).
func endInAgent(_ line: String) {
    for _ in 0..<60 {
        if let fd = connectAgent() {
            defer { close(fd) }
            // no answer: the agent ended, or it waits for Touch ID and takes the line after it
            if writeLine(fd, line), let a = readLine(fd), a.hasPrefix("ok") { return }
        }
        if !agentRuns() { return }
        usleep(50_000)
    }
    fail("the agent runs, but it does not answer: \(line) is not done")
}

func stopAgent() { endInAgent("lock") }

// MARK: vault (017)

// Values are sealed to a Secure Enclave key with .userPresence, the payload to the file key. The
// file key and the grace live in a login keychain item that only this helper reads silently; any
// other program can overwrite it, so a read that would ask is refused (keyChanged). The header
// keeps the file key sealed to the Secure Enclave key for `repair` (plan 017).

let vaultMagic = Data("SCV2".utf8)
let checkText = Data("secret-cli check".utf8)
let checkName = "__check"
let fileKeyName = "__file-key"
let keyService = "secret-cli.vault"

struct VaultItem: Codable {
    var n: String    // name
    var c: String    // comment
    var x: String    // expiry, YYYY-MM-DD or ""
    var v: Data      // ECIES of the value
    var r: String    // version mark, new on each write of the value
}

struct VaultDoc: Codable {
    var check: Data  // ECIES of checkText: one Secure Enclave operation is the Touch ID question
    var items: [VaultItem]
}

// The file header, readable without keys; the payload authenticates it.
struct VaultHeader: Codable {
    var pub: Data    // x963 public key of the Secure Enclave key
    var se: Data     // the wrapped Secure Enclave key (raw software key in the test build)
    var wm: Data     // ECIES of the file key, for repair
    var kpub: Data?  // ML-KEM-768 public key (033); nil: a store without post-quantum keys
    var kse: Data?   // the wrapped Secure Enclave ML-KEM key (the seed in the test build)
}

// The keychain item.
struct VaultKeys: Codable {
    var m: Data      // the file key
    var pub: Data
    var se: Data
    var grace: Int?
    var kpub: Data?
    var kse: Data?
    var fileKey: SymmetricKey { SymmetricKey(data: m) }
}

enum VaultError: Error { case damaged(String), unreadable(Int32), missingKey, keyChanged, keychain(OSStatus), noPresence, noPQ }

func vaultMessage(_ e: Error) -> String {
    switch e {
    case VaultError.damaged(let s): return "the store file is damaged or not ours: \(s)"
    case VaultError.unreadable(let e): return "cannot read the store file: \(String(cString: strerror(e)))"
    case VaultError.missingKey: return "the key item of the store is missing: secret touchid repair rebuilds it (Touch ID)"
    case VaultError.keyChanged: return "another program changed the key item of the store, or the helper lost its signature: secret touchid repair rebuilds it (Touch ID)"
    case VaultError.keychain(let r): return "cannot use the key item of the store: \(r)"
    case VaultError.noPresence: return "the Secure Enclave key of the store works without Touch ID: it is not ours"
    case VaultError.noPQ: return "this helper cannot open post-quantum values: rebuild it on macOS 26 or later (./install.sh)"
    default: return "\(e)"
    }
}

#if SECRET_TEST
let keyFile = stateDir + "/vault-" + (testEnv["SECRET_TEST_STORE"] ?? "default") + ".key"

func storedKeys() throws -> Data? { FileManager.default.contents(atPath: keyFile) }

func saveKeys(_ d: Data, new: Bool) throws {
    unlink(keyFile)
    guard FileManager.default.createFile(atPath: keyFile, contents: d, attributes: [.posixPermissions: 0o600]) else {
        throw VaultError.keychain(errSecIO)
    }
}

func newPrivateKey() throws -> (pub: Data, se: Data) {
    let k = P256.KeyAgreement.PrivateKey()
    return (k.publicKey.x963Representation, k.rawRepresentation)
}

func publicKey(_ se: Data) throws -> Data {
    try P256.KeyAgreement.PrivateKey(rawRepresentation: se).publicKey.x963Representation
}

func kemPublicKey(_ kse: Data) throws -> Data {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        return try MLKEM768.PrivateKey(seedRepresentation: kse, publicKey: nil).publicKey.rawRepresentation
    }
    #endif
    throw VaultError.noPQ
}

func sharedSecret(_ se: Data, _ eph: P256.KeyAgreement.PublicKey, _ ctx: LAContext?) throws -> SharedSecret {
    try P256.KeyAgreement.PrivateKey(rawRepresentation: se).sharedSecretFromKeyAgreement(with: eph)
}

// A software ML-KEM key; SECRET_TEST_NO_PQ=1 makes a store without it, to test the upgrade.
func pqWanted() -> Bool { testEnv["SECRET_TEST_NO_PQ"] != "1" && pqSupported() }

func newKemKey() throws -> (pub: Data, se: Data) {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        let k = try MLKEM768.PrivateKey()
        return (k.publicKey.rawRepresentation, k.seedRepresentation)
    }
    #endif
    throw VaultError.noPQ
}

func kemShared(_ kse: Data, _ ct: Data, _ ctx: LAContext?) throws -> SymmetricKey {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        return try MLKEM768.PrivateKey(seedRepresentation: kse, publicKey: nil).decapsulate(ct)
    }
    #endif
    throw VaultError.noPQ
}
#else
func keyQuery(_ extra: [String: Any] = [:]) -> CFDictionary {
    // no kSecUseDataProtectionKeychain: the item lives in the login keychain, its ACL names the helper
    let q: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: keyService,
        kSecAttrAccount as String: account,
    ]
    return q.merging(extra) { $1 } as CFDictionary
}

// Silent only: a question here means that the ACL no longer names this helper.
func storedKeys() throws -> Data? {
    var out: CFTypeRef?
    let r = SecItemCopyMatching(keyQuery([
        kSecReturnData as String: true,
        kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
    ]), &out)
    if r == errSecItemNotFound { return nil }
    if r == errSecUserCanceled || r == errSecInteractionNotAllowed || r == errSecAuthFailed { throw VaultError.keyChanged }
    guard r == errSecSuccess, let d = out as? Data else { throw VaultError.keychain(r) }
    return d
}

// New data keeps the ACL of the item. A new item replaces a changed one: the owner can delete it.
func saveKeys(_ d: Data, new: Bool) throws {
    if !new {
        let r = SecItemUpdate(keyQuery([kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail]),
                              [kSecValueData as String: d] as CFDictionary)
        guard r == errSecSuccess else { throw VaultError.keychain(r) }
        return
    }
    let del = SecItemDelete(keyQuery())
    guard del == errSecSuccess || del == errSecItemNotFound else { throw VaultError.keychain(del) }
    let r = SecItemAdd(keyQuery([
        kSecValueData as String: d,
        kSecAttrLabel as String: "secret-cli store key",
        kSecAttrDescription as String: "secret-cli",
    ]), nil)
    guard r == errSecSuccess else { throw VaultError.keychain(r) }
}

func newPrivateKey() throws -> (pub: Data, se: Data) {
    var error: Unmanaged<CFError>?
    guard let ac = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                   [.privateKeyUsage, .userPresence], &error) else {
        throw VaultError.keychain(errSecParam)
    }
    let k = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: ac)
    return (k.publicKey.x963Representation, k.dataRepresentation)
}

// The public half needs no Touch ID.
func publicKey(_ se: Data) throws -> Data {
    try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: se).publicKey.x963Representation
}

func kemPublicKey(_ kse: Data) throws -> Data {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        return try SecureEnclave.MLKEM768.PrivateKey(dataRepresentation: kse).publicKey.rawRepresentation
    }
    #endif
    throw VaultError.noPQ
}

func sharedSecret(_ se: Data, _ eph: P256.KeyAgreement.PublicKey, _ ctx: LAContext?) throws -> SharedSecret {
    try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: se, authenticationContext: ctx)
        .sharedSecretFromKeyAgreement(with: eph)
}

func pqWanted() -> Bool { pqSupported() }

// The ML-KEM-768 key in the Secure Enclave, with .userPresence as the P-256 key (033).
func newKemKey() throws -> (pub: Data, se: Data) {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        var error: Unmanaged<CFError>?
        guard let ac = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                       [.privateKeyUsage, .userPresence], &error) else {
            throw VaultError.keychain(errSecParam)
        }
        let k = try SecureEnclave.MLKEM768.PrivateKey(accessControl: ac)
        return (k.publicKey.rawRepresentation, k.dataRepresentation)
    }
    #endif
    throw VaultError.noPQ
}

func kemShared(_ kse: Data, _ ct: Data, _ ctx: LAContext?) throws -> SymmetricKey {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        return try SecureEnclave.MLKEM768.PrivateKey(dataRepresentation: kse, authenticationContext: ctx).decapsulate(ct)
    }
    #endif
    throw VaultError.noPQ
}
#endif

// ML-KEM-768 needs the macOS 26 SDK (Swift 6.2) to build and macOS 26 to run (033).
func pqSupported() -> Bool {
    #if compiler(>=6.2)
    if #available(macOS 26, *) { return true }
    #endif
    return false
}

func kemEncapsulate(_ kpub: Data) throws -> (shared: SymmetricKey, ct: Data) {
    #if compiler(>=6.2)
    if #available(macOS 26, *) {
        let r = try MLKEM768.PublicKey(rawRepresentation: kpub).encapsulate()
        return (r.sharedSecret, r.encapsulated)
    }
    #endif
    throw VaultError.noPQ
}

func vaultKey(_ secret: SharedSecret, _ eph: P256.KeyAgreement.PublicKey, _ name: String) -> SymmetricKey {
    secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: eph.x963Representation,
                                   sharedInfo: Data(("secret-cli vault v1|" + name).utf8), outputByteCount: 32)
}

let kemCTLength = 1088  // ML-KEM-768 ciphertext
let v2Mark: UInt8 = 2   // a v1 value starts with 0x04, the first byte of the x963 key

// Both shared secrets go into one HKDF: the value needs the P-256 and the ML-KEM key (033).
func hybridKey(_ ecdh: SharedSecret, _ kem: SymmetricKey, _ eph: P256.KeyAgreement.PublicKey, _ ct: Data,
               _ name: String) -> SymmetricKey {
    let ikm = ecdh.withUnsafeBytes { Data($0) } + kem.withUnsafeBytes { Data($0) }
    return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm), salt: eph.x963Representation + ct,
                                  info: Data(("secret-cli vault v2|" + name).utf8), outputByteCount: 32)
}

// v1, ECIES: an ephemeral key, ECDH with the Secure Enclave public key, HKDF bound to the name.
// v2 with KPUB: 0x02, the ML-KEM-768 ciphertext, the ephemeral key, AES-GCM under hybridKey.
func seal(_ plain: Data, _ name: String, _ pub: Data, _ kpub: Data?) throws -> Data {
    let eph = P256.KeyAgreement.PrivateKey()
    let s = try eph.sharedSecretFromKeyAgreement(with: try P256.KeyAgreement.PublicKey(x963Representation: pub))
    guard let kpub = kpub else {
        guard let box = try AES.GCM.seal(plain, using: vaultKey(s, eph.publicKey, name)).combined else { throw VaultError.damaged("seal") }
        return eph.publicKey.x963Representation + box
    }
    let (kem, ct) = try kemEncapsulate(kpub)
    guard ct.count == kemCTLength,
          let box = try AES.GCM.seal(plain, using: hybridKey(s, kem, eph.publicKey, ct, name)).combined else {
        throw VaultError.damaged("seal")
    }
    return Data([v2Mark]) + ct + eph.publicKey.x963Representation + box
}

func isV2(_ blob: Data) -> Bool { blob.first == v2Mark }

// The ephemeral key and, for v2, the ML-KEM ciphertext; then the sealed box.
func parts(_ blob: Data, _ name: String) throws -> (eph: P256.KeyAgreement.PublicKey, ct: Data?, box: Data) {
    let b = Data(blob)
    if isV2(b) {
        let e = 1 + kemCTLength
        guard b.count > e + 65 + 28 else { throw VaultError.damaged(name) }
        return (try P256.KeyAgreement.PublicKey(x963Representation: b.subdata(in: e..<(e + 65))),
                b.subdata(in: 1..<e), b.subdata(in: (e + 65)..<b.count))
    }
    guard b.count > 65 + 28 else { throw VaultError.damaged(name) }
    return (try P256.KeyAgreement.PublicKey(x963Representation: b.subdata(in: 0..<65)), nil, b.subdata(in: 65..<b.count))
}

// Needs a context that passed .userPresence, else the system asks for Touch ID here.
func unseal(_ blob: Data, _ name: String, _ se: Data, _ kse: Data?, _ ctx: LAContext?) throws -> Data {
    let (eph, ct, box) = try parts(blob, name)
    guard let ct = ct else {
        let s = try sharedSecret(se, eph, ctx)
        return try AES.GCM.open(AES.GCM.SealedBox(combined: box), using: vaultKey(s, eph, name))
    }
    guard pqSupported() else { throw VaultError.noPQ }
    guard let kse = kse else { throw VaultError.damaged("a post-quantum value, but no ML-KEM key: \(name)") }
    let s = try sharedSecret(se, eph, ctx)
    let kem = try kemShared(kse, ct, ctx)
    return try AES.GCM.open(AES.GCM.SealedBox(combined: box), using: hybridKey(s, kem, eph, ct, name))
}

// A key that works with a context that cannot ask has no .userPresence: this helper did not make it.
// Only "interaction required" passes; any other result fails closed. Both keys of a v2 value.
func requirePresence(_ sealed: Data, _ name: String, _ se: Data, _ kse: Data?) throws {
    #if !SECRET_TEST
    let c = LAContext()
    c.interactionNotAllowed = true
    let (eph, ct, _) = try parts(sealed, name)
    try presenceNeeded { _ = try sharedSecret(se, eph, c) }
    if let ct = ct {
        guard pqSupported() else { throw VaultError.noPQ }
        guard let kse = kse else { throw VaultError.damaged("a post-quantum value, but no ML-KEM key: \(name)") }
        try presenceNeeded { _ = try kemShared(kse, ct, c) }
    }
    #endif
}

// The public keys that seal new values belong to the private keys of the store. Else values could
// go to the key of another program, although the Secure Enclave key itself is right (052).
func requireOwnPublicKeys(_ pub: Data, _ se: Data, _ kpub: Data?, _ kse: Data?) throws {
    guard try publicKey(se) == pub, try kse.map(kemPublicKey) == kpub else {
        throw VaultError.damaged("the public key is not the one of the Secure Enclave key")
    }
}

func presenceNeeded(_ op: () throws -> Void) throws {
    do {
        try op()
    } catch let e as NSError where e.domain == LAErrorDomain && e.code == LAError.notInteractive.rawValue {
        return
    } catch {
        throw VaultError.damaged("cannot check the Secure Enclave key: \(error)")
    }
    throw VaultError.noPresence
}

var loadedKeys: VaultKeys?

// Without a file a changed key item protects nothing: a new one replaces it.
func keysWithoutFile() throws -> VaultKeys? {
    do { return try keys() } catch VaultError.keyChanged { return nil }
}

func keys() throws -> VaultKeys? {
    if let k = loadedKeys { return k }
    guard let d = try storedKeys() else { return nil }
    do { loadedKeys = try JSONDecoder().decode(VaultKeys.self, from: d) } catch { throw VaultError.keyChanged }
    return loadedKeys
}

func storeKeys(_ k: VaultKeys, new: Bool) throws {
    try saveKeys(try JSONEncoder().encode(k), new: new)
    loadedKeys = k
}

// File: magic, header length (4 bytes, big endian), header JSON, sealed payload. The payload is
// sealed with the file key and authenticates the magic and the header.
func splitFile(_ blob: Data) throws -> (VaultHeader, Data, Data) {
    guard blob.count > 8, blob.prefix(4) == vaultMagic else { throw VaultError.damaged("no mark") }
    let b = [UInt8](blob)
    let n = Int(b[4]) << 24 | Int(b[5]) << 16 | Int(b[6]) << 8 | Int(b[7])
    guard n > 0, 8 + n < b.count else { throw VaultError.damaged("bad header") }
    let headerBytes = Data(b[8..<(8 + n)])
    guard let h = try? JSONDecoder().decode(VaultHeader.self, from: headerBytes) else { throw VaultError.damaged("bad header") }
    return (h, Data(b[0..<(8 + n)]), Data(b[(8 + n)...]))
}

func joinFile(_ h: VaultHeader, _ d: VaultDoc, _ fileKey: SymmetricKey) throws -> Data {
    let hb = try JSONEncoder().encode(h)
    let n = UInt32(hb.count)
    let aad = vaultMagic + Data([UInt8(n >> 24 & 0xff), UInt8(n >> 16 & 0xff), UInt8(n >> 8 & 0xff), UInt8(n & 0xff)]) + hb
    guard let box = try AES.GCM.seal(try JSONEncoder().encode(d), using: fileKey, authenticating: aad).combined else {
        throw VaultError.damaged("seal")
    }
    return aad + box
}

func openPayload(_ sealed: Data, _ aad: Data, _ fileKey: SymmetricKey) throws -> VaultDoc {
    let json: Data
    do {
        json = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: fileKey, authenticating: aad)
    } catch { throw VaultError.damaged("the file key does not open it") }
    do { return try JSONDecoder().decode(VaultDoc.self, from: json) } catch { throw VaultError.damaged("bad content") }
}

// The bytes of the store file, nil only when there is no file. A file that cannot be read is an
// error: a write would replace it with a new store (052).
func readVaultFile() throws -> Data? {
    let fd = open(vaultPath, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else {
        if errno == ENOENT { return nil }
        throw VaultError.unreadable(errno)
    }
    defer { close(fd) }
    var data = Data()
    var chunk = [UInt8](repeating: 0, count: 1 << 16)
    while true {
        let n = read(fd, &chunk, chunk.count)
        if n < 0 && errno == EINTR { continue }
        guard n >= 0 else { throw VaultError.unreadable(errno) }
        if n == 0 { return data }
        data.append(contentsOf: chunk[0..<n])
    }
}

// The store, or nil when there is no file yet.
func readDoc() throws -> (VaultDoc, VaultKeys, VaultHeader)? {
    guard let blob = try readVaultFile() else { return nil }
    guard var k = try keys() else { throw VaultError.missingKey }
    let (h, aad, sealed) = try splitFile(blob)
    guard h.pub == k.pub, h.se == k.se else { throw VaultError.damaged("another key") }
    if h.kpub != k.kpub || h.kse != k.kse {
        // touchid pq writes the file first, then the key item; an agent keeps an old copy of the
        // item. The file key authenticates the header, so its ML-KEM key is ours.
        guard k.kpub == nil, k.kse == nil, h.kpub != nil, h.kse != nil else { throw VaultError.damaged("another ML-KEM key (an older copy of the file? secret touchid repair opens it)") }
        k.kpub = h.kpub
        k.kse = h.kse
    }
    return (try openPayload(sealed, aad, k.fileKey), k, h)
}

func doc() -> (VaultDoc, VaultKeys, VaultHeader)? {
    do { return try readDoc() } catch { fail(vaultMessage(error)) }
}

// The grace of the store; nil: no policy yet.
func vaultGrace() -> Int? {
    do {
        return FileManager.default.fileExists(atPath: vaultPath) ? try keys()?.grace : try keysWithoutFile()?.grace
    } catch { fail(vaultMessage(error)) }
}

func ensureVaultDir() {
    try? FileManager.default.createDirectory(atPath: (vaultPath as NSString).deletingLastPathComponent,
                                             withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
}

func withStoreLock(_ body: () -> Void) {
    ensureVaultDir()
    let fd = open(vaultPath + ".lock", O_CREAT | O_RDWR, 0o600)
    guard fd >= 0, flock(fd, LOCK_EX) == 0 else { fail("cannot lock the store") }
    defer { flock(fd, LOCK_UN); close(fd) }
    body()
}

func writeFile(_ data: Data) {
    let tmp = vaultPath + ".new"
    unlink(tmp)
    let fd = open(tmp, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
    guard fd >= 0 else { fail("cannot write \(tmp): \(String(cString: strerror(errno)))") }
    let bytes = [UInt8](data)
    var sent = 0
    while sent < bytes.count {
        let n = bytes[sent...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { let e = errno; unlink(tmp); fail("cannot write \(tmp): \(String(cString: strerror(e)))") }
        sent += n
    }
    // on the disk before the rename: a power loss must not leave a short store. Some file systems
    // have no F_FULLFSYNC, there fsync is the best there is.
    guard fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0 else { unlink(tmp); fail("cannot sync \(tmp)") }
    close(fd)
    if FileManager.default.fileExists(atPath: vaultPath) {
        unlink(vaultPath + ".prev")
        guard link(vaultPath, vaultPath + ".prev") == 0 else { fail("cannot keep the old store file") }
    }
    guard rename(tmp, vaultPath) == 0 else { fail("cannot replace the store file") }
}

// Change the store under a lock; the old file stays as .prev. Only a store without a file gets
// new keys: a file without its keys is an error, never a reason for keys that cannot open it.
func mutate(_ change: (inout VaultDoc, VaultKeys) throws -> Void) {
    withStoreLock {
        do {
            var d: VaultDoc
            let k: VaultKeys
            let h: VaultHeader
            if let (od, ok, oh) = try readDoc() {
                d = od; k = ok; h = oh
            } else if let ok = try keysWithoutFile() {
                // no file, but keys: keep them, an old .prev still opens
                k = ok
                h = VaultHeader(pub: k.pub, se: k.se, wm: try seal(k.m, fileKeyName, k.pub, k.kpub), kpub: k.kpub, kse: k.kse)
                d = VaultDoc(check: try seal(checkText, checkName, k.pub, k.kpub), items: [])
            } else {
                let (pub, se) = try newPrivateKey()
                let kem = pqWanted() ? try newKemKey() : nil
                let m = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
                k = VaultKeys(m: m, pub: pub, se: se, grace: nil, kpub: kem?.pub, kse: kem?.se)
                try storeKeys(k, new: true)
                h = VaultHeader(pub: pub, se: se, wm: try seal(m, fileKeyName, pub, k.kpub), kpub: k.kpub, kse: k.kse)
                d = VaultDoc(check: try seal(checkText, checkName, pub, k.kpub), items: [])
            }
            try change(&d, k)
            writeFile(try joinFile(h, d, k.fileKey))
        } catch let e as AgentError {
            fail(e.message, e.code)
        } catch {
            fail(vaultMessage(error))
        }
    }
}

// The grace in the key item: an old copy of the file cannot bring an old grace.
func setGrace(_ g: Int) {
    withStoreLock {
        do {
            guard var k = try keys() else { throw VaultError.missingKey }
            k.grace = g
            try storeKeys(k, new: false)
        } catch { fail(vaultMessage(error)) }
    }
}

// A context that passed .userPresence: the Secure Enclave opens the check value and asks for Touch
// ID, Apple Watch or the Mac password with REASON. The test build asks the answer file first.
func confirmedContext(_ reason: String) -> Result<LAContext, AgentError> {
    let c = LAContext()
    c.localizedReason = reason
    #if SECRET_TEST
    guard confirm(c, reason) else { return .failure(AgentError(code: 5, message: "not confirmed")) }
    #endif
    let found: (VaultDoc, VaultKeys, VaultHeader)?
    do { found = try readDoc() } catch { return .failure(AgentError(code: 1, message: vaultMessage(error))) }
    guard let (d, k, _) = found else { return .failure(AgentError(code: 3, message: "the store is empty")) }
    do {
        try requirePresence(d.check, checkName, k.se, k.kse)
        try requireOwnPublicKeys(k.pub, k.se, k.kpub, k.kse)
    } catch { return .failure(AgentError(code: 1, message: vaultMessage(error))) }
    let t0 = Date()
    eventLog("touch id asked: \(reason)")
    do {
        guard try unseal(d.check, checkName, k.se, k.kse, c) == checkText else {
            return .failure(AgentError(code: 1, message: "the check value of the store is wrong"))
        }
    } catch {
        eventLog(String(format: "touch id refused after %.1fs: %@", Date().timeIntervalSince(t0), "\(error)"))
        return .failure(AgentError(code: 5, message: "not confirmed"))
    }
    eventLog(String(format: "touch id confirmed after %.1fs", Date().timeIntervalSince(t0)))
    c.interactionNotAllowed = true
    return .success(c)
}

// A new key item from the file header after Touch ID. The payload must open with the file key
// from the header, so the header and the payload are one file.
func repair() {
    withStoreLock {
        do {
            guard let blob = try readVaultFile() else { fail("no store file: nothing to repair", 3) }
            // a key item that still opens keeps the grace that the owner chose
            let grace = ((try? keys())?.grace).flatMap { (0...maxGrace).contains($0) ? $0 : nil } ?? defaultGrace
            let (h, aad, sealed) = try splitFile(blob)
            try requirePresence(h.wm, fileKeyName, h.se, h.kse)
            try requireOwnPublicKeys(h.pub, h.se, h.kpub, h.kse)
            let c = LAContext()
            c.localizedReason = "repair the secret store"
            #if SECRET_TEST
            guard confirm(c, "repair the secret store") else { fail("not confirmed", 5) }
            #endif
            guard let m = try? unseal(h.wm, fileKeyName, h.se, h.kse, c) else { fail("not confirmed", 5) }
            let d = try openPayload(sealed, aad, SymmetricKey(data: m))
            try storeKeys(VaultKeys(m: m, pub: h.pub, se: h.se, grace: grace, kpub: h.kpub, kse: h.kse), new: true)
            print("repair: a new key item, \(d.items.count) secrets, grace \(grace)s")
        } catch { fail(vaultMessage(error)) }
    }
}

// Add the ML-KEM-768 key and seal every v1 value again (033). One Touch ID; nothing changes
// before it. The version marks stay, so the grace cache and the leases stay valid. The file goes
// first, then the key item: readDoc takes the ML-KEM key from the header in between.
func upgradePQ() {
    guard pqSupported() else { fail("post-quantum keys need macOS 26 or later and a helper built there (./install.sh)", 2) }
    withStoreLock {
        do {
            guard let found = try readDoc() else { fail("the store is empty", 3) }
            var (d, k, h) = found
            let old = d.items.filter { !isV2($0.v) }.count
            if k.kpub != nil, old == 0, isV2(d.check), isV2(h.wm) {
                print("touchid pq: all \(d.items.count) values are post-quantum")
                return
            }
            let c: LAContext
            switch confirmedContext("protect the secret store against quantum computers") {
            case .failure(let e): fail(e.message, e.code)
            case .success(let x): c = x
            }
            defer { c.invalidate() }
            var plain = [Int: Data]()
            for (i, it) in d.items.enumerated() where !isV2(it.v) {
                valueTouch("read " + it.n)
                plain[i] = try unseal(it.v, it.n, k.se, k.kse, c)
            }
            let m = isV2(h.wm) ? nil : try unseal(h.wm, fileKeyName, h.se, h.kse, c)
            if k.kpub == nil {
                let kem = try newKemKey()
                k.kpub = kem.pub; k.kse = kem.se
                h.kpub = kem.pub; h.kse = kem.se
            }
            for (i, v) in plain { d.items[i].v = try seal(v, d.items[i].n, k.pub, k.kpub) }
            if !isV2(d.check) { d.check = try seal(checkText, checkName, k.pub, k.kpub) }
            if let m = m { h.wm = try seal(m, fileKeyName, k.pub, k.kpub) }
            // 036: open each new value with the same context before the write. A key that seals
            // but does not open must not leave values that nobody can read: the file stays as it was.
            for (i, v) in plain where try unseal(d.items[i].v, d.items[i].n, k.se, k.kse, c) != v {
                throw VaultError.damaged("touchid pq: \(d.items[i].n) does not open after sealing, nothing changed")
            }
            guard try unseal(d.check, checkName, k.se, k.kse, c) == checkText,
                  try m.map({ try unseal(h.wm, fileKeyName, k.se, k.kse, c) == $0 }) ?? true else {
                throw VaultError.damaged("touchid pq: the check value does not open after sealing, nothing changed")
            }
            writeFile(try joinFile(h, d, k.fileKey))
            try storeKeys(k, new: false)
            unlink(vaultPath + ".prev")  // it has every value under the old key only
            eventLog("touchid pq: \(plain.count) values sealed again")
            print("touchid pq: \(plain.count) values sealed again, all \(d.items.count) values are post-quantum")
        } catch let e as AgentError {
            fail(e.message, e.code)
        } catch {
            fail(vaultMessage(error))
        }
    }
}

// on, off, partial DONE TOTAL or unsupported; no Touch ID.
func pqStatus() -> String {
    guard pqSupported() else { return "unsupported" }
    guard let (d, k, h) = doc() else { return pqWanted() ? "on" : "off" }
    guard k.kpub != nil else { return "off" }
    let done = d.items.filter { isV2($0.v) }.count
    return done == d.items.count && isV2(d.check) && isV2(h.wm) ? "on" : "partial \(done) \(d.items.count)"
}

// MARK: main

// A client that goes away must not end the agent and its leases with SIGPIPE.
signal(SIGPIPE, SIG_IGN)

let args = CommandLine.arguments
guard args.count >= 2 else { usage() }

#if !SECRET_TEST
// No keychain window in this process: kSecUseAuthenticationUIFail does not stop the password
// window for a key item that another program changed (live check 017). Touch ID is not a
// keychain window and stays.
SecKeychainSetUserInteractionAllowed(false)
#endif

func checkName(_ n: String) {
    guard n.range(of: "^[A-Za-z_][A-Za-z0-9_.-]*$", options: .regularExpression) != nil else { fail("bad name: \(n)", 64) }
}

func isReserved(_ n: String) -> Bool { n.hasPrefix("__secret-cli.") }

func checkUserName(_ n: String) {
    checkName(n)
    guard !isReserved(n) else { fail("reserved name: \(n)", 64) }
}

switch args[1] {
case "agent":
    Agent().run()

case "list":
    for it in (doc()?.0.items ?? []).sorted(by: { $0.n.utf8.lexicographicallyPrecedes($1.n.utf8) }) {
        let c = it.c.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
        print("\(it.n)\t\(c.isEmpty ? "-" : c)\t\(it.x.isEmpty ? "-" : it.x)")
    }

case "has":
    guard args.count == 3 else { usage() }
    exit(doc()?.0.items.contains { $0.n == args[2] } == true ? 0 : 3)

case "read":
    guard args.count >= 4 else { usage() }
    let names = Array(args[3...])
    names.forEach(checkUserName)
    let values = request(["read", noDialog ? "1" : "0", hex(args[2]), names.map { hex($0) }.joined(separator: ",")].joined(separator: "\t"))
    // the source of each value, l (lease) or g (grace, Touch ID): bin/secret takes it for the log
    if values.count > 1 { warn("source: \(values[1])") }
    for v in (values.first ?? "").split(separator: ",", omittingEmptySubsequences: false) {
        // a value is one line: print it as hex, bash decodes it
        print(v == "-" ? "" : v)
    }

case "lease":
    // lease REASON SECONDS NAME...: prints the end of the lease, seconds since 1970 (026)
    guard args.count >= 5 else { usage() }
    let names = Array(args[4...])
    names.forEach(checkUserName)
    let a = request(["lease", noDialog ? "1" : "0", hex(args[2]), args[3], names.map { hex($0) }.joined(separator: ",")].joined(separator: "\t"))
    print(a.isEmpty ? "" : String(a[0]))

case "lease-status":
    // NAME and the end per line; it does not start the agent and needs no Touch ID
    guard let fd = connectAgent() else { exit(0) }
    defer { close(fd) }
    guard writeLine(fd, "lease-status"), let answer = readLine(fd) else { exit(0) }
    let f = answer.split(separator: "\t", omittingEmptySubsequences: false)
    if f.first == "err" { fail(f.count > 2 ? String(f[2]) : "agent error", f.count > 1 ? Int32(f[1]) ?? 1 : 1) }
    for e in (f.count > 1 ? f[1] : "").split(separator: ",") {
        let p = e.split(separator: ":")
        if p.count == 2, let n = unhexText(p[0]) { print("\(n)\t\(p[1])") }
    }

case "yolo":
    // yolo REASON: all values into the memory of the agent after one new Touch ID (041)
    guard args.count == 3 else { usage() }
    let a = request(["yolo", noDialog ? "1" : "0", hex(args[2])].joined(separator: "\t"))
    print(a.isEmpty ? "0" : String(a[0]))

case "yolo-off":
    endInAgent("yolo-off")

case "yolo-status":
    // "on N" or "off"; it does not start the agent and needs no Touch ID
    guard let fd = connectAgent() else { print("off"); exit(0) }
    defer { close(fd) }
    guard writeLine(fd, "yolo-status"), let answer = readLine(fd) else { print("off"); exit(0) }
    let f = answer.split(separator: "\t")
    if f.first == "err" { fail(f.count > 2 ? String(f[2]) : "agent error", f.count > 1 ? Int32(f[1]) ?? 1 : 1) }
    print(f.dropFirst().joined(separator: " "))

case "lease-revoke":
    endInAgent("revoke")

case "write":
    // stdin: hex(name) hex(value) hex(comment) hex(expiry) per line
    var records = [(String, Data, String, String)]()
    while let line = Swift.readLine() {
        let f = line.split(separator: " ")
        guard f.count == 4, let name = unhexText(f[0]), let value = unhex(f[1]), let comment = unhexText(f[2]),
              let expiry = unhexText(f[3]) else { fail("bad write record", 64) }
        checkUserName(name)
        guard !value.isEmpty else { fail("empty value: \(name)", 64) }
        records.append((name, value, comment, expiry))
    }
    var written = [(String, String, Data)]()
    mutate { d, k in
        written.removeAll()
        for (n, v, c, e) in records {
            d.items.removeAll { $0.n == n }
            let r = UUID().uuidString
            d.items.append(VaultItem(n: n, c: c, x: e, v: try seal(v, n, k.pub, k.kpub), r: r))
            written.append((n, r, v))
        }
    }
    // YOLO (041): a running agent gets the new values; without YOLO it ignores them
    for (n, r, v) in written {
        guard let fd = connectAgent() else { break }
        guard agentIsOurs(fd) else { close(fd); break }
        _ = writeLine(fd, ["yolo-put", hex(n), hex(r), hex(v)].joined(separator: "\t"))
        _ = readLine(fd)
        close(fd)
    }

case "attrs":
    // the file key opens the comment and the expiry: no Touch ID
    guard args.count == 6 else { usage() }
    checkUserName(args[3])
    guard doc() != nil else { fail("not found: \(args[3])", 3) }
    mutate { d, _ in
        guard let i = d.items.firstIndex(where: { $0.n == args[3] }) else { throw AgentError(code: 3, message: "not found: \(args[3])") }
        d.items[i].c = args[4]
        d.items[i].x = args[5]
    }

case "delete":
    guard args.count >= 3 else { usage() }
    args[2...].forEach(checkUserName)
    guard doc() != nil else { exit(3) }
    var missing = false
    mutate { d, _ in
        for n in args[2...] {
            if d.items.contains(where: { $0.n == n }) { d.items.removeAll { $0.n == n } } else { missing = true }
        }
    }
    if missing { exit(3) }

case "policy":
    guard args.count >= 3 else { usage() }
    switch args[2] {
    case "show":
        if let g = vaultGrace() { print("grace=\(g)") } else { print("none") }
    case "init":
        // the first policy of an empty store; an existing one is kept
        let g = args.count > 3 ? Int(args[3]) ?? defaultGrace : defaultGrace
        guard g >= 0, g <= maxGrace else { fail("grace must be 0..\(maxGrace)", 64) }
        if vaultGrace() == nil {
            mutate { d, _ in
                guard d.items.isEmpty else {
                    throw AgentError(code: 1, message: "the store has secrets but no policy: secret touchid grace N sets it")
                }
            }
            setGrace(g)
        }
    case "grace":
        guard args.count == 4, let g = Int(args[3]), g >= 0 else { usage() }
        guard g <= maxGrace else { fail("grace must be 0..\(maxGrace)", 64) }
        guard !noDialog else { fail("Touch ID confirmation needed, SECRET_NO_DIALOG is set", 5) }
        if doc() == nil { mutate { _, _ in } }
        if case .failure(let e) = confirmedContext("change the Touch ID time for secret") { fail(e.message, e.code) }
        setGrace(g)
        stopAgent()
    default: usage()
    }

case "lock":
    stopAgent()

case "repair":
    // a new key item from the store file, after Touch ID (017)
    guard !noDialog else { fail("Touch ID confirmation needed, SECRET_NO_DIALOG is set", 5) }
    repair()
    stopAgent()

case "pq":
    guard !noDialog else { fail("Touch ID confirmation needed, SECRET_NO_DIALOG is set", 5) }
    upgradePQ()

case "pq-status":
    print(pqStatus())

case "ping":
    // opens the file: a damaged file or a changed key item stops each command here (017)
    _ = doc()
    print("ok")

case "clip":
    // The value from stdin to the clipboard, marked org.nspasteboard.ConcealedType: clipboard
    // managers (Raycast, Alfred, Paste) do not keep it in their history (014). Empty stdin clears.
    let text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    #if SECRET_TEST
    guard let pbName = testEnv["SECRET_TEST_PASTEBOARD"] else { fail("test build: SECRET_TEST_PASTEBOARD is needed", 64) }
    let pb = NSPasteboard(name: NSPasteboard.Name(pbName))
    #else
    let pb = NSPasteboard.general
    #endif
    pb.clearContents()
    if !text.isEmpty {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        guard pb.writeObjects([item]) else { fail("cannot write the clipboard") }
    }

case "status":
    // One line for SecretBar (014): "ok off grace=N" or "ok active LEFT IDLE LIMIT grace=N",
    // then " lease=N:END" and " yolo=N" (041) when they exist. It does not start the agent.
    var g = "off", lease = ""
    if let fd = connectAgent() {
        if writeLine(fd, "status"), let a = readLine(fd) {
            let f = a.split(separator: "\t")
            if f.count >= 5, f[1] == "active" { g = "active \(f[2]) \(f[3]) \(f[4])" }
            if let l = f.first(where: { $0.hasPrefix("lease=") }) { lease = " " + l }
            if let y = f.first(where: { $0.hasPrefix("yolo=") }) { lease += " " + y }
        }
        close(fd)
    }
    let policy = vaultGrace().map { "grace=\($0)" } ?? "grace=none"
    print("ok \(g) \(policy)\(lease)")

case "kind":
    // bin/secret takes a replaced helper only when it is a test build (013)
    #if SECRET_TEST
    print("test")
    #else
    print("release")
    #endif

case "grace-status":
    // the state of the agent; a missing agent is no grace, and this command does not start one
    guard let fd = connectAgent() else { print("off"); exit(0) }
    defer { close(fd) }
    guard writeLine(fd, "status"), let answer = readLine(fd) else { print("off"); exit(0) }
    print(answer.split(separator: "\t").dropFirst().joined(separator: " "))


#if SECRET_TEST
case "test-lock", "test-unlock", "test-sleep":
    // test build only: the agent takes the screen lock or the sleep as a signal; no agent, no effect
    guard let fd = connectAgent() else { exit(0) }
    _ = writeLine(fd, args[1])
    _ = readLine(fd)
    close(fd)

case "test-paste":
    // test build only: the string and the concealed mark of the test pasteboard
    guard let pbName = testEnv["SECRET_TEST_PASTEBOARD"] else { fail("SECRET_TEST_PASTEBOARD is needed", 64) }
    let pb = NSPasteboard(name: NSPasteboard.Name(pbName))
    let concealed = pb.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) ?? false
    print("\(concealed ? "concealed" : "plain") \(pb.string(forType: .string) ?? "")")

case "wipe":
    stopAgent()
    for f in [vaultPath, vaultPath + ".prev", vaultPath + ".lock", vaultPath + ".new", keyFile] { unlink(f) }
#endif

default:
    usage()
}
