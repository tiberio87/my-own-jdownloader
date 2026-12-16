import Foundation

struct ApiResult {
    let status: Int
    let body: Data
    // Where a redirect points (3xx), and the address that finally answered.
    let location: URL?
    let url: URL?
}

struct Device: Identifiable, Hashable {
    let id: String
    let name: String
    let online: Bool
    // The backend's default device (where links go when none is named).
    let isDefault: Bool

    // The answer of /api/devices.
    static func list(_ body: Data) throws -> [Device] {
        let list = (try JSONSerialization.jsonObject(with: body)) as? [[String: Any]] ?? []
        return list.compactMap { d in
            guard let id = d["id"] as? String else { return nil }
            return Device(id: id, name: d["name"] as? String ?? id, online: d["online"] as? Bool ?? true, isDefault: d["default"] as? Bool ?? false)
        }
    }
}

enum ApiError: LocalizedError {
    case status(Int)
    case signIn
    var errorDescription: String? {
        switch self {
        case .status(let code): return "HTTP \(code)"
        case .signIn: return "The sign-in has expired"
        }
    }
}

enum CheckResult {
    case ok
    // The backend is behind a sign-in page with this origin: the user signs in there, in the app's web view.
    case signIn(String)
    case failed(String)
}

// Calls to the backend. It wants its own password as Basic auth (any user name). A backend behind a sign-in page (an OIDC proxy)
// wants the session cookies instead: the client starts with the ones the app's web view got (Config.cookies).
// Redirects are not followed unless asked for: an answer of the sign-in page must never pass for one of the backend.
final class ApiClient {
    let connection: Connection
    private let session: URLSession
    private let jar: HTTPCookieStorage

    init(_ connection: Connection, cookies: [HTTPCookie] = []) {
        self.connection = connection
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        jar = config.httpCookieStorage ?? HTTPCookieStorage()
        for cookie in cookies { jar.setCookie(cookie) }
        config.httpCookieStorage = jar
        session = URLSession(configuration: config)
    }

    var cookies: [HTTPCookie] { jar.cookies ?? [] }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        let follow: Bool
        init(follow: Bool) { self.follow = follow }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            follow ? request : nil
        }
    }

    func request(_ method: String, _ path: String, json: [String: Any]? = nil, password: Bool = true, followRedirects: Bool = false) async throws -> ApiResult {
        guard let url = URL(string: connection.url + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if password && !connection.password.isEmpty {
            req.setValue("Basic " + Data(":\(connection.password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        }
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        let (data, response) = try await session.data(for: req, delegate: Redirects(follow: followRedirects))
        let http = response as? HTTPURLResponse
        let location = http?.value(forHTTPHeaderField: "Location").flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
        return ApiResult(status: http?.statusCode ?? 0, body: data, location: location, url: response.url)
    }

    // Behind a sign-in page: walks through it once (it lets the request pass without a question while its own session lasts) so the
    // proxy renews the session cookies. Throws ApiError.signIn if the user has to sign in again (in the app).
    func renewSession() async throws {
        let res = try await request("GET", "/api/health", followRedirects: true)
        guard res.status == 200, Config.origin(res.url) == Config.origin(connection.url) else { throw ApiError.signIn }
    }

    private func expect2xx(_ res: ApiResult) throws {
        if (300..<400).contains(res.status) { throw ApiError.signIn }
        guard (200..<300).contains(res.status) else { throw ApiError.status(res.status) }
    }

    func devices() async throws -> [Device] {
        let res = try await request("GET", "/api/devices")
        try expect2xx(res)
        return try Device.list(res.body)
    }

    // Links to the linkgrabber; device '' = the backend's default device.
    func addLinks(_ links: String, device: String) async throws {
        var body: [String: Any] = ["links": links]
        if !device.isEmpty { body["device"] = device }
        try expect2xx(try await request("POST", "/api/linkgrabber/add", json: body))
    }

    // Before saving an address: is it a my-own-jdownloader, and is the password right? A redirect to a page on another address means a
    // sign-in page in front of the backend: nothing more can be checked before the user signs in there.
    static func check(_ c: Connection) async -> CheckResult {
        let client = ApiClient(c)
        do {
            let health = try await client.request("GET", "/api/health", password: false)
            if (300..<400).contains(health.status), let target = Config.origin(health.location), target != Config.origin(c.url) {
                return .signIn(target)
            }
            if health.status != 200 { return .failed("That address does not look like my-own-jdownloader") }
            switch try await client.request("GET", "/api/captcha").status {
            case 200: return .ok
            case 401: return .failed("Wrong password")
            default: return .failed("The backend answered with an error")
            }
        } catch {
            return .failed("Cannot reach the backend: \(error.localizedDescription)")
        }
    }
}
