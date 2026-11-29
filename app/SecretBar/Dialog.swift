// The windows of the command (045): the process shows one window and exits. A typed value goes
// only to stdout, a pipe of bin/secret. SwiftUI and Store do not start here.
// Exit: 0 OK, 1 Cancel, 64 unknown kind (the command then uses osascript).
import AppKit

struct DialogRequest: Equatable {
    let title: String
    let text: String
    let input: Bool

    static func parse(_ args: [String]) -> DialogRequest? {
        func at(_ i: Int) -> String { i < args.count ? args[i] : "" }
        switch at(0) {
        case "ask" where Parse.validName(at(1)):
            return DialogRequest(title: String(localized: "Enter the value for \(at(1))"), text: at(2), input: true)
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
                                 text: at(3).isEmpty ? name : name + "\n" + at(3), input: false)
        default: return nil
        }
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
        let accept = alert.addButton(withTitle: request.input ? String(localized: "OK") : String(localized: "Send"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        var field: NSSecureTextField?
        if request.input {
            let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            f.setAccessibilityLabel(request.title)
            alert.accessoryView = f
            field = f
        }
        // Return accepts a typed value, but it does not send one
        accept.keyEquivalent = request.input ? "\r" : ""
        alert.layout()
        alert.window.initialFirstResponder = field
        // The panel takes the keys also when the system keeps the terminal active, so a password
        // does not go into the terminal.
        (alert.window as? NSPanel)?.styleMask.insert(.nonactivatingPanel)
        alert.window.level = .modalPanel
        app.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return 1 }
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
