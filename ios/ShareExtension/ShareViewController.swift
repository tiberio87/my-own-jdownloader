import SwiftUI
import UIKit
import UniformTypeIdentifiers

// "Share" from another app (Safari, a messenger, a notes app): the text, usually a link, goes to the linkgrabber of the device chosen in
// the app's settings ("Incoming links"); with "ask every time" and more than one device online, this sheet lets the user pick one.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        model.close = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        let host = UIHostingController(rootView: ShareView(model: model))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { @MainActor in
            await model.start(await Self.sharedText(extensionContext?.inputItems as? [NSExtensionItem] ?? []))
        }
    }

    // Links first (Safari shares the page's address), otherwise the shared text; one per line.
    private static func sharedText(_ items: [NSExtensionItem]) async -> String {
        var lines: [String] = []
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, !url.isFileURL {
                lines.append(url.absoluteString)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                lines.append(text)
            }
        }
        if lines.isEmpty, let text = items.compactMap({ $0.attributedContentText?.string }).first { lines.append(text) }
        var seen = Set<String>()
        return lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "\n")
    }
}

@MainActor
final class ShareModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case choose([Device])
        case sending
        case done(String)
        case failed(String)
    }

    @Published var phase = Phase.loading
    @Published var links = ""
    var close: () -> Void = {}
    private var client: ApiClient?

    func start(_ text: String) async {
        links = text
        guard let connection = Config.connection else { return phase = .failed("Open My Own JD and connect it to your backend first") }
        guard !text.isEmpty else { return phase = .failed("Nothing to add") }
        // Behind a sign-in page: the session of the app's web view, renewed if it has run out (see ApiClient.renewSession).
        let behindSignIn = Config.signInOrigin != nil
        let client = ApiClient(connection, cookies: behindSignIn ? Config.cookies : [])
        self.client = client
        if behindSignIn {
            do {
                try await client.renewSession()
                Config.cookies = Config.cookies(client.cookies, for: [connection.url, Config.signInOrigin])
            } catch {
                return fail(error)
            }
        }
        let choice = Config.linksDevice
        if choice != "ask" { return await send(device: choice, name: nil) }
        // Only devices that answer count: with one of them there is nothing to choose, with none the default fails visibly.
        let online = ((try? await client.devices()) ?? []).filter(\.online)
        if online.count > 1 { phase = .choose(online) } else { await send(device: online.first?.id ?? "", name: online.first?.name) }
    }

    func send(device: String, name: String?) async {
        guard let client else { return }
        phase = .sending
        do {
            try await client.addLinks(links, device: device)
            phase = .done("Links sent to " + (name ?? "JDownloader"))
            try? await Task.sleep(for: .seconds(1.2))
            close()
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        switch error {
        case ApiError.signIn: phase = .failed("Your sign-in has expired. Open My Own JD, sign in, then share again.")
        case ApiError.status(let code): phase = .failed("The backend refused the links (\(code))")
        default: phase = .failed("Cannot reach the backend: \(error.localizedDescription)")
        }
    }
}

struct ShareView: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { if case .choose = model.phase { model.close() } }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image("Logo").resizable().scaledToFit().frame(width: 32, height: 32)
                    Text("My Own JD").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                }
                .padding(.bottom, 12)
                if !model.links.isEmpty {
                    Text(model.links).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(3).truncationMode(.middle).padding(.bottom, 16)
                }
                content
            }
            .frame(maxWidth: 420)
            .card()
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading, .sending:
            HStack(spacing: 10) {
                ProgressView().tint(Theme.muted)
                Text(model.phase == .loading ? "Looking for your devices ..." : "Sending ...").font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
        case .choose(let devices):
            Text("Send the links to").font(.system(size: 15)).foregroundStyle(.white).padding(.bottom, 10)
            ForEach(devices) { d in
                Button(d.name) { Task { await model.send(device: d.id, name: d.name) } }.buttonStyle(PrimaryButtonStyle()).padding(.bottom, 8)
            }
            Button("Cancel") { model.close() }.buttonStyle(PrimaryButtonStyle(secondary: true)).padding(.top, 8)
        case .done(let message):
            Label(message, systemImage: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.accent)
        case .failed(let message):
            Text(message).font(.system(size: 14)).foregroundStyle(Theme.error).padding(.bottom, 16)
            Button("Close") { model.close() }.buttonStyle(PrimaryButtonStyle(secondary: true))
        }
    }
}
