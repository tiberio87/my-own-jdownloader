import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

// One window with the interface (or the setup), and above it, when needed, the lock screen or the cover that hides the content
// in the app switcher. Both are windows of their own, so they also cover sheets and dialogs of the page.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var lockWindow: UIWindow?
    private var coverWindow: UIWindow?
    private let root = RootViewController()
    // The lock screen asks for Face ID by itself once per return to the app; afterwards only its button asks (cancelling the system
    // dialog makes the app active again, which must not open the dialog again and again).
    private var promptOnActive = true

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
        if Lock.mustLock() { showLock(scene) }
        if let url = connectionOptions.urlContexts.first?.url { root.open(url) }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { root.open(url) }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        promptOnActive = true
        if Lock.mustLock(), let scene = scene as? UIWindowScene { showLock(scene) }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        hideCover()
        if let lock = lockWindow?.rootViewController as? LockViewController, promptOnActive {
            promptOnActive = false
            lock.unlock()
        }
        root.didBecomeActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        root.willResignActive()
        if AppSettings.hideContent, lockWindow == nil, let scene = scene as? UIWindowScene { showCover(scene) }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        Lock.didEnterBackground()
    }

    private func showLock(_ scene: UIWindowScene) {
        guard lockWindow == nil else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.rootViewController = LockViewController { [weak self] in
            self?.lockWindow?.isHidden = true
            self?.lockWindow = nil
            self?.root.didUnlock()
        }
        w.makeKeyAndVisible()
        lockWindow = w
    }

    private func showCover(_ scene: UIWindowScene) {
        guard coverWindow == nil else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 2
        w.rootViewController = CoverViewController()
        w.isHidden = false
        coverWindow = w
    }

    private func hideCover() {
        coverWindow?.isHidden = true
        coverWindow = nil
    }
}
