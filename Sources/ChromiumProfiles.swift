import AppKit

/// Liest die Profile von Chromium-Browsern (Edge, Chrome, Brave, Vivaldi …) aus deren "Local State".
enum ChromiumProfiles {
    struct Entry {
        let profile: BrowserProfile
        let picture: NSImage?
    }

    /// Datenordner relativ zu ~/Library/Application Support, je Bundle-ID.
    private static let dataDirs: [String: String] = [
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.microsoft.edgemac.beta": "Microsoft Edge Beta",
        "com.microsoft.edgemac.dev": "Microsoft Edge Dev",
        "com.microsoft.edgemac.canary": "Microsoft Edge Canary",
        "com.google.chrome": "Google/Chrome",
        "com.google.chrome.beta": "Google/Chrome Beta",
        "com.google.chrome.dev": "Google/Chrome Dev",
        "com.google.chrome.canary": "Google/Chrome Canary",
        "com.brave.browser": "BraveSoftware/Brave-Browser",
        "com.brave.browser.beta": "BraveSoftware/Brave-Browser-Beta",
        "com.brave.browser.nightly": "BraveSoftware/Brave-Browser-Nightly",
        "com.vivaldi.vivaldi": "Vivaldi",
        "org.chromium.chromium": "Chromium",
    ]

    static func load(bundleID: String) -> [Entry] {
        guard let rel = dataDirs[bundleID.lowercased()] else { return [] }
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(rel)
        guard let data = try? Data(contentsOf: base.appendingPathComponent("Local State")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: [String: Any]] else { return [] }

        let order = (profile["profiles_order"] as? [String]) ?? []
        let dirs = order.filter { cache[$0] != nil } + cache.keys.filter { !order.contains($0) }.sorted()

        return dirs.compactMap { dir -> Entry? in
            guard let info = cache[dir] else { return nil }
            if info["is_ephemeral"] as? Bool == true { return nil }
            let rawName = (info["name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let email = (info["user_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            // Standardnamen wie "Profil 1" durch die Konto-E-Mail ersetzen, wenn angemeldet.
            let isDefaultName = (info["is_using_default_name"] as? Bool) ?? false
            let name = (rawName.isEmpty || isDefaultName) ? (email ?? (rawName.isEmpty ? dir : rawName)) : rawName
            return Entry(profile: BrowserProfile(directory: dir, name: name, email: email),
                         picture: picture(in: base.appendingPathComponent(dir)))
        }
    }

    /// "Edge Profile Picture.png", "Google Profile Picture.png" …
    private static func picture(in dir: URL) -> NSImage? {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path),
              let file = files.first(where: { $0.hasSuffix("Profile Picture.png") }) else { return nil }
        return NSImage(contentsOf: dir.appendingPathComponent(file))
    }

    /// "Profil 2" → "P2", "Mein Team" → "MT", "Arbeit" → "A", "max@firma.de" → "M".
    static func initials(_ name: String) -> String {
        let local = name.split(separator: "@").first.map(String.init) ?? name
        let words = local.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let letters = words.compactMap { w in w.first(where: { $0.isLetter }) }
            .prefix(2).map { String($0).uppercased() }.joined()
        let digits = String(local.reversed().prefix(while: { $0.isNumber }).reversed())
        let s = String(letters.prefix(digits.isEmpty ? 2 : 1)) + digits
        return s.isEmpty ? "•" : String(s.prefix(3))
    }

    private static let palette: [NSColor] = [
        .systemBlue, .systemOrange, .systemGreen, .systemPurple, .systemPink, .systemTeal, .systemIndigo, .systemBrown,
    ]

    /// Profilbild (rund) mit kleinem App-Icon – oder App-Icon mit farbigem Initialen-Badge.
    static func badgedIcon(app: NSImage, picture: NSImage?, label: String, colorIndex: Int) -> NSImage {
        let color = palette[colorIndex % palette.count]
        return NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
            if let picture {
                let circle = NSRect(x: 6, y: 10, width: 112, height: 112)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(ovalIn: circle).addClip()
                picture.draw(in: circle)
                NSGraphicsContext.restoreGraphicsState()
                app.draw(in: NSRect(x: 70, y: 0, width: 58, height: 58))
            } else {
                app.draw(in: rect)
                let badge = NSRect(x: 66, y: 2, width: 60, height: 60)
                let path = NSBezierPath(ovalIn: badge)
                color.setFill()
                path.fill()
                NSColor.white.setStroke()
                path.lineWidth = 4
                path.stroke()

                let fontSize: CGFloat = label.count >= 3 ? 20 : (label.count == 2 ? 25 : 30)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
                    .foregroundColor: NSColor.white,
                ]
                let text = NSAttributedString(string: label, attributes: attrs)
                let size = text.size()
                text.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2))
            }
            return true
        }
    }
}
