// The windows of the command (045): the process shows one window and exits. A typed value goes
// only to stdout, a pipe of bin/secret. SwiftUI and Store do not start here.
// Exit: 0 OK, 1 Cancel, 64 unknown kind (the command then uses osascript).
import AppKit

struct DialogRequest: Equatable {
    let title: String
    let text: String
    let input: Bool
    var code = false
    var button = String(localized: "Send")

    // Text of the caller, often an agent: one line, no control or bidi characters, 400 at most.
    static func plain(_ s: String) -> String {
        let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
        var t = ""
        for u in s.unicodeScalars { t.unicodeScalars.append(hidden.contains(u.properties.generalCategory) ? " " : u) }
        return t.count > 400 ? t.prefix(400) + "…" : t
    }

    static func parse(_ args: [String]) -> DialogRequest? {
        func at(_ i: Int) -> String { i < args.count ? args[i] : "" }
        switch at(0) {
        case "ask" where Parse.validName(at(1)):
            return DialogRequest(title: String(localized: "Enter the value for \(at(1))"), text: at(2).isEmpty ? "" : String(localized: "Text from the command: \(plain(at(2)))"), input: true)
        case "password":
            switch at(1) {
            case "unlock": return DialogRequest(title: String(localized: "Password for keychain \(at(2))"), text: "", input: true)
            case "new": return DialogRequest(title: String(localized: "New password for keychain \(at(2))"), text: "", input: true)
            case "repeat": return DialogRequest(title: String(localized: "Repeat the password"), text: "", input: true)
            case "backup": return DialogRequest(title: String(localized: "Backup password"), text: String(localized: "12 characters or more"), input: true)
            case "backup-repeat": return DialogRequest(title: String(localized: "Repeat the backup password"), text: "", input: true)
            default: return nil
            }
        case "github" where Parse.validName(at(1)) && Parse.isVariableName(at(2)):
            let name = String(localized: "Name in GitHub: \(at(2))")
            return DialogRequest(title: String(localized: "Send the value of \(at(1)) to GitHub?"),
                                 text: at(3).isEmpty ? name : name + "\n" + String(localized: "Flags for gh: \(plain(at(3)))"), input: false)
        case "safari-fill" where Parse.validName(at(1)) && !at(2).isEmpty:
            return DialogRequest(title: String(localized: "Put the value of \(at(1)) into the page \(plain(at(2)))?"),
                                 text: String(localized: "Field: \(plain(at(3)))"), input: false, button: String(localized: "Fill"))
        case "safari-fetch" where !at(1).isEmpty && !at(2).isEmpty:
            return DialogRequest(title: String(localized: "Send a request to \(plain(at(1))) from your Safari session?"), text: plain(at(2)), input: false)
        case "passwords" where args.count > 2 && args.dropFirst(2).allSatisfy(Parse.validName):
            let names = args.dropFirst(2).joined(separator: ", ")
            let what: String
            switch at(1) {
            case "push": what = String(localized: "Send \(names) to Passwords")
            case "status": what = String(localized: "Compare \(names) with Passwords")
            case "pull": what = String(localized: "Take \(names) from Passwords")
            default: return nil
            }
            return DialogRequest(title: String(localized: "Enter the code that macOS shows"), text: what, input: true, code: true)
        default: return nil
        }
    }
}

