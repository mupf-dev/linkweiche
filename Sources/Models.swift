import AppKit
import Combine

// MARK: - Browser

struct BrowserProfile: Hashable {
    let directory: String   // z. B. "Default", "Profile 1"
    let name: String        // Anzeigename aus dem Browser
    let email: String?
}

struct Browser: Identifiable, Hashable {
    let id: String          // Bundle-ID, bei Profilen "bundleID|Profilordner"
    let bundleID: String
    let appName: String
    let appURL: URL
    let profile: BrowserProfile?
    let icon: NSImage

    init(bundleID: String, appName: String, appURL: URL, profile: BrowserProfile? = nil, icon: NSImage) {
        self.id = profile.map { "\(bundleID)|\($0.directory)" } ?? bundleID
        self.bundleID = bundleID
        self.appName = appName
        self.appURL = appURL
        self.profile = profile
        self.icon = icon
    }

    /// Kurzer Titel (Profilname bzw. App-Name).
    var name: String { profile?.name ?? appName }
    /// Vollständiger Name, z. B. "Microsoft Edge – Geschäftlich".
    var fullName: String { profile.map { "\(appName) – \($0.name)" } ?? appName }

    static func == (a: Browser, b: Browser) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Kommandozeilen-Argument für ein privates Fenster (nil = nicht unterstützt, z. B. Safari).
    var privateFlag: String? {
        let id = bundleID.lowercased()
        if id.hasPrefix("com.microsoft.edgemac") { return "--inprivate" }
        if id.hasPrefix("org.mozilla.") || id.hasPrefix("app.zen-browser") || id.hasPrefix("net.waterfox")
            || id.hasPrefix("org.torproject") || id.hasPrefix("net.mullvad") { return "--private-window" }
        if id.hasPrefix("com.operasoftware.") { return "--private" }
        if id.hasPrefix("com.google.chrome") || id.hasPrefix("com.brave.browser") || id.hasPrefix("org.chromium.")
            || id.hasPrefix("com.vivaldi.") || id.hasPrefix("ru.yandex.") || id.hasPrefix("org.chromium") { return "--incognito" }
        return nil
    }
}

enum BrowserService {
    /// Alle Apps, die https-Links öffnen können (ohne LinkWeiche selbst).
    static func installed() -> [Browser] {
        let probe = URL(string: "https://example.com")!
        let own = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var result: [Browser] = []
        for appURL in NSWorkspace.shared.urlsForApplications(toOpen: probe) {
            guard let bundle = Bundle(url: appURL),
                  let id = bundle.bundleIdentifier,
                  id != own,
                  seen.insert(id).inserted else { continue }
            var name = FileManager.default.displayName(atPath: appURL.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            let appIcon = NSWorkspace.shared.icon(forFile: appURL.path)

            let profiles = ChromiumProfiles.load(bundleID: id)
            if profiles.count >= 2 {
                for (index, p) in profiles.enumerated() {
                    let icon = ChromiumProfiles.badgedIcon(app: appIcon, picture: p.picture,
                                                           label: ChromiumProfiles.initials(p.profile.name),
                                                           colorIndex: index)
                    result.append(Browser(bundleID: id, appName: name, appURL: appURL, profile: p.profile, icon: icon))
                }
            } else {
                result.append(Browser(bundleID: id, appName: name, appURL: appURL, icon: appIcon))
            }
        }
        // Stabile Sortierung: nach App-Name, Profile behalten die Reihenfolge des Browsers.
        return result.enumerated().sorted { a, b in
            let c = a.element.appName.localizedCaseInsensitiveCompare(b.element.appName)
            return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
        }.map(\.element)
    }

    /// Sucht einen Browser per ID. Alte Regeln ohne Profil fallen auf das erste Profil der App zurück.
    static func find(_ id: String, in list: [Browser]) -> Browser? {
        list.first { $0.id == id } ?? list.first { $0.bundleID == id }
    }

    /// Benutzerdefinierte Reihenfolge zuerst, Rest alphabetisch.
    static func sorted(_ browsers: [Browser], order: [String]) -> [Browser] {
        browsers.enumerated().sorted { a, b in
            let ia = order.firstIndex(of: a.element.id) ?? Int.max
            let ib = order.firstIndex(of: b.element.id) ?? Int.max
            if ia != ib { return ia < ib }
            return a.offset < b.offset   // sonst Reihenfolge von installed() beibehalten
        }.map(\.element)
    }

    static func open(_ urls: [URL], in browser: Browser, privately: Bool) {
        var args: [String] = []
        if let p = browser.profile { args.append("--profile-directory=\(p.directory)") }
        if privately, let flag = browser.privateFlag { args.append(flag) }

        if !args.isEmpty {
            // Chromium übergibt das an die laufende Instanz, die das richtige Profil-Fenster öffnet.
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-na", browser.appURL.path, "--args"] + args + urls.map(\.absoluteString)
            do { try p.run(); return } catch { NSLog("LinkWeiche: Start mit Argumenten fehlgeschlagen: \(error)") }
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: browser.appURL, configuration: cfg) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { NSAlert(error: error).runModal() }
        }
    }
}

