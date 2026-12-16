import Foundation
import SafariServices

// Native side of the Safari extension (Click'n'Load): its background script (background.js) hands over what a page sent to "a local
// JDownloader", and this sends it to the backend with the app's own connection (address, password, sign-in session in the shared
// keychain), like the share extension. Only the background script of this extension can send these messages.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let done = Completion(context)
        Task {
            let answer = await Relay.handle(message)
            let response = NSExtensionItem()
            response.userInfo = [SFExtensionMessageKey: answer]
            done.context.completeRequest(returningItems: [response], completionHandler: nil)
        }
    }
}

private final class Completion: @unchecked Sendable {
    let context: NSExtensionContext
    init(_ context: NSExtensionContext) { self.context = context }
}

private enum Relay {
    static func handle(_ m: [String: Any]) async -> [String: Any] {
        guard let connection = Config.connection else { return ["ok": false, "error": "Open My Own JD and connect it to your backend first"] }
        let api = Session(connection)
        let device = m["device"] as? String
        do {
            switch m["type"] as? String {
            case "cnl": return try await cnl(api, payload: m["payload"] as? [String: Any] ?? [:], device: device)
            case "stats": return try await stats(api, device: device)
            default: return ["ok": false, "error": "Unknown request"]
            }
        } catch ApiError.signIn {
            return ["ok": false, "error": "Your sign-in has expired. Open My Own JD, sign in, then try again."]
        } catch let error as Failure {
            return ["ok": false, "error": error.message]
        } catch {
            return ["ok": false, "error": "Cannot reach the backend: \(error.localizedDescription)"]
        }
    }

    // device nil: the app's setting decides (Incoming links): the default device, a fixed one, or "ask". To ask, the page shows the
    // devices first (the answer "choose"); only devices that answer count, so with one of them there is nothing to choose.
    private static func cnl(_ api: Session, payload: [String: Any], device: String?) async throws -> [String: Any] {
        var target = device
        if target == nil {
            let choice = Config.linksDevice
            if choice == "ask" {
                let all = (try? await api.devices()) ?? []
                let online = all.filter(\.online)
                if online.count > 1 {
                    return ["choose": true, "devices": all.map { ["id": $0.id, "name": $0.name, "online": $0.online, "default": $0.isDefault] }]
                }
                target = online.first?.id ?? ""
            } else {
                target = choice
            }
        }
        var body: [String: Any] = [:]
        for key in ["crypted", "jk", "key", "urls", "passwords", "packageName", "source", "referrer"] {
            if let value = payload[key] as? String, !value.isEmpty { body[key] = value }
        }
        if let target, !target.isEmpty { body["device"] = target }
        let res = try await api.call("POST", "/api/linkgrabber/cnl", json: body)
        guard (200..<300).contains(res.status) else { throw Failure(res) }
        // The device is only worth naming when there are several.
        let devices = (try? await api.devices()) ?? []
        let used = devices.first { target?.isEmpty == false ? $0.id == target : $0.isDefault }
        var answer: [String: Any] = ["ok": true]
        if let id = used?.id ?? target, !id.isEmpty { answer["device"] = id }
        if devices.count > 1, let name = used?.name { answer["deviceName"] = name }
        return answer
    }

    // The numbers the result card shows while JDownloader checks the new links.
    private static func stats(_ api: Session, device: String?) async throws -> [String: Any] {
        var path = "/api/linkgrabber"
        if let device, !device.isEmpty, let q = device.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) { path += "?device=\(q)" }
        let res = try await api.call("GET", path)
        guard res.status == 200, let state = try JSONSerialization.jsonObject(with: res.body) as? [String: Any] else { throw Failure(res) }
        let packages = state["packages"] as? [[String: Any]] ?? []
        let links = packages.flatMap { $0["links"] as? [[String: Any]] ?? [] }
        let bytes = links.reduce(0.0) { $0 + (($1["bytesTotal"] as? NSNumber)?.doubleValue ?? 0) }
        let analysing = (state["collecting"] as? Bool ?? false) || links.contains { $0["availability"] as? String == "UNKNOWN" }
        return ["ok": true, "packages": packages.count, "links": links.count, "bytes": bytes, "analysing": analysing]
    }
}

// The backend's error message ({"error": "..."}), or its status code.
private struct Failure: Error {
    let message: String
    init(_ res: ApiResult) {
        let json = try? JSONSerialization.jsonObject(with: res.body) as? [String: Any]
        message = json?["error"] as? String ?? "The backend answered with code \(res.status)"
    }
}

// An ApiClient that, behind a sign-in page, starts with the app's session cookies. When they have run out (the proxy answers with a
// redirect to the sign-in page), it walks through the sign-in page once (ApiClient.renewSession), keeps the new cookies for the app
// and the other extension, and asks again.
private final class Session {
    private let connection: Connection
    private let client: ApiClient
    private let behindSignIn = Config.signInOrigin != nil

    init(_ connection: Connection) {
        self.connection = connection
        client = ApiClient(connection, cookies: behindSignIn ? Config.cookies : [])
    }

    func call(_ method: String, _ path: String, json: [String: Any]? = nil) async throws -> ApiResult {
        let res = try await client.request(method, path, json: json)
        guard (300..<400).contains(res.status) else { return res }
        guard behindSignIn else { throw ApiError.status(res.status) }
        try await client.renewSession()
        Config.cookies = Config.cookies(client.cookies, for: [connection.url, Config.signInOrigin])
        let again = try await client.request(method, path, json: json)
        if (300..<400).contains(again.status) { throw ApiError.signIn }
        return again
    }

    func devices() async throws -> [Device] {
        let res = try await call("GET", "/api/devices")
        guard res.status == 200 else { throw Failure(res) }
        return try Device.list(res.body)
    }
}

private extension CharacterSet {
    static let urlQueryValueAllowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?#"))
}
