import AppKit
import SwiftUI

// MARK: - Panel

final class PickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PickerModel: ObservableObject {
    let urls: [URL]
    let browsers: [Browser]
    @Published var remember = false

    init(urls: [URL], browsers: [Browser]) {
        self.urls = urls
        self.browsers = browsers
    }

    /// Host für "merken" (ohne www.), nur bei genau einer Web-URL.
    var host: String? {
        guard urls.count == 1, let h = urls[0].host?.lowercased(), !h.isEmpty else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    var displayText: String {
        let first = urls.first.map { $0.isFileURL ? $0.lastPathComponent : $0.absoluteString } ?? ""
        return urls.count > 1 ? "\(first)  (+\(urls.count - 1) weitere)" : first
    }
}

// MARK: - Controller

@MainActor
final class PickerController {
    private var panel: PickerPanel?
    private var model: PickerModel?
    private var keyMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var queue: [[URL]] = []
    private var shownAt = Date.distantPast

    func show(urls: [URL], browsers: [Browser]) {
        if panel != nil { queue.append(urls); return }

        let model = PickerModel(urls: urls, browsers: browsers)
        self.model = model
        let view = PickerView(
            model: model,
            onPick: { [weak self] browser, priv in self?.pick(browser, privately: priv) },
            onCopy: { [weak self] in self?.copy() }
        )
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: size)

        let panel = PickerPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless],
                                backing: .buffered, defer: false)
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.setFrameOrigin(Self.origin(for: size))
        self.panel = panel
        shownAt = Date()

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else { return event }
            return self.handleKey(event) ? nil : event
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.panelResignedKey() }
        }
    }

    /// Klick daneben schließt die Auswahl – außer direkt nach dem Öffnen (Fokus-Wechsel beim App-Start).
    private func panelResignedKey() {
        guard let panel else { return }
        if Date().timeIntervalSince(shownAt) < 0.8 {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            return
        }
        cancel()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let model else { return false }
        let flags = event.modifierFlags
        switch event.keyCode {
        case 53: cancel(); return true                                   // Esc
        case 36, 76:                                                      // Return / Enter
            if let first = model.browsers.first { pick(first, privately: flags.contains(.option)) }
            return true
        default: break
        }
        let chars = event.charactersIgnoringModifiers ?? ""
        if flags.contains(.command), chars == "c" { copy(); return true }
        if let n = Int(chars), (1...9).contains(n), n <= model.browsers.count {
            pick(model.browsers[n - 1], privately: flags.contains(.option))
            return true
        }
        return false
    }

    private func pick(_ browser: Browser, privately: Bool) {
        guard let model else { return }
        if model.remember, let host = model.host {
            let store = SettingsStore.shared
            store.rules.removeAll { $0.pattern.lowercased() == host }
            store.rules.append(Rule(pattern: host, browserID: browser.id))
        }
        let urls = model.urls
        close()
        BrowserService.open(urls, in: browser, privately: privately)
    }

    private func copy() {
        guard let model else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(model.urls.map(\.absoluteString).joined(separator: "\n"), forType: .string)
        close()
        giveFocusBack()
    }

    func cancel() {
        guard panel != nil else { return }
        close()
        giveFocusBack()
    }

    private func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        keyMonitor = nil
        resignObserver = nil
        panel?.orderOut(nil)
        panel = nil
        model = nil

        if !queue.isEmpty {
            let next = queue.removeFirst()
            DispatchQueue.main.async { [weak self] in
                self?.show(urls: next, browsers: SettingsStore.shared.pickerBrowsers())
            }
        }
    }

    /// Fokus an die vorherige App zurückgeben, falls kein eigenes Fenster offen ist.
    private func giveFocusBack() {
        let ownWindowOpen = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        if !ownWindowOpen && queue.isEmpty { NSApp.hide(nil) }
    }

    /// Panel unter dem Mauszeiger platzieren, auf den sichtbaren Bildschirmbereich begrenzt.
    private static func origin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = mouse.x - size.width / 2
        var y = mouse.y - size.height / 2
        x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        y = min(max(y, vf.minY + 8), vf.maxY - size.height - 8)
        return NSPoint(x: x, y: y)
    }
}

// MARK: - SwiftUI

struct PickerView: View {
    @ObservedObject var model: PickerModel
    let onPick: (Browser, Bool) -> Void
    let onCopy: () -> Void

    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(96), spacing: 6), count: max(1, min(model.browsers.count, 6)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: model.urls.first?.isFileURL == true ? "doc" : "link")
                    .foregroundStyle(.secondary)
                Text(model.displayText)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(model.urls.map(\.absoluteString).joined(separator: "\n"))
                Spacer(minLength: 8)
                Button(action: onCopy) { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
                    .help("Link kopieren (⌘C)")
            }
            .frame(maxWidth: CGFloat(min(model.browsers.count, 6)) * 102)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(model.browsers.enumerated()), id: \.element.id) { index, browser in
                    BrowserTile(browser: browser, index: index) {
                        onPick(browser, NSEvent.modifierFlags.contains(.option))
                    }
                }
            }

            if let host = model.host {
                Toggle("\(host) immer mit diesem Browser öffnen", isOn: $model.remember)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }

            Text("1–9 / ↩ wählen · ⌥ privat · ⌘C kopieren · esc abbrechen")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(minWidth: 280)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
    }
}

struct BrowserTile: View {
    let browser: Browser
    let index: Int
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(nsImage: browser.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 48, height: 48)
                Text(browser.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(browser.profile != nil ? browser.appName : " ")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(index < 9 ? "\(index + 1)" : " ")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 3)
            .frame(width: 96)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hover ? Color.accentColor.opacity(0.2) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(tooltip)
    }

    private var tooltip: String {
        var lines = [browser.fullName]
        if let email = browser.profile?.email { lines.append(email) }
        if browser.privateFlag != nil { lines.append("⌥-Klick öffnet ein privates Fenster") }
        return lines.joined(separator: "\n")
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
