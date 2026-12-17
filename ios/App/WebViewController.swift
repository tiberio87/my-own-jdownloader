import SwiftUI
import UIKit
import WebKit

// Shows the web interface of the backend. The page gets a bridge (window.Android, see Bridge.swift) to edit the connection data and
// the app's own settings; it only answers while the page comes from the backend's own address, and every other site opens in Safari
// instead of this web view.
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    private(set) var connection: Connection
    private var web: WKWebView!
    private lazy var bridge = Bridge(controller: self)
    private var errorHost: UIHostingController<ErrorView>?
    private var statusBarStyle: UIStatusBarStyle = .default
    private var downloads: [WKDownload: URL] = [:]
    // A sign-in page in front of the backend (an OIDC proxy): its origin, and whether a load of the interface is under way (only then
    // may the backend send the web view to a page of another address that is not known yet: that is the sign-in page).
    private var signInOrigin = Config.signInOrigin
    private var loadingInterface = false
    // A page of the interface to show once it has loaded (see open(page:)).
    private var pendingPage: String?
    // Click'n'Load links to add once the interface has loaded (see add(links:)), and whether a reload was already tried for them.
    private var pendingLinks: [String: String]?
    private var retriedLinks = false

    init(connection: Connection) {
        self.connection = connection
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.base)

        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(WKUserScript(source: Bridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.addUserScript(WKUserScript(source: Self.viewportScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.addUserScript(WKUserScript(source: Self.colorScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        if UIDevice.current.userInterfaceIdiom == .pad {
            config.userContentController.addUserScript(WKUserScript(source: Self.fullWidthScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        config.userContentController.add(WeakMessageHandler(self), name: "pageColor")
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.preferredContentMode = .mobile

        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsLinkPreview = false
        web.isOpaque = false
        web.backgroundColor = UIColor(Theme.base)
        // The page draws its own bars (and keeps clear of the home indicator with env(safe-area-inset-bottom)): no automatic insets,
        // no rubber band of the whole page and no scroll bars over its fixed parts.
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.scrollView.showsVerticalScrollIndicator = false
        web.scrollView.showsHorizontalScrollIndicator = false
        #if DEBUG
        web.isInspectable = true
        #endif
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        // Below the status bar (its strip takes the colour of the page), down to the bottom edge.
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        load()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { errorHost == nil ? statusBarStyle : .lightContent }

    // The strip behind the status bar takes the background of the top of the page (light or dark theme, it can change at any
    // time), the clock its contrast. The page reports it (colorScript) as [r, g, b].
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let rgb = message.body as? [NSNumber], rgb.count == 3 else { return }
        let (r, g, b) = (rgb[0].doubleValue / 255, rgb[1].doubleValue / 255, rgb[2].doubleValue / 255)
        view.backgroundColor = UIColor(red: r, green: g, blue: b, alpha: 1)
        statusBarStyle = 0.299 * r + 0.587 * g + 0.114 * b < 0.5 ? .lightContent : .darkContent
        setNeedsStatusBarAppearanceUpdate()
    }

    private static let colorScript = """
    (function () {
      var last = '';
      var report = function () {
        var el = document.elementFromPoint(Math.round(window.innerWidth / 2), 1);
        var color = '';
        for (; el; el = el.parentElement) {
          var c = getComputedStyle(el).backgroundColor;
          if (c && c !== 'transparent' && !/rgba\\(.*,\\s*0\\)$/.test(c)) { color = c; break; }
        }
        if (!color) color = getComputedStyle(document.body).backgroundColor;
        var m = color.match(/\\d+(\\.\\d+)?/g);
        if (!m || m.length < 3 || color === last) return;
        last = color;
        window.webkit.messageHandlers.pageColor.postMessage([+m[0], +m[1], +m[2]]);
      };
      report();
      new MutationObserver(function () { setTimeout(report, 50); }).observe(document.documentElement, { attributes: true, subtree: false });
      window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', function () { setTimeout(report, 50); });
      window.addEventListener('load', report);
      setTimeout(report, 500);
      setTimeout(report, 2000);
    })();
    """

    // The page must not zoom: no pinch, and no jump into a text field whose font is smaller than 16 px.
    private static let viewportScript = """
    (function () {
      var m = document.querySelector('meta[name=viewport]');
      if (!m) { m = document.createElement('meta'); m.name = 'viewport'; document.head.appendChild(m); }
      var c = m.content || 'width=device-width, initial-scale=1.0, viewport-fit=cover';
      if (c.indexOf('maximum-scale') < 0) c += ', maximum-scale=1.0';
      if (c.indexOf('user-scalable') < 0) c += ', user-scalable=no';
      m.content = c;
    })();
    """

    // iPad: the interface uses the whole width (it stops at 900 px by itself, which leaves wide margins in landscape). Below 641 px
    // (a narrow window) it has its phone layout, which fills the width already. "#app" keeps the rules off a sign-in page and makes
    // them win over the page's own ones.
    private static let fullWidthScript = """
    (function () {
      var s = document.createElement('style');
      s.textContent = '@media (min-width: 641px) {' +
        '#app main, #app .toolbar-band > * { max-width: none; }' +
        '#app .statusbar { width: calc(100% - 32px); }' +
        '}';
      document.head.appendChild(s);
    })();
    """

    func load() {
        hideError()
        let page = pendingPage.map { "/#" + $0 } ?? ""
        pendingPage = nil
        guard let url = URL(string: connection.url + page) else { return fail("That is no valid address") }
        loadingInterface = true
        web.load(URLRequest(url: url))
    }

    // Shows a page of the interface by its address fragment, e.g. "linkgrabber?device=…" (the Safari extension's "Open linkgrabber"):
    // in the open interface through its hash; otherwise the interface loads with it.
    func open(page: String) {
        guard let web, isBackend(web.url), !loadingInterface, errorHost == nil else {
            pendingPage = page
            if web != nil, !loadingInterface { load() }
            return
        }
        let hash = (try? JSONSerialization.data(withJSONObject: [page])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        web.evaluateJavaScript("location.hash = \(hash)[0]", completionHandler: nil)
    }

    // Click'n'Load links the Safari extension could not send itself. The request goes out from the page, so it has the web view's session;
    // if that has run out, the interface loads again (through the sign-in page) and the links follow.
    func add(links: [String: String]) {
        pendingLinks = links
        retriedLinks = false
        sendLinks()
    }

    private func sendLinks() {
        guard let web, var body = pendingLinks, !loadingInterface else { return }
        guard errorHost == nil, isBackend(web.url) else {
            // On the sign-in page the user is at work: the links wait for the interface.
            if errorHost != nil || web.url == nil { load() }
            return
        }
        pendingLinks = nil
        let links = body
        let choice = Config.linksDevice
        if body["device"] == nil, !choice.isEmpty, choice != "ask" { body["device"] = choice }
        let ask = body["device"] == nil && choice == "ask"
        // The answer: {status, error} of the request, or {devices} if the user has to choose one first. Status 0: a redirect (sign-in).
        let script = """
        if (ask) {
          const res = await fetch('/api/devices', { redirect: 'manual' });
          if (res.status !== 200) return { status: res.status };
          const online = (await res.json()).filter((d) => d.online !== false);
          if (online.length > 1) return { devices: online.map((d) => ({ id: String(d.id), name: String(d.name) })) };
          if (online.length === 1) body.device = online[0].id;
        }
        const res = await fetch('/api/linkgrabber/cnl', { method: 'POST', redirect: 'manual', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
        const answer = await res.json().catch(() => ({}));
        return { status: res.status, error: typeof answer.error === 'string' ? answer.error : '' };
        """
        web.callAsyncJavaScript(script, arguments: ["body": body, "ask": ask], in: nil, in: .defaultClient) { [weak self] result in
            guard let self else { return }
            let answer = (try? result.get()) as? [String: Any] ?? [:]
            if let devices = answer["devices"] as? [[String: String]] { return self.chooseDevice(devices, for: links) }
            let status = (answer["status"] as? NSNumber)?.intValue ?? 0
            if (200..<300).contains(status) {
                let device = (body["device"] ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                self.open(page: "linkgrabber" + (device.isEmpty ? "" : "?device=" + device))
            } else if status == 0, !self.retriedLinks {
                // Signed out, or the page was replaced meanwhile: once more after loading.
                self.retriedLinks = true
                self.pendingLinks = links
                if !self.loadingInterface { self.load() }
            } else {
                let error = answer["error"] as? String ?? ""
                self.tell("The links were not added", error.isEmpty ? (status == 0 ? "Cannot reach the backend" : "The backend answered with code \(status)") : error)
            }
        }
    }

    private func chooseDevice(_ devices: [[String: String]], for links: [String: String]) {
        let alert = UIAlertController(title: "Send the links to", message: links["packageName"], preferredStyle: .alert)
        for device in devices {
            alert.addAction(UIAlertAction(title: device["name"], style: .default) { [weak self] _ in
                var chosen = links
                chosen["device"] = device["id"]
                self?.add(links: chosen)
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        (presentedViewController ?? self).present(alert, animated: true)
    }

    private func tell(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        (presentedViewController ?? self).present(alert, animated: true)
    }

    // New connection data from the page's settings: reload the interface from there.
    func use(_ connection: Connection) {
        self.connection = connection
        signInOrigin = Config.signInOrigin
        load()
    }

    // Behind a sign-in page the session runs out after a while; the open page would then only see failing requests. Back in the
    // front without a valid session cookie of the backend, the interface loads again (through the sign-in page, which usually lets
    // it pass at once).
    func reloadIfSignedOut() {
        guard signInOrigin != nil, errorHost == nil, let host = URL(string: connection.url)?.host else { return }
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] all in
            guard let self else { return }
            let now = Date()
            let valid = Config.cookies(all, for: [self.connection.url]).contains { ($0.expiresDate ?? .distantFuture) > now }
            if !valid && self.web.url?.host == host { self.load() }
        }
    }

    // The share extension uses the web view's session (cookies of the backend and of the sign-in page), see ApiClient.
    func shareSession() {
        guard let signInOrigin else { return }
        let urls = [connection.url, signInOrigin]
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { all in
            Config.cookies = Config.cookies(all, for: urls)
        }
    }

    // The page reads the app's state again (lock, links device).
    func tellPage() {
        web?.evaluateJavaScript("window.dispatchEvent(new Event('android-state'))", completionHandler: nil)
    }

    private func fail(_ message: String) {
        if let errorHost {
            errorHost.rootView = errorView(message)
            return
        }
        let host = UIHostingController(rootView: errorView(message))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        errorHost = host
        setNeedsStatusBarAppearanceUpdate()
    }

    private func errorView(_ message: String) -> ErrorView {
        ErrorView(message: message, onRetry: { [weak self] in self?.load() }, onChange: { [weak self] in self?.changeConnection() })
    }

    private func hideError() {
        guard let errorHost else { return }
        errorHost.willMove(toParent: nil)
        errorHost.view.removeFromSuperview()
        errorHost.removeFromParent()
        self.errorHost = nil
        setNeedsStatusBarAppearanceUpdate()
    }

    private func changeConnection() {
        let setup = SetupViewController(initial: connection, onCancel: { [weak self] in self?.dismiss(animated: true) }) { [weak self] connection in
            self?.dismiss(animated: true)
            self?.use(connection)
        }
        setup.modalPresentationStyle = .fullScreen
        present(setup, animated: true)
    }

    private func isBackend(_ url: URL?) -> Bool {
        Config.origin(url) != nil && Config.origin(url) == Config.origin(connection.url)
    }

    private func openOutside(_ url: URL) {
        UIApplication.shared.open(url)
    }

    // MARK: navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return decisionHandler(.allow) }
        if action.shouldPerformDownload { return decisionHandler(.download) }
        switch scheme {
        case "http", "https":
            // Frames inside the page may load what they want; the page itself stays on the backend and its sign-in page.
            if action.targetFrame?.isMainFrame == false || isBackend(url) { return decisionHandler(.allow) }
            if let origin = Config.origin(url), origin == signInOrigin { return decisionHandler(.allow) }
            // While the interface loads, the backend itself sends us there (not a link the user tapped): that is a sign-in page.
            if loadingInterface, action.navigationType == .other, let origin = Config.origin(url) {
                signInOrigin = origin
                Config.signInOrigin = origin
                return decisionHandler(.allow)
            }
            openOutside(url)
            decisionHandler(.cancel)
        case "about", "blob", "data", "javascript":
            decisionHandler(.allow)
        default:
            // magnet:, mailto:, ... belong to other apps.
            openOutside(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let attachment = ((response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased().hasPrefix("attachment")
        decisionHandler(attachment || !response.canShowMIMEType ? .download : .allow)
    }

    // The backend asks for its password with Basic auth. A wrong one is not tried again: the error page offers to change it.
    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodHTTPBasic || space.authenticationMethod == NSURLAuthenticationMethodHTTPDigest
                || space.authenticationMethod == NSURLAuthenticationMethodDefault else {
            return completionHandler(.performDefaultHandling, nil)
        }
        var parts = URLComponents()
        parts.scheme = space.protocol
        parts.host = space.host
        parts.port = space.port
        guard isBackend(parts.url) else { return completionHandler(.cancelAuthenticationChallenge, nil) }
        if challenge.previousFailureCount > 0 {
            completionHandler(.cancelAuthenticationChallenge, nil)
            fail("The backend refused the password.")
            return
        }
        completionHandler(.useCredential, URLCredential(user: "", password: connection.password, persistence: .forSession))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        let e = error as NSError
        // Cancelled (a new load, a link that went to Safari) or turned into a download: nothing went wrong.
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 101) { return }
        if errorHost != nil && e.domain == NSURLErrorDomain && e.code == NSURLErrorUserCancelledAuthentication { return }
        loadingInterface = false
        fail("\(e.localizedDescription) (\(connection.url))")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        load()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isBackend(webView.url) else { return }
        loadingInterface = false
        shareSession()
        if let page = pendingPage {
            pendingPage = nil
            open(page: page)
        }
        sendLinks()
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    // MARK: downloads (an exported file of the page): saved in a temporary folder, then handed to the share sheet ("Save to Files", ...)

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = suggestedFilename.isEmpty ? "download" : suggestedFilename
        let url = dir.appendingPathComponent(name)
        downloads[download] = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: download) else { return }
        let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        share.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        present(share, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: download)
        alert(title: "Download failed", message: error.localizedDescription) {}
    }

    // MARK: windows and dialogs of the page

    // target="_blank" and window.open: the backend's own pages load here, everything else opens in Safari.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if isBackend(url) { webView.load(action.request) } else if url.scheme == "http" || url.scheme == "https" { openOutside(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if prompt == Bridge.marker {
            return completionHandler(bridge.handle(defaultText ?? "", frame: frame))
        }
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text ?? "") })
        presentDialog(a) { completionHandler(nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        alert(title: nil, message: message, done: completionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        presentDialog(a) { completionHandler(false) }
    }

    private func alert(title: String?, message: String, done: @escaping () -> Void) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in done() })
        presentDialog(a, otherwise: done)
    }

    // A dialog of the page needs an answer even if it cannot be shown (something else is presented).
    private func presentDialog(_ a: UIAlertController, otherwise: () -> Void) {
        guard presentedViewController == nil, view.window != nil else { return otherwise() }
        present(a, animated: true)
    }
}

// WKUserContentController keeps its handlers strongly: this one does not keep the controller alive.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
