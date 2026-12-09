import AppKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private var statusItem: NSStatusItem!
    private var defaultItem: NSMenuItem!
    private var settingsWindow: NSWindow?
    private let picker = PickerController()
    private var receivedURL = false
    private var launched = false
    private var launchURLs: [URL] = []
    private var launchForcePicker = false

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        installStatusItem()
        launched = true
        if !launchURLs.isEmpty {
            // Kurz warten, bis die App-Aktivierung durch den Start abgeschlossen ist.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self else { return }
                self.handle(self.launchURLs, forcePicker: self.launchForcePicker)
                self.launchURLs = []
            }
        }
        // Ohne Link gestartet und noch nicht Standardbrowser → Einstellungen zeigen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, !self.receivedURL, !DefaultBrowser.isDefault else { return }
            self.showSettings()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        receivedURL = true
        let force = NSEvent.modifierFlags.contains(.shift)
        guard launched else {
            launchURLs += urls
            launchForcePicker = launchForcePicker || force
            return
        }
        handle(urls, forcePicker: force)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Link-Verarbeitung

    private func handle(_ incoming: [URL], forcePicker: Bool) {
        let store = SettingsStore.shared
        let installed = BrowserService.installed()

        var direct: [(Browser, URL)] = []
        var pending: [URL] = []

        for raw in incoming {
            let url = raw.isFileURL ? raw
                : URLCleaner.clean(raw, unwrap: store.unwrapRedirects, strip: store.stripTracking)
            if !forcePicker,
               let rule = store.rule(for: url),
               let browser = BrowserService.find(rule.browserID, in: installed) {
                direct.append((browser, url))
            } else {
                pending.append(url)
            }
        }

        for (browser, url) in direct {
            BrowserService.open([url], in: browser, privately: false)
        }

        guard !pending.isEmpty else { return }
        let choices = store.pickerBrowsers()
        switch choices.count {
        case 0:
            let alert = NSAlert()
            alert.messageText = "Kein Browser verfügbar"
            alert.informativeText = "Es wurde kein Browser gefunden oder alle sind in den Einstellungen ausgeblendet."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        case 1 where !forcePicker:
            BrowserService.open(pending, in: choices[0], privately: false)
        default:
            picker.show(urls: pending, browsers: choices)
        }
    }

    // MARK: Menüs

    private func installStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "LinkWeiche")
            button.image?.isTemplate = true
            button.toolTip = "LinkWeiche"
        }

        let menu = NSMenu()
        menu.delegate = self
        let title = NSMenuItem(title: "LinkWeiche", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(item("Link aus Zwischenablage öffnen …", #selector(openFromClipboard), "v"))
        menu.addItem(.separator())
        defaultItem = item("Als Standardbrowser festlegen", #selector(makeDefault), "")
        menu.addItem(defaultItem)
        menu.addItem(item("Einstellungen …", #selector(openSettings), ","))
        menu.addItem(.separator())
        menu.addItem(item("LinkWeiche beenden", #selector(NSApplication.terminate(_:)), "q", target: NSApp))
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        defaultItem.isHidden = DefaultBrowser.isDefault
    }

    /// Unsichtbares Hauptmenü, damit ⌘C/⌘V/⌘X/⌘A in Textfeldern funktionieren.
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Wiederholen", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Fenster")
        window.addItem(withTitle: "Schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }

    private func item(_ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = target ?? self
        return i
    }

    // MARK: Aktionen

    @objc private func openFromClipboard() {
        let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            NSSound.beep()
            return
        }
        handle([url], forcePicker: true)
    }

    @objc private func makeDefault() {
        DefaultBrowser.makeDefault {}
    }

    @objc private func openSettings() { showSettings() }

    private func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "LinkWeiche"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