// MARK: - Regeln

struct Rule: Codable, Identifiable, Hashable {
    var id = UUID()
    var pattern: String
    var browserID: String

    /// Muster: "github.com" (inkl. Subdomains), "*.atlassian.net", "intranet.firma.de/wiki" (Pfad-Präfix).
    func matches(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        var p = pattern.trimmingCharacters(in: .whitespaces).lowercased()
        if let r = p.range(of: "://") { p = String(p[r.upperBound...]) }
        guard !p.isEmpty else { return false }

        let hasWildcard = p.contains("*")
        if p.contains("/") {
            let target = host + url.path.lowercased()
            return hasWildcard ? Self.like(p, target) : target.hasPrefix(p)
        }
        if hasWildcard { return Self.like(p, host) }
        return host == p || host.hasSuffix("." + p)
    }

    private static func like(_ pattern: String, _ s: String) -> Bool {
        NSPredicate(format: "SELF LIKE[c] %@", pattern).evaluate(with: s)
    }
}

// MARK: - Einstellungen

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()
    private let d = UserDefaults.standard

    @Published var rules: [Rule] {
        didSet { if let data = try? JSONEncoder().encode(rules) { d.set(data, forKey: "rules") } }
    }
    @Published var hiddenBrowsers: Set<String> {
        didSet { d.set(Array(hiddenBrowsers), forKey: "hiddenBrowsers") }
    }
    @Published var browserOrder: [String] {
        didSet { d.set(browserOrder, forKey: "browserOrder") }
    }
    @Published var stripTracking: Bool {
        didSet { d.set(stripTracking, forKey: "stripTracking") }
    }
    @Published var unwrapRedirects: Bool {
        didSet { d.set(unwrapRedirects, forKey: "unwrapRedirects") }
    }

    private init() {
        rules = d.data(forKey: "rules").flatMap { try? JSONDecoder().decode([Rule].self, from: $0) } ?? []
        hiddenBrowsers = Set(d.stringArray(forKey: "hiddenBrowsers") ?? [])
        browserOrder = d.stringArray(forKey: "browserOrder") ?? []
        stripTracking = d.object(forKey: "stripTracking") as? Bool ?? true
        unwrapRedirects = d.object(forKey: "unwrapRedirects") as? Bool ?? true
    }

    func rule(for url: URL) -> Rule? { rules.first { $0.matches(url) } }

    /// Sichtbare Browser in Benutzerreihenfolge.
    func pickerBrowsers() -> [Browser] {
        BrowserService.sorted(BrowserService.installed(), order: browserOrder)
            .filter { !hiddenBrowsers.contains($0.id) }
    }
}

// MARK: - Standardbrowser

enum DefaultBrowser {
    static var currentAppURL: URL? {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
    }

    static var isDefault: Bool {
        guard let url = currentAppURL else { return false }
        return Bundle(url: url)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    static var currentName: String {
        guard let url = currentAppURL else { return "–" }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    /// macOS fragt den Benutzer per Systemdialog nach Bestätigung.
    static func makeDefault(completion: @escaping @Sendable () -> Void) {
        let me = Bundle.main.bundleURL
        NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: "http") { _ in
            NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: "https") { _ in
                DispatchQueue.main.async { completion() }
            }
        }
    }
}
