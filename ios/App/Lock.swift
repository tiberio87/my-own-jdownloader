import LocalAuthentication
import SwiftUI
import UIKit

// App lock: Face ID / Touch ID / the passcode of the phone opens the app. It keeps casual eyes out (privacy), it does not encrypt
// anything. A fresh start is locked; being in the background for `lockAfter` minutes locks again.
enum Lock {
    static var locked = true
    private static var leftAt: Date?

    // The phone has a passcode (or Face ID / Touch ID) to ask for.
    static func available() -> Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    static func didEnterBackground() {
        leftAt = Date()
    }

    // The app comes to the front: does the lock screen have to cover it?
    static func mustLock() -> Bool {
        guard AppSettings.lock else { return false }
        if let leftAt, Date().timeIntervalSince(leftAt) >= Double(AppSettings.lockAfter * 60) { locked = true }
        leftAt = nil
        return locked
    }

    // Asks for Face ID / the passcode. nil = success, otherwise what to tell the user ('' = cancelled, nothing to complain about).
    static func prompt(_ reason: String) async -> String? {
        let context = LAContext()
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return nil
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .appCancel, .systemCancel: return ""
            case .biometryLockout: return "Too many attempts, try again later"
            case .passcodeNotSet: return "Set up a passcode in the iOS settings first"
            default: return "Could not unlock (\(error.localizedDescription))"
            }
        } catch {
            return "Could not unlock (\(error.localizedDescription))"
        }
    }
}

// The lock screen, in the look of the setup screen.
final class LockViewController: UIHostingController<LockView> {
    private let model = LockModel()

    init(onUnlock: @escaping () -> Void) {
        model.onUnlock = onUnlock
        super.init(rootView: LockView(model: model))
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    func unlock() { model.unlock() }
}

final class LockModel: ObservableObject {
    @Published var status = ""
    @Published var busy = false
    var onUnlock: () -> Void = {}

    func unlock() {
        guard !busy else { return }
        busy = true
        status = ""
        Task { @MainActor in
            let error = await Lock.prompt("Unlock My Own JD")
            busy = false
            if let error {
                status = error.isEmpty ? "Tap Unlock to try again" : error
            } else {
                Lock.locked = false
                onUnlock()
            }
        }
    }
}

struct LockView: View {
    @ObservedObject var model: LockModel

    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 0) {
                Brand(subtitle: "Locked")
                Button("Unlock") { model.unlock() }.buttonStyle(PrimaryButtonStyle()).frame(width: 220).disabled(model.busy)
                Text(model.status).font(.system(size: 13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 12)
            }
            .padding(24)
        }
    }
}

// What the app switcher shows when the content is hidden.
final class CoverViewController: UIHostingController<CoverView> {
    init() { super.init(rootView: CoverView()) }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }
}

struct CoverView: View {
    var body: some View {
        ZStack {
            AmbientBackground()
            Image("Logo").resizable().scaledToFit().frame(width: 96, height: 96)
        }
    }
}
