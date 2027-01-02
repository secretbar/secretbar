// secret-passwords (046): writes secrets to Passwords through the macOS helper of the iCloud
// Passwords extension. That helper starts only under an accepted browser (research.md R5).
// stdin: NAME TAB SITE TAB USER [TAB HEX(VALUE)]. stdout: NAME TAB RESULT [TAB HEX]. See plan.md.
// Exit: 0 done, 2 input, 3 no browser, 4 code cancelled, 5 pairing failed, 1 other.
import AppKit
import Foundation
import Security

let extensionID = "pejdijmoenmkgeppbflobdenhhabjlaj"
let hostName = "com.apple.passwordmanager"
let defaultHost = "/System/Cryptexes/App/System/Library/CoreServices/PasswordManagerBrowserExtensionHelper.app/Contents/MacOS/PasswordManagerBrowserExtensionHelper"

// Chromium browsers of the parent launch constraint of that helper: the others have no DevTools
// pipe or no unpacked extensions.
let accepted: [(id: String, team: String)] = [
    ("com.google.Chrome", "EQHXZ8M8AV"), ("com.google.Chrome.beta", "EQHXZ8M8AV"),
    ("com.google.Chrome.dev", "EQHXZ8M8AV"), ("com.google.Chrome.canary", "EQHXZ8M8AV"),
    ("com.brave.Browser", "KL8N8XSYF4"), ("com.brave.Browser.beta", "KL8N8XSYF4"),
    ("com.brave.Browser.nightly", "KL8N8XSYF4"),
    ("com.microsoft.edgemac", "UBF8T346G9"), ("com.microsoft.edgemac.Beta", "UBF8T346G9"),
    ("com.microsoft.edgemac.Dev", "UBF8T346G9"), ("com.microsoft.edgemac.Canary", "UBF8T346G9"),
    ("com.vivaldi.Vivaldi", "4XF3XNRN6Y"),
    ("io.ungoogled-software.ungoogled-chromium", "B9A88FL5XJ"),
    ("net.imput.helium", "S4Q33XPHB4"),
]

struct Failure: Error {
    let code: Int32
    let message: String
    init(_ code: Int32, _ message: String) { self.code = code; self.message = message }
}

func warn(_ s: String) { FileHandle.standardError.write(Data("secret-passwords: \(s)\n".utf8)) }
func emit(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }

// MARK: input

struct Item {
    let name: String
    let site: String
    let user: String
    var value: String?
}

func unhex(_ h: String) -> Data? {
    guard h.count % 2 == 0 else { return nil }
    var d = Data(capacity: h.count / 2)
    var i = h.startIndex
    while i < h.endIndex {
        let j = h.index(i, offsetBy: 2)
        guard let b = UInt8(h[i..<j], radix: 16) else { return nil }
        d.append(b)
        i = j
    }
    return d
}

func hex(_ s: String) -> String { Data(s.utf8).map { String(format: "%02x", $0) }.joined() }

func validName(_ s: String) -> Bool { s.range(of: "^[A-Za-z_][A-Za-z0-9_.-]*$", options: .regularExpression) != nil }

func readItems(mode: String) throws -> [Item] {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard let text = String(data: data, encoding: .utf8) else { throw Failure(2, "input is not UTF-8") }
    var items: [Item] = []
    for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        let want = mode == "pull" ? 3 : 4
        guard f.count == want else { throw Failure(2, "input line \(n + 1): \(want) fields expected") }
        guard validName(f[0]) else { throw Failure(2, "input line \(n + 1): bad name") }
        guard !f[1].isEmpty, f[1].rangeOfCharacter(from: .whitespacesAndNewlines) == nil, !f[1].contains("/") else {
            throw Failure(2, "input line \(n + 1): bad site")
        }
        guard !f[2].isEmpty, f[2].rangeOfCharacter(from: .newlines) == nil else { throw Failure(2, "input line \(n + 1): bad user") }
        var item = Item(name: f[0], site: f[1], user: f[2], value: nil)
        if mode != "pull" {
            guard let d = unhex(f[3]), !d.isEmpty, let v = String(data: d, encoding: .utf8) else {
                throw Failure(2, "input line \(n + 1): bad value encoding")
            }
            item.value = v
        }
        items.append(item)
    }
    guard !items.isEmpty else { throw Failure(2, "no items on stdin") }
    return items
}