// Six cells for the pairing code of Passwords (046). The code is new for each run, so the field
// shows the digits.
final class CodeField: NSView {
    static let length = 6
    var digits = "" { didSet { needsDisplay = true; setAccessibilityValue(digits); onChange?(digits) } }
    var onChange: ((String) -> Void)?
    private let cell = NSSize(width: 36, height: 44), gap: CGFloat = 6, middle: CGFloat = 18

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.textField)
    }
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(Self.length) * cell.width + CGFloat(Self.length - 2) * gap + middle, height: cell.height)
    }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    // Voice Control and other tools type through the accessibility value.
    override func setAccessibilityValue(_ value: Any?) {
        if let s = value as? String, s != digits { digits = String(s.filter { $0.isASCII && $0.isNumber }.prefix(Self.length)); return }
        super.setAccessibilityValue(value)
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    func add(_ s: String) {
        let d = s.filter { $0.isASCII && $0.isNumber }
        digits = String((digits + d).prefix(Self.length))
    }

    override func keyDown(with event: NSEvent) {
        let s = event.charactersIgnoringModifiers ?? ""
        if s == "\u{7f}" || event.keyCode == 51 {
            if !digits.isEmpty { digits.removeLast() }
        } else if !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }), event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            add(s)
        } else {
            super.keyDown(with: event)
        }
    }

    @objc func paste(_ sender: Any?) { add(NSPasteboard.general.string(forType: .string) ?? "") }

    override func draw(_ dirtyRect: NSRect) {
        let chars = Array(digits)
        let focused = window?.firstResponder === self
        let font = NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .medium)
        for i in 0..<Self.length {
            let x = CGFloat(i) * (cell.width + gap) + (i >= Self.length / 2 ? middle - gap : 0)
            let r = NSRect(x: x, y: 0, width: cell.width, height: cell.height).insetBy(dx: 1, dy: 1)
            let box = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
            NSColor.textBackgroundColor.setFill()
            box.fill()
            let current = focused && i == min(chars.count, Self.length - 1)
            (current ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
            box.lineWidth = current ? 2 : 1
            box.stroke()
            guard i < chars.count else { continue }
            let s = NSAttributedString(string: String(chars[i]), attributes: [.font: font, .foregroundColor: NSColor.labelColor])
            let size = s.size()
            s.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
        }
        let dashX = CGFloat(Self.length / 2) * (cell.width + gap) - gap + (middle - 8) / 2
        NSColor.tertiaryLabelColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: dashX, y: cell.height / 2 - 1, width: 8, height: 2), xRadius: 1, yRadius: 1).fill()
    }
}

@MainActor
enum Dialog {
    static func run(_ args: [String]) -> Int32 {
        guard let request = DialogRequest.parse(args) else { return 64 }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.mainMenu = editMenu()

        let alert = NSAlert()
        alert.messageText = request.title
        var text = request.text
        if ProcessInfo.processInfo.environment["CLAUDECODE"] != nil {
            text += (text.isEmpty ? "" : "\n\n") + String(localized: "An agent asked for this.")
        }
        alert.informativeText = text
        let accept = alert.addButton(withTitle: request.input ? String(localized: "OK") : request.button)
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        cancel.keyEquivalent = "\u{1b}"
        var field: NSSecureTextField?
        var codeField: CodeField?
        if request.code {
            let f = CodeField(frame: .zero)
            f.frame = NSRect(origin: .zero, size: f.intrinsicContentSize)
            f.setAccessibilityLabel(request.title)
            accept.isEnabled = false
            // The sixth digit sends the code, as the windows of macOS do.
            f.onChange = { d in
                accept.isEnabled = d.count == CodeField.length
                if d.count == CodeField.length {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if f.digits.count == CodeField.length { NSApp.stopModal(withCode: .alertFirstButtonReturn) }
                    }
                }
            }
            alert.accessoryView = f
            codeField = f
        } else if request.input {
            let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            f.setAccessibilityLabel(request.title)
            alert.accessoryView = f
            field = f
        }
        // Return accepts a typed value, but it does not send one
        accept.keyEquivalent = request.input ? "\r" : ""
        alert.layout()
        alert.window.initialFirstResponder = codeField ?? field ?? cancel  // Space must not send
        // The panel takes the keys also when the system keeps the terminal active, so a password
        // does not go into the terminal.
        (alert.window as? NSPanel)?.styleMask.insert(.nonactivatingPanel)
        alert.window.level = .modalPanel
        app.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return 1 }
        if let f = codeField { FileHandle.standardOutput.write(Data(f.digits.utf8)) }
        if let f = field { FileHandle.standardOutput.write(Data(f.stringValue.utf8)) }
        return 0
    }

    // Without a menu, ⌘V does not work in the field.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let menu = NSMenu()
        menu.addItem(NSMenuItem())
        let item = NSMenuItem()
        item.submenu = edit
        menu.addItem(item)
        return menu
    }
}
