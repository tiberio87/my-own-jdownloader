import Foundation
import Security

// The connection data (address and password of the backend) and where shared links go. They live in the keychain of this phone,
// in an access group the share extension reads too (the first entry of keychain-access-groups in both entitlements, so new items
// land there by default), and nowhere else.
struct Connection: Equatable {
    var url: String
    var password: String
}

enum Config {
    private static let service = "app.myownjd"
    private static let account = "config"

    private struct Stored: Codable {
        var url: String?
        var password: String?
        // Where shared links go: '' = the backend's default device, 'ask' = choose each time, otherwise a device id.
        var linksDevice: String?
        // A backend behind a sign-in page (an OIDC proxy in front of it, e.g. Envoy with Pocket ID): the origin of that page, and the
        // cookies of the app's web view for the backend and the sign-in page, so the share extension can use the same session.
        var signInOrigin: String?
        var cookies: [StoredCookie]?
    }

    struct StoredCookie: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var expires: Date?
        var secure: Bool
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    private static func load() -> Stored {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return Stored() }
        return stored
    }

    private static func save(_ change: (inout Stored) -> Void) {
        var stored = load()
        change(&stored)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        // After the first unlock: the share extension may run while the app has not been opened since the phone started.
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
    }

    static var connection: Connection? {
        let s = load()
        guard let url = s.url, !url.isEmpty else { return nil }
        return Connection(url: url, password: s.password ?? "")
    }

    // A new address forgets what belonged to the old one (sign-in page, session).
    static func saveConnection(_ c: Connection, signInOrigin: String? = nil) {
        save {
            if $0.url != c.url { $0.cookies = nil }
            $0.url = c.url
            $0.password = c.password
            $0.signInOrigin = signInOrigin
        }
    }

    static var signInOrigin: String? {
        get { load().signInOrigin }
        set { save { $0.signInOrigin = newValue } }
    }

    static var cookies: [HTTPCookie] {
        get {
            (load().cookies ?? []).compactMap { c in
                var p: [HTTPCookiePropertyKey: Any] = [.name: c.name, .value: c.value, .domain: c.domain, .path: c.path]
                if let expires = c.expires { p[.expires] = expires }
                if c.secure { p[.secure] = "TRUE" }
                return HTTPCookie(properties: p)
            }
        }
        set {
            let stored = newValue.map { StoredCookie(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path, expires: $0.expiresDate, secure: $0.isSecure) }
            save { $0.cookies = stored }
        }
    }

    // The cookies that belong to these addresses (the backend and its sign-in page).
    static func cookies(_ all: [HTTPCookie], for urls: [String?]) -> [HTTPCookie] {
        let hosts = urls.compactMap { $0.flatMap(URL.init(string:))?.host?.lowercased() }
        return all.filter { cookie in
            let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            return hosts.contains { $0 == domain || $0.hasSuffix("." + domain) }
        }
    }

    static var linksDevice: String {
        get { load().linksDevice ?? "" }
        set { save { $0.linksDevice = newValue } }
    }

    // "server:3000" -> "http://server:3000"; nil if it is no usable address.
    static func normalize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return nil }
        if s.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*://", options: .regularExpression) == nil { s = "http://" + s }
        guard let c = URLComponents(string: s), let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return nil }
        return s
    }

    // scheme://host:port, the identity of the backend for the checks that keep other sites away from the bridge and the password.
    static func origin(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
        let port = url.port ?? (scheme == "https" ? 443 : scheme == "http" ? 80 : 0)
        return "\(scheme)://\(host):\(port)"
    }

    static func origin(_ url: String?) -> String? { origin(url.flatMap(URL.init(string:))) }
}

// What only the app itself keeps (the share extension does not need it).
enum AppSettings {
    private static let defaults = UserDefaults.standard

    // App lock (privacy, not security): Face ID / Touch ID / the passcode opens the app. lockAfter = minutes in the background
    // before it locks again (0 = every time).
    static var lock: Bool {
        get { defaults.bool(forKey: "lock") }
        set { defaults.set(newValue, forKey: "lock") }
    }
    static var lockAfter: Int {
        get { defaults.object(forKey: "lockAfter") as? Int ?? 1 }
        set { defaults.set(newValue, forKey: "lockAfter") }
    }
    static var hideContent: Bool {
        get { defaults.bool(forKey: "hideContent") }
        set { defaults.set(newValue, forKey: "hideContent") }
    }
}
