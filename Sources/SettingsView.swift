import AppKit
import SwiftUI
import ServiceManagement

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralTab().tabItem { Label("Allgemein", systemImage: "gearshape") }
            BrowsersTab().tabItem { Label("Browser", systemImage: "globe") }
            RulesTab().tabItem { Label("Regeln", systemImage: "arrow.triangle.branch") }
        }
        .padding()
        .frame(width: 600, height: 460)
    }
}

// MARK: - Allgemein

struct GeneralTab: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var isDefault = DefaultBrowser.isDefault
    @State private var currentDefault = DefaultBrowser.currentName
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Standardbrowser") {
                HStack {
                    Image(systemName: isDefault ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isDefault ? Color.green : Color.orange)
                    Text(isDefault ? "LinkWeiche ist der Standardbrowser."
                                   : "Aktueller Standardbrowser: \(currentDefault)")
                    Spacer()
                    if !isDefault {
                        Button("Als Standard festlegen") {
                            DefaultBrowser.makeDefault { Task { @MainActor in refresh() } }
                        }
                    }
                }
            }
            Section("Links bereinigen") {
                Toggle("Tracking-Parameter entfernen (utm_*, fbclid, gclid …)", isOn: $store.stripTracking)
                Toggle("Weiterleitungen auflösen (Outlook SafeLinks, Google, Facebook …)", isOn: $store.unwrapRedirects)
            }
            Section("System") {
                Toggle("Bei Anmeldung starten", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Tastenkürzel") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("⇧ beim Klick auf einen Link halten: Auswahl anzeigen, auch wenn eine Regel greift")
                    Text("⌥-Klick oder ⌥ + Ziffer in der Auswahl: privates Fenster (Chrome, Edge, Firefox, Brave …)")
                    Text("1–9 wählt den Browser, ↩ den ersten, ⌘C kopiert den Link, esc bricht ab")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        isDefault = DefaultBrowser.isDefault
        currentDefault = DefaultBrowser.currentName
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Browser

struct BrowsersTab: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var browsers: [Browser] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reihenfolge per Drag & Drop ändern. Häkchen entfernen, um eine App in der Auswahl auszublenden.")
                .font(.callout)
                .foregroundStyle(.secondary)
            List {
                ForEach(browsers) { b in
                    HStack(spacing: 10) {
                        Toggle("", isOn: visibleBinding(b.id))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        Image(nsImage: b.icon).resizable().frame(width: 24, height: 24)
                        Text(b.fullName)
                        Spacer()
                        Text(b.profile?.email ?? b.bundleID).font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                }
                .onMove { from, to in
                    browsers.move(fromOffsets: from, toOffset: to)
                    store.browserOrder = browsers.map(\.id)
                }
            }
            HStack {
                Button("Neu einlesen", action: reload)
                Spacer()
                Button("Reihenfolge zurücksetzen") {
                    store.browserOrder = []
                    reload()
                }
            }
        }
        .onAppear(perform: reload)
    }

    private func visibleBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !store.hiddenBrowsers.contains(id) },
            set: { visible in
                if visible { store.hiddenBrowsers.remove(id) } else { store.hiddenBrowsers.insert(id) }
            }
        )
    }

    private func reload() {
        browsers = BrowserService.sorted(BrowserService.installed(), order: store.browserOrder)
    }
}

// MARK: - Regeln

struct RulesTab: View {
    @ObservedObject private var store = SettingsStore.shared
    @State private var browsers: [Browser] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Passende Links öffnen ohne Nachfrage im gewählten Browser. Die erste passende Regel gewinnt.\nBeispiele: github.com · *.atlassian.net · intranet.firma.de/wiki")
                .font(.callout)
                .foregroundStyle(.secondary)
            List {
                ForEach($store.rules) { $rule in
                    HStack {
                        TextField("Domain oder Muster", text: $rule.pattern)
                            .textFieldStyle(.roundedBorder)
                        Picker("", selection: $rule.browserID) {
                            ForEach(browsers) { b in Text(b.fullName).tag(b.id) }
                            if !browsers.contains(where: { $0.id == rule.browserID }) {
                                Text("(nicht installiert)").tag(rule.browserID)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                        Button {
                            let id = rule.id
                            DispatchQueue.main.async { store.rules.removeAll { $0.id == id } }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                        .help("Regel löschen")
                    }
                }
                .onMove { from, to in store.rules.move(fromOffsets: from, toOffset: to) }
            }
            HStack {
                Button {
                    store.rules.append(Rule(pattern: "", browserID: browsers.first?.id ?? ""))
                } label: {
                    Label("Regel hinzufügen", systemImage: "plus")
                }
                .disabled(browsers.isEmpty)
                Spacer()
            }
        }
        .onAppear { browsers = BrowserService.installed() }
    }
}
