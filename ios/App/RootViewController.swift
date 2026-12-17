import SwiftUI
import UIKit

// Holds either the setup (first start) or the web interface.
final class RootViewController: UIViewController {
    private var current: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.base)
        #if DEBUG
        // Development: `SIMCTL_CHILD_MYOWNJD_URL=... SIMCTL_CHILD_MYOWNJD_PASSWORD=... xcrun simctl launch ...` skips the setup screen.
        let env = ProcessInfo.processInfo.environment
        if let url = env["MYOWNJD_URL"].flatMap(Config.normalize) {
            Config.saveConnection(Connection(url: url, password: env["MYOWNJD_PASSWORD"] ?? ""), signInOrigin: env["MYOWNJD_SIGNIN"])
        }
        #endif
        if let connection = Config.connection { showWeb(connection) } else { showSetup() }
    }

    override var childForStatusBarStyle: UIViewController? { current }
    override var childForHomeIndicatorAutoHidden: UIViewController? { current }

    private func show(_ vc: UIViewController) {
        current?.willMove(toParent: nil)
        current?.view.removeFromSuperview()
        current?.removeFromParent()
        addChild(vc)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(vc.view)
        vc.didMove(toParent: self)
        current = vc
        setNeedsStatusBarAppearanceUpdate()
    }

    private func showSetup() {
        show(SetupViewController(initial: nil, onCancel: nil) { [weak self] connection in self?.showWeb(connection) })
    }

    private func showWeb(_ connection: Connection) {
        show(WebViewController(connection: connection))
    }

    func didBecomeActive() {
        (current as? WebViewController)?.tellPage()
        (current as? WebViewController)?.reloadIfSignedOut()
    }

    func willResignActive() {
        (current as? WebViewController)?.shareSession()
    }

    // From the Safari extension: myownjd://linkgrabber[?device=<id>], and myownjd://cnl?data=<base64url of JSON> with Click'n'Load links
    // when its background script is stuck (handover.js). Anything else only brings the app to the front.
    func open(_ url: URL) {
        guard url.scheme == "myownjd", let web = current as? WebViewController else { return }
        if url.host == "cnl" {
            if let links = Self.links(url) { web.add(links: links) }
            return
        }
        guard url.host == "linkgrabber" else { return }
        let device = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "device" }?.value ?? ""
        let query = device.isEmpty ? "" : "?device=" + (device.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        web.open(page: "linkgrabber" + query)
    }

    private static func links(_ url: URL) -> [String: String]? {
        guard var text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "data" })?.value else { return nil }
        text = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text), let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] else { return nil }
        let known = ["crypted", "jk", "key", "urls", "passwords", "packageName", "source", "referrer", "device"]
        let links = all.filter { known.contains($0.key) }
        return links["crypted"] != nil || links["urls"] != nil ? links : nil
    }

    func didUnlock() {
        (current as? WebViewController)?.tellPage()
    }
}

// First start, and "Change connection" from the error page: address and password of the backend, checked before saving.
final class SetupViewController: UIHostingController<SetupView> {
    init(initial: Connection?, message: String? = nil, onCancel: (() -> Void)?, onDone: @escaping (Connection) -> Void) {
        super.init(rootView: SetupView(url: initial?.url ?? "", password: initial?.password ?? "", status: message ?? "", onCancel: onCancel, onDone: onDone))
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
}

struct SetupView: View {
    @State var url: String
    @State var password: String
    @State var status: String
    let onCancel: (() -> Void)?
    let onDone: (Connection) -> Void

    @State private var busy = false
    @State private var isError = true
    @State private var appeared = false
    @FocusState private var focus: Field?
    private enum Field { case url, password }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(spacing: 0) {
                    Brand(subtitle: "Connect to your JDownloader", floating: true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Backend address").font(.system(size: 12)).foregroundStyle(Theme.muted)
                        TextField("", text: $url, prompt: Text("http://192.168.1.10:3000").foregroundStyle(Theme.hint))
                            .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.next).focused($focus, equals: .url).onSubmit { focus = .password }
                            .modifier(FieldStyle()).padding(.top, 6).padding(.bottom, 16)
                        Text("Password").font(.system(size: 12)).foregroundStyle(Theme.muted)
                        SecureField("", text: $password, prompt: Text("Empty if there is none").foregroundStyle(Theme.hint))
                            .textContentType(.password).submitLabel(.go).focused($focus, equals: .password).onSubmit(connect)
                            .modifier(FieldStyle()).padding(.top, 6).padding(.bottom, 20)
                        Button(action: connect) { Text("Connect") }.buttonStyle(PrimaryButtonStyle()).disabled(busy)
                        if let onCancel {
                            Button("Cancel", action: onCancel).buttonStyle(PrimaryButtonStyle(secondary: true)).padding(.top, 10)
                        }
                        if !status.isEmpty {
                            Text(status).font(.system(size: 13)).foregroundStyle(isError ? Theme.error : Theme.muted).padding(.top, 12)
                        }
                    }
                    .card()
                    Text("Address and password stay on this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone").").font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 16)
                }
                .frame(maxWidth: 420)
                .padding(.horizontal, 24)
                .padding(.top, 40)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 14)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { appeared = true } }
    }

    private func connect() {
        guard !busy else { return }
        guard let base = Config.normalize(url) else {
            isError = true
            status = "That is no valid address"
            return
        }
        focus = nil
        busy = true
        isError = false
        status = "Connecting ..."
        let connection = Connection(url: base, password: password)
        Task { @MainActor in
            let result = await ApiClient.check(connection)
            busy = false
            switch result {
            case .failed(let error):
                isError = true
                status = error
            case .ok:
                Config.saveConnection(connection)
                onDone(connection)
            case .signIn(let origin):
                // The sign-in page opens in the next screen.
                Config.saveConnection(connection, signInOrigin: origin)
                onDone(connection)
            }
        }
    }
}

// The web interface could not be shown.
struct ErrorView: View {
    let message: String
    let onRetry: () -> Void
    let onChange: () -> Void

    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 0) {
                Image("Logo").resizable().scaledToFit().frame(width: 80, height: 80).opacity(0.9)
                Text("Cannot show the interface").font(.system(size: 20, weight: .bold)).foregroundStyle(.white).padding(.top, 12).padding(.bottom, 6)
                Text(message).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.bottom, 24)
                Button("Try again", action: onRetry).buttonStyle(PrimaryButtonStyle())
                Button("Change connection", action: onChange).buttonStyle(PrimaryButtonStyle(secondary: true)).padding(.top, 10)
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 24)
        }
        .preferredColorScheme(.dark)
    }
}
