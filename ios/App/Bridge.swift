import UIKit
import WebKit

// The bridge of the page: the same object window.Android as in the Android app (its typed shape is frontend/src/appBridge.ts), so the
// interface needs no second implementation. It says platform() 'ios', and features() tells the page what this app can do: no token
// captchas, notifications, Click'n'Load or self-update here; links shared from other apps and the app lock are.
//
// The page calls it synchronously, as on Android. WKWebView only offers asynchronous messages, except for window.prompt(), which
// waits for the app's answer: the script below sends every call through a prompt with a marker, and WebViewController hands those
// to handle(). Every call first checks that it comes from the main frame of the backend's own address.
final class Bridge {
    static let marker = "\u{1}myownjd-bridge"

    // methods that answer a string, that answer a boolean, and that answer nothing.
    static let script: String = {
        let strings = ["platform", "features", "getConfig", "setConfig", "notifyState", "getSolverOptions", "cnlState", "getCnlDevice",
                       "getLock", "setLock", "appVersion", "updateState"]
        let booleans = ["getNotifyDownloads"]
        let voids = ["solve", "toggleNotify", "setSolverOptions", "setNotifyDownloads", "setCnl", "setCnlDevice", "checkUpdate", "installUpdate"]
        func list(_ names: [String]) -> String { "[" + names.map { "'\($0)'" }.joined(separator: ",") + "]" }
        return """
        (function () {
          if (window.Android) return;
          var ask = window.prompt.bind(window);
          var call = function (m, args) {
            var r = ask('\\u0001myownjd-bridge', JSON.stringify({ m: m, a: Array.prototype.slice.call(args) }));
            return r == null ? '' : r;
          };
          var bridge = {};
          \(list(strings)).forEach(function (m) { bridge[m] = function () { return call(m, arguments); }; });
          \(list(booleans)).forEach(function (m) { bridge[m] = function () { return call(m, arguments) === 'true'; }; });
          \(list(voids)).forEach(function (m) { bridge[m] = function () { call(m, arguments); }; });
          Object.defineProperty(window, 'Android', { value: Object.freeze(bridge), writable: false, configurable: false });
        })();
        """
    }()

    private weak var controller: WebViewController?

    init(controller: WebViewController) {
        self.controller = controller
    }

    // False unless the page in the main frame comes from the backend.
    private func trusted(_ frame: WKFrameInfo) -> Bool {
        guard frame.isMainFrame, let controller else { return false }
        let o = frame.securityOrigin
        var parts = URLComponents()
        parts.scheme = o.protocol
        parts.host = o.host
        if o.port != 0 { parts.port = o.port }
        return Config.origin(parts.url) == Config.origin(controller.connection.url)
    }

    private func json(_ value: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    func handle(_ request: String, frame: WKFrameInfo) -> String {
        guard let data = request.data(using: .utf8), let call = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let method = call["m"] as? String else { return "" }
        let args = call["a"] as? [Any] ?? []
        if method == "platform" { return "ios" }
        if method == "features" { return json(["links", "lock"]) }
        guard trusted(frame), let controller else {
            return method.hasPrefix("set") ? "Not allowed" : method.hasPrefix("get") || method.hasSuffix("State") ? "{}" : ""
        }
        func string(_ i: Int) -> String { args.count > i ? args[i] as? String ?? "" : "" }
        func bool(_ i: Int) -> Bool { args.count > i ? args[i] as? Bool ?? false : false }
        func int(_ i: Int) -> Int { args.count > i ? (args[i] as? NSNumber)?.intValue ?? 0 : 0 }

        switch method {
        case "getConfig":
            return json(["url": controller.connection.url, "password": controller.connection.password])
        case "setConfig":
            guard let url = Config.normalize(string(0)) else { return "That is no valid address" }
            let connection = Connection(url: url, password: string(1))
            // A sign-in page in front of the new address is found again while the interface loads (WebViewController).
            Config.saveConnection(connection)
            // After the answer: the page that asked is replaced.
            DispatchQueue.main.async { controller.use(connection) }
            return ""
        case "getCnlDevice":
            return Config.linksDevice
        case "setCnlDevice":
            Config.linksDevice = string(0)
            return ""
        case "getLock":
            return json(["enabled": AppSettings.lock, "after": AppSettings.lockAfter, "hide": AppSettings.hideContent, "available": Lock.available()])
        case "setLock":
            return setLock(enabled: bool(0), after: int(1), hide: bool(2))
        case "appVersion":
            let info = Bundle.main.infoDictionary ?? [:]
            return json(["name": info["CFBundleShortVersionString"] as? String ?? "", "code": Int(info["CFBundleVersion"] as? String ?? "") ?? 0])
        case "updateState":
            return json(["kind": "unavailable", "name": "", "message": "Updates of the iOS app come through TestFlight or the App Store"])
        case "notifyState":
            return "unsupported"
        case "cnlState":
            return "off"
        case "getNotifyDownloads":
            return "false"
        case "getSolverOptions":
            return "{}"
        default:
            // solve, toggleNotify, setCnl, ...: not in this app (features() keeps the page from offering them).
            return ""
        }
    }

    // Switching the lock on or off asks for Face ID / the passcode first (the answer comes as the "android-state" event);
    // the other options change at once. Returns '' or an error message.
    private func setLock(enabled: Bool, after: Int, hide: Bool) -> String {
        let after = [0, 1, 5, 15].contains(after) ? after : 1
        if enabled == AppSettings.lock {
            AppSettings.lockAfter = after
            AppSettings.hideContent = hide
            controller?.tellPage()
            return ""
        }
        if enabled && !Lock.available() { return "Set up a passcode (or Face ID) in the iOS settings first" }
        Task { @MainActor [weak self] in
            let error = await Lock.prompt(enabled ? "Turn on the app lock" : "Turn off the app lock")
            if error == nil {
                AppSettings.lock = enabled
                AppSettings.lockAfter = after
                AppSettings.hideContent = hide
                Lock.locked = false
            }
            self?.controller?.tellPage()
        }
        return ""
    }
}