// MARK: browser

struct Browser {
    let id: String
    let app: URL
    let executable: URL
}

func signedAs(_ app: URL, id: String, team: String) -> Bool {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
    var req: SecRequirement?
    let text = "identifier \"\(id)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    guard SecRequirementCreateWithString(text as CFString, [], &req) == errSecSuccess, let req else { return false }
    // The system checks the whole signature when it starts the browser.
    return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), req) == errSecSuccess
}

func findBrowser() throws -> Browser {
    let env = ProcessInfo.processInfo.environment
    var list = accepted
    if let want = env["SECRET_PASSWORDS_BROWSER"], !want.isEmpty {
        list = accepted.filter { $0.id == want }
        if list.isEmpty { throw Failure(3, "SECRET_PASSWORDS_BROWSER=\(want) is not an accepted browser") }
    }
    #if SECRET_TEST
    // 056: a script in place of the browser, no signature check. Not in a release build.
    if let exe = env["SECRET_PASSWORDS_TEST_BROWSER"] {
        let url = URL(fileURLWithPath: exe)
        return Browser(id: "test", app: url, executable: url)
    }
    if let app = env["SECRET_PASSWORDS_TEST_APP"] {
        let url = URL(fileURLWithPath: app)
        for b in list where signedAs(url, id: b.id, team: b.team) {
            if let exe = Bundle(url: url)?.executableURL { return Browser(id: b.id, app: url, executable: exe) }
        }
        throw Failure(3, "\(app) is not an accepted browser")
    }
    #endif
    for b in list {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b.id) else { continue }
        guard signedAs(url, id: b.id, team: b.team) else {
            warn("\(url.path): the signature is not the one of \(b.id), skipped")
            continue
        }
        if let exe = Bundle(url: url)?.executableURL { return Browser(id: b.id, app: url, executable: exe) }
    }
    throw Failure(3, "no accepted browser: install Google Chrome, Brave, Microsoft Edge, Vivaldi, ungoogled-chromium or Helium")
}

func hostPath() throws -> String {
    var path = defaultHost
    let sys = "/Library/Google/Chrome/NativeMessagingHosts/\(hostName).json"
    if let d = FileManager.default.contents(atPath: sys),
       let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let p = o["path"] as? String {
        path = p
    }
    guard FileManager.default.isExecutableFile(atPath: path) else {
        throw Failure(1, "the Passwords helper of macOS is missing (\(path))")
    }
    return path
}

// MARK: temporary profile and the browser process

var workDir: String?
var browserPID: pid_t = 0

func cleanup() {
    if browserPID > 0 {
        kill(browserPID, SIGTERM)
        var status: Int32 = 0
        for _ in 0..<30 {
            if waitpid(browserPID, &status, WNOHANG) != 0 { browserPID = 0; break }
            usleep(100_000)
        }
        if browserPID > 0 { kill(browserPID, SIGKILL); waitpid(browserPID, &status, 0); browserPID = 0 }
    }
    if let d = workDir { try? FileManager.default.removeItem(atPath: d); workDir = nil }
}

