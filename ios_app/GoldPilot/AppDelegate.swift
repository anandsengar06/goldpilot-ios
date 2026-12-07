import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var cover: LockView?
    private var locked = false
    private var leftAt: Date?
    private var authenticating = false
    private var prompted = false

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = ShakeWindow(windowScene: ws)
        w.overrideUserInterfaceStyle = .dark
        w.backgroundColor = .black
        w.rootViewController = WebViewController()
        w.makeKeyAndVisible()
        window = w
        if AppLock.enabled { locked = true; showCover() }   // asks at every fresh launch
    }

    // MARK: - Lock

    private func showCover() {
        guard let w = window else { return }
        if cover == nil {
            let c = LockView(frame: w.bounds)
            c.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            c.onUnlock = { [weak self] in self?.askNow() }
            cover = c
        }
        guard let c = cover else { return }
        c.frame = w.bounds
        if c.superview == nil { w.addSubview(c) }
        w.bringSubviewToFront(c)
    }

    private func hideCover() {
        cover?.removeFromSuperview()
        cover = nil
    }

    private func askNow() {
        guard !authenticating else { return }
        authenticating = true
        cover?.setButtonVisible(false)
        AppLock.authenticate { [weak self] ok in
            guard let self = self else { return }
            self.authenticating = false
            if ok {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.locked = false
                self.hideCover()
            } else {
                self.cover?.setButtonVisible(true)   // cancelled: wait for a tap on Unlock
            }
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // Hide the numbers in the app switcher. Not while the Face ID sheet itself is up.
        if AppLock.enabled && !authenticating { showCover() }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        leftAt = Date()
        prompted = false
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        guard AppLock.enabled else { return }
        if let t = leftAt, Date().timeIntervalSince(t) < AppLock.graceSeconds { return }
        locked = true
        prompted = false
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        guard AppLock.enabled else { locked = false; hideCover(); return }
        if locked {
            showCover()
            if !prompted && !authenticating { prompted = true; askNow() }
        } else {
            hideCover()
        }
    }
}

/// Shaking the phone opens the app's settings (address and key) from anywhere.
final class ShakeWindow: UIWindow {
    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake, let vc = rootViewController as? WebViewController {
            vc.openSettings()
        }
        super.motionEnded(motion, with: event)
    }
}
