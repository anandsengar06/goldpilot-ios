import Foundation

/// Pure logic (no UIKit): the server address, the cookie the dashboard expects, and how the
/// first request is built. Unit-tested in GoldPilotTests and mirrored in tools/logic_mirror.js
/// (keep the two in step).
enum AppConfig {
    /// The dashboard's own cookie name (dashboard.py: COOKIE = "fxdash").
    static let cookieName = "fxdash"
    /// The dashboard keeps its own cookie 30 days; the app re-sets it from the Keychain on every launch.
    static let cookieLifetime: TimeInterval = 60 * 60 * 24 * 30
    /// Default address: the server's Tailscale IP and the TCP-forward port (CLAUDE.md, AWS server section).
    static let defaultAddress = "http://100.119.47.91:8788/"

    private static let addressKey = "serverAddress"

    static var savedAddress: String? {
        get { UserDefaults.standard.string(forKey: addressKey) }
        set { UserDefaults.standard.set(newValue, forKey: addressKey) }
    }

    /// Turns what the user typed into a usable base URL, or nil when it cannot be one.
    /// "100.119.47.91:8788" -> "http://100.119.47.91:8788/"; keeps https; drops any ?query and #fragment
    /// (a pasted "?k=..." link must not end up stored as the address).
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        let low = s.lowercased()
        if !low.hasPrefix("http://") && !low.hasPrefix("https://") {
            if s.contains("://") { return nil }          // ftp://, file://, ...
            s = "http://" + s
        }
        guard var c = URLComponents(string: s),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty, !host.contains(" ") else { return nil }
        c.scheme = scheme
        c.host = host.lowercased()
        c.query = nil
        c.fragment = nil
        c.user = nil
        c.password = nil
        if c.path.isEmpty { c.path = "/" }
        if !c.path.hasSuffix("/") { c.path += "/" }
        return c.url
    }

    /// The URL to open. With `withKeyInQuery` the key goes in ?k= (fallback when the injected cookie
    /// was not accepted); the dashboard then sets its own cookie.
    static func startURL(base: URL, key: String?, withKeyInQuery: Bool) -> URL {
        guard withKeyInQuery, let key = key, !key.isEmpty,
              var c = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        // Strict encoding: aiohttp reads "+" in a query as a space, so it must be sent as %2B.
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let enc = key.addingPercentEncoding(withAllowedCharacters: safe) else { return base }
        c.percentEncodedQuery = "k=" + enc
        return c.url ?? base
    }

    /// Cookie properties for the dashboard's auth cookie on `base`'s host (the cookie is host-only).
    static func cookieProperties(base: URL, key: String, now: Date = Date()) -> [HTTPCookiePropertyKey: Any]? {
        guard let host = base.host, !key.isEmpty else { return nil }
        return [
            .domain: host,
            .path: "/",
            .name: cookieName,
            .value: key,
            .expires: now.addingTimeInterval(cookieLifetime),
            HTTPCookiePropertyKey("HttpOnly"): "TRUE",
            HTTPCookiePropertyKey("SameSite"): "Lax",
        ]
    }

    /// Same server (scheme, host, port)? Links elsewhere open in Safari.
    static func isSameServer(_ url: URL?, base: URL) -> Bool {
        guard let url = url else { return false }
        if url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" { return true }
        return url.scheme?.lowercased() == base.scheme?.lowercased()
            && url.host?.lowercased() == base.host?.lowercased()
            && (url.port ?? defaultPort(url)) == (base.port ?? defaultPort(base))
    }

    private static func defaultPort(_ u: URL) -> Int { u.scheme?.lowercased() == "https" ? 443 : 80 }

    /// JavaScript that removes ?k= from the address bar history after a fallback load,
    /// keeping every other parameter the page uses (?page=, ?plain=0, ...).
    static let stripKeyJS = """
    (function(){try{var u=new URL(location.href);if(u.searchParams.has('k')){u.searchParams.delete('k');\
    history.replaceState(history.state,'',u.pathname+(u.search?u.search:'')+u.hash);}}catch(e){}})();
    """
}