func makeProfile(extensionDir: String, host: String) throws -> (profile: String, ext: String) {
    var template = Array((NSTemporaryDirectory() + "secret-passwords.XXXXXX").utf8CString)
    // 056: the pointer of mkdtemp is valid only inside the call. Read after it, the Swift of
    // macOS 15 gave an empty path.
    let made = template.withUnsafeMutableBufferPointer { b in mkdtemp(b.baseAddress!).map { String(cString: $0) } }
    guard let dir = made, !dir.isEmpty else { throw Failure(1, "cannot make a temporary directory") }
    workDir = dir
    let fm = FileManager.default
    let ext = dir + "/extension", profile = dir + "/profile"
    try fm.copyItem(atPath: extensionDir, toPath: ext)
    let hosts = profile + "/NativeMessagingHosts"
    try fm.createDirectory(atPath: hosts, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let manifest: [String: Any] = [
        "name": hostName, "description": "PasswordManagerBrowserExtensionHelper", "path": host,
        "type": "stdio", "allowed_origins": ["chrome-extension://\(extensionID)/"],
    ]
    let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
    guard fm.createFile(atPath: hosts + "/\(hostName).json", contents: data) else { throw Failure(1, "cannot write the host manifest") }
    return (profile, ext)
}

// fd 3 and 4 are the DevTools pipe. All other descriptors close, so stdin with the values stays here.
func startBrowser(_ b: Browser, profile: String) throws -> (write: Int32, read: Int32) {
    var toBrowser: [Int32] = [0, 0], fromBrowser: [Int32] = [0, 0]
    guard pipe(&toBrowser) == 0, pipe(&fromBrowser) == 0 else { throw Failure(1, "pipe failed") }
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_adddup2(&actions, toBrowser[0], 3)
    posix_spawn_file_actions_adddup2(&actions, fromBrowser[1], 4)
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))
    let args = [
        b.executable.path, "--headless=new", "--user-data-dir=\(profile)", "--remote-debugging-pipe",
        "--enable-unsafe-extension-debugging", "--use-mock-keychain", "--disable-breakpad",
        "--disable-crash-reporter", "--disable-sync", "--disable-component-update",
        "--no-first-run", "--no-default-browser-check", "about:blank",
    ]
    var cargs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
    defer { for p in cargs { free(p) } }
    var pid: pid_t = 0
    let rc = posix_spawn(&pid, b.executable.path, &actions, &attr, &cargs, environ)
    close(toBrowser[0]); close(fromBrowser[1])
    guard rc == 0 else { throw Failure(1, "cannot start \(b.app.lastPathComponent): \(String(cString: strerror(rc)))") }
    browserPID = pid
    return (toBrowser[1], fromBrowser[0])
}

// MARK: DevTools over the pipe: JSON messages that end with NUL

final class DevTools {
    let w: Int32, r: Int32
    var buffer = Data()
    var lastID = 0
    var session: String?

    init(write: Int32, read: Int32) { w = write; r = read }

    func send(_ method: String, _ params: [String: Any] = [:]) throws -> Int {
        lastID += 1
        var o: [String: Any] = ["id": lastID, "method": method, "params": params]
        if let s = session { o["sessionId"] = s }
        var d = try JSONSerialization.data(withJSONObject: o)
        d.append(0)
        try d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var off = 0
            while off < p.count {
                let n = write(w, p.baseAddress! + off, p.count - off)
                if n < 0 { if errno == EINTR { continue }; throw Failure(1, "the browser closed the pipe") }
                off += n
            }
        }
        return lastID
    }

    func wait(_ id: Int, timeout: Double) throws -> [String: Any] {
        let end = Date().addingTimeInterval(timeout)
        while true {
            while let i = buffer.firstIndex(of: 0) {
                let msg = buffer[buffer.startIndex..<i]
                buffer.removeSubrange(buffer.startIndex...i)
                if let o = try? JSONSerialization.jsonObject(with: msg) as? [String: Any], o["id"] as? Int == id {
                    if let e = o["error"] as? [String: Any] { throw Failure(1, "browser: \(e["message"] as? String ?? "error")") }
                    return o["result"] as? [String: Any] ?? [:]
                }
            }
            let left = end.timeIntervalSinceNow
            if left <= 0 { throw Failure(1, "the browser did not answer") }
            var pfd = pollfd(fd: r, events: Int16(POLLIN), revents: 0)
            let pr = poll(&pfd, 1, Int32(min(left, 1) * 1000))
            if pr < 0 && errno != EINTR { throw Failure(1, "poll failed") }
            if pr <= 0 { continue }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = read(r, &chunk, chunk.count)
            if n <= 0 { throw Failure(1, "the browser stopped") }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }

    func call(_ method: String, _ params: [String: Any] = [:], timeout: Double = 10) throws -> [String: Any] {
        try wait(try send(method, params), timeout: timeout)
    }
}

