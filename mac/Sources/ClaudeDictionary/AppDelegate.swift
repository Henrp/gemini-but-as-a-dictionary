import AppKit
import Carbon
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var hotKeys: [HotKey] = []
    private var popup: PopupPanel?
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let accessItem = NSMenuItem(title: "", action: #selector(openAccessibility), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "character.book.closed", accessibilityDescription: "Claude Dictionary")

        let menu = NSMenu()
        menu.delegate = self
        let search = NSMenuItem(title: "Search with Claude", action: #selector(searchShortcut), keyEquivalent: "d")
        search.keyEquivalentModifierMask = [.control, .option, .command]
        let context = NSMenuItem(title: "Search with Claude with More Context", action: #selector(contextShortcut), keyEquivalent: "d")
        context.keyEquivalentModifierMask = [.control, .option, .command, .shift]
        for item in [search, context,
                     .separator(),
                     NSMenuItem(title: "Set API Key…", action: #selector(askForAPIKey), keyEquivalent: ""),
                     accessItem, loginItem,
                     .separator(),
                     NSMenuItem(title: "Quit Claude Dictionary", action: #selector(NSApp.terminate), keyEquivalent: "q")] {
            item.target = item.action == #selector(NSApp.terminate) ? NSApp : self
            menu.addItem(item)
        }
        statusItem.menu = menu

        // ⌃⌥⌘D: explain the highlight. ⌃⌥⌘⇧D: type your own question about it. (Not ⌃⌥D: Rectangle and Magnet use it to snap windows.)
        hotKeys = [
            HotKey(id: 1, keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey | cmdKey) { [weak self] in self?.lookUp(askImmediately: true) },
            HotKey(id: 2, keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey | cmdKey | shiftKey) { [weak self] in self?.lookUp(askImmediately: false) },
        ]

        // Right-click → Services → "Search with Claude" in any app.
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        // Start at login by default: that is the point of a background helper.
        if !UserDefaults.standard.bool(forKey: "didSetUpLoginItem") {
            UserDefaults.standard.set(true, forKey: "didSetUpLoginItem")
            try? SMAppService.mainApp.register()
        }
        if Keychain.read() == nil { askForAPIKey() }
        if !Selection.isTrusted { Selection.promptForAccess() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        accessItem.title = Selection.isTrusted ? "Accessibility Access: On" : "Grant Accessibility Access…"
    }

    // MARK: Look up

    @objc private func searchShortcut() { lookUp(askImmediately: true) }
    @objc private func contextShortcut() { lookUp(askImmediately: false) }

    private func lookUp(askImmediately: Bool) {
        let mouse = NSEvent.mouseLocation
        guard Selection.isTrusted else { Selection.promptForAccess(); return }
        Task {
            guard let text = await Selection.read(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                NSSound.beep()
                return
            }
            show(text, askImmediately: askImmediately, at: mouse)
        }
    }

    private func show(_ text: String, askImmediately: Bool, at mouse: NSPoint) {
        popup?.close()
        let model = PopupModel(selection: text, askImmediately: askImmediately, apiKey: { Keychain.read() })
        let panel = PopupPanel(model: model, at: mouse)
        popup = panel
        panel.makeKeyAndOrderFront(nil)
    }

    /// Services menu entry (declared in Info.plist as NSMessage "askClaude"). Needs no Accessibility permission.
    @objc func askClaude(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else { return }
        show(text, askImmediately: true, at: NSEvent.mouseLocation)
    }

    // MARK: Settings

    @objc private func askForAPIKey() {
        let alert = NSAlert()
        alert.messageText = "Gemini API key"
        alert.informativeText = "Get a free key at aistudio.google.com/apikey. It is stored in your login keychain."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "Paste your key"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { Keychain.save(key) }
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func openAccessibility() {
        Selection.promptForAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
