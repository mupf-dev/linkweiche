import Foundation

enum URLCleaner {
    static let trackingParams: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid",
        "mc_cid", "mc_eid", "igshid", "_hsenc", "_hsmi", "mkt_tok", "oly_anon_id", "oly_enc_id",
        "vero_id", "vero_conv", "ref_src"
    ]

    static func clean(_ url: URL, unwrap: Bool, strip: Bool) -> URL {
        var u = url
        if unwrap {
            for _ in 0..<5 {   // verschachtelte Weiterleitungen
                guard let inner = unwrapped(u) else { break }
                u = inner
            }
        }
        if strip { u = stripped(u) }
        return u
    }

    /// Löst bekannte Redirect-Wrapper auf (Outlook SafeLinks, Google, Facebook, LinkedIn …).
    static func unwrapped(_ url: URL) -> URL? {
        guard let host = url.host?.lowercased(),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }

        func param(_ name: String) -> URL? {
            guard let v = comps.queryItems?.first(where: { $0.name == name })?.value,
                  let target = URL(string: v),
                  let scheme = target.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return nil }
            return target
        }

        if host.hasSuffix("safelinks.protection.outlook.com") { return param("url") }
        if host.hasSuffix("statics.teams.cdn.office.net") { return param("url") }
        if (host == "www.google.com" || host == "google.com") && url.path == "/url" { return param("q") ?? param("url") }
        if host == "l.facebook.com" || host == "lm.facebook.com" || host == "l.instagram.com" { return param("u") }
        if host == "www.linkedin.com" && url.path.hasPrefix("/safety/go") { return param("url") }
        if host == "out.reddit.com" { return param("url") }
        if host == "www.youtube.com" && url.path == "/redirect" { return param("q") }
        if host == "slack-redir.net" { return param("url") }
        return nil
    }

    static func stripped(_ url: URL) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems, !items.isEmpty else { return url }
        let kept = items.filter { item in
            let n = item.name.lowercased()
            return !(n.hasPrefix("utm_") || trackingParams.contains(n))
        }
        guard kept.count != items.count else { return url }
        comps.queryItems = kept.isEmpty ? nil : kept
        return comps.url ?? url
    }
}