// MARK: the extension API

final class Bridge {
    let dt: DevTools
    var api = ""

    init(_ dt: DevTools, extensionPath: String) throws {
        self.dt = dt
        let loaded = try dt.call("Extensions.loadUnpacked", ["path": extensionPath], timeout: 20)
        guard loaded["id"] as? String == extensionID else { throw Failure(1, "the browser gave the extension another ID") }
        var target: String?
        for _ in 0..<100 {
            let t = try dt.call("Target.getTargets")
            let infos = t["targetInfos"] as? [[String: Any]] ?? []
            target = infos.first { ($0["type"] as? String) == "service_worker" && ($0["url"] as? String ?? "").hasPrefix("chrome-extension://\(extensionID)/") }?["targetId"] as? String
            if target != nil { break }
            usleep(100_000)
        }
        guard let target else { throw Failure(1, "the extension did not start") }
        let a = try dt.call("Target.attachToTarget", ["targetId": target, "flatten": true])
        dt.session = a["sessionId"] as? String
        for _ in 0..<100 {
            let e = try dt.call("Runtime.evaluate", ["expression": "globalThis.api"])
            if let id = (e["result"] as? [String: Any])?["objectId"] as? String { api = id; return }
            usleep(100_000)
        }
        throw Failure(1, "the extension has no API")
    }

    func call(_ name: String, _ args: [String], timeout: Double) throws -> Any {
        let fn = "function(...a) { return this.\(name)(...a).then(r => JSON.stringify({ ok: r }), e => JSON.stringify({ error: String((e && e.message) || e) })); }"
        let r = try dt.call("Runtime.callFunctionOn", [
            "objectId": api, "functionDeclaration": fn, "arguments": args.map { ["value": $0] },
            "awaitPromise": true, "returnByValue": true,
        ], timeout: timeout)
        guard let text = (r["result"] as? [String: Any])?["value"] as? String,
              let o = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw Failure(1, "\(name): no result")
        }
        if let e = o["error"] as? String { throw Failure(1, e) }
        return o["ok"] ?? NSNull()
    }

    func dict(_ name: String, _ args: [String], timeout: Double = 30) throws -> [String: Any] {
        try call(name, args, timeout: timeout) as? [String: Any] ?? [:]
    }
}

// MARK: the code of macOS

// The code command gets the terminal as stdin when there is one. Exit not 0: cancelled.
func askCode(command: String, args: [String]) throws -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: command)
    p.arguments = args
    p.standardInput = FileHandle(forReadingAtPath: "/dev/tty") ?? FileHandle.nullDevice
    let out = Pipe()
    p.standardOutput = out
    do { try p.run() } catch { throw Failure(4, "cannot ask for the code: \(error.localizedDescription)") }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw Failure(4, "cancelled: no code") }
    let code = String(decoding: data, as: UTF8.self).filter { !$0.isWhitespace }
    guard code.range(of: "^[0-9]{6}$", options: .regularExpression) != nil else { throw Failure(5, "the code has 6 digits") }
    return code
}

// MARK: main

func run() throws -> Int32 {
    let argv = Array(CommandLine.arguments.dropFirst())
    guard let mode = argv.first else { throw Failure(2, "usage: secret-passwords push|status|pull|browser ...") }
    if mode == "browser" {
        let b = try findBrowser()
        emit("\(b.id)\t\(b.app.path)")
        return 0
    }
    guard ["push", "status", "pull"].contains(mode) else { throw Failure(2, "unknown mode \(mode)") }
    var extDir: String?, codeCommand: String?, codeArgs: [String] = []
    var i = 1
    while i < argv.count {
        guard i + 1 < argv.count else { throw Failure(2, "\(argv[i]) needs a value") }
        switch argv[i] {
        case "--extension": extDir = argv[i + 1]
        case "--code-command": codeCommand = argv[i + 1]
        case "--code-arg": codeArgs.append(argv[i + 1])
        default: throw Failure(2, "unknown option \(argv[i])")
        }
        i += 2
    }
    guard let extDir, FileManager.default.fileExists(atPath: extDir + "/manifest.json") else { throw Failure(2, "--extension DIR with manifest.json is required") }
    guard let codeCommand else { throw Failure(2, "--code-command is required") }
    let items = try readItems(mode: mode)

    let browser = try findBrowser()
    let host = try hostPath()
    let (profile, ext) = try makeProfile(extensionDir: extDir, host: host)
    let pipes = try startBrowser(browser, profile: profile)
    let bridge = try Bridge(DevTools(write: pipes.write, read: pipes.read), extensionPath: ext)

    _ = try bridge.call("hello", [], timeout: 15)
    _ = try bridge.call("startPairing", ["SecretBar"], timeout: 30)
    let code = try askCode(command: codeCommand, args: codeArgs + [mode] + items.map { $0.name })
    do { _ = try bridge.call("finishPairing", [code], timeout: 30) } catch let f as Failure { throw Failure(5, f.message) }

    // 0: found, 3: no results (research 046). Another status is an error, not "missing" (055).
    func answered(_ r: [String: Any], _ found: Int) throws {
        let status = r["status"] as? Int
        if found == 0, status != 0, status != 3 { throw Failure(1, "the Passwords helper answered with status \(status.map(String.init) ?? "none")") }
    }
    var failed = false
    for item in items {
        do {
            switch mode {
            case "push":
                let value = item.value!
                let before = try bridge.dict("compare", [item.site, item.user, value])
                let existed = (before["found"] as? Int ?? 0) > 0
                if existed && before["same"] as? Bool == true { emit("\(item.name)\tunchanged"); continue }
                let r = try bridge.dict("push", [item.site, item.user, value])
                guard r["status"] as? Int == 0 else { emit("\(item.name)\tfailed"); failed = true; continue }
                // A new item can need some seconds before a search finds it (R5).
                var stored = false
                for t in 0..<6 {
                    if t > 0 { usleep(800_000) }
                    if try bridge.dict("compare", [item.site, item.user, value])["same"] as? Bool == true { stored = true; break }
                }
                if stored { emit("\(item.name)\t\(existed ? "updated" : "created")") } else { emit("\(item.name)\tnot stored"); failed = true }
            case "status":
                let r = try bridge.dict("compare", [item.site, item.user, item.value!])
                let found = r["found"] as? Int ?? 0
                try answered(r, found)
                emit("\(item.name)\t\(found == 0 ? "missing" : (r["same"] as? Bool == true ? "in sync" : "differs"))")
            default:
                let r = try bridge.dict("take", [item.site, item.user])
                let found = r["found"] as? Int ?? 0
                try answered(r, found)
                if found == 1, let v = r["value"] as? String, !v.isEmpty { emit("\(item.name)\ttaken\t\(hex(v))") } else { emit("\(item.name)\t\(found == 0 ? "missing" : "ambiguous")") }
            }
        } catch let f as Failure {
            warn("\(item.name): \(f.message)")
            emit("\(item.name)\tfailed")
            failed = true
        }
    }
    return failed ? 1 : 0
}

for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { s in cleanup(); exit(128 + s) }
}
signal(SIGPIPE, SIG_IGN)
var rc: Int32 = 1
do { rc = try run() } catch let f as Failure { warn(f.message); rc = f.code } catch { warn(error.localizedDescription); rc = 1 }
cleanup()
exit(rc)
