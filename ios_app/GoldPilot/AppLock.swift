import UIKit
import LocalAuthentication

/// Face ID / passcode lock. On by default; the switch is on the Accounts screen.
/// The dashboard key and the trade buttons are behind it, so a lost or borrowed phone cannot open them.
enum AppLock {
    private static let enabledKey = "faceIDLockEnabled"
    /// How long the app may sit in the background before it asks again.
    static let graceSeconds: TimeInterval = 30

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    /// Calls back on the main thread. A phone with no passcode cannot lock anything, so that counts as success.
    static func authenticate(_ done: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            DispatchQueue.main.async { done(true) }
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock GoldPilot") { ok, _ in
            DispatchQueue.main.async { done(ok) }
        }
    }
}

/// Full-screen cover shown while locked, and while the app is in the app switcher (so numbers are not visible there).
final class LockView: UIView {
    var onUnlock: (() -> Void)?
    private let button = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        let logo = UIImageView(image: UIImage(named: "LaunchLogo"))
        logo.contentMode = .scaleAspectFit
        logo.heightAnchor.constraint(equalToConstant: 72).isActive = true
        button.setTitle("Unlock", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        button.layer.cornerRadius = 10
        button.backgroundColor = UIColor(red: 0.80, green: 0.68, blue: 0.32, alpha: 1)
        button.setTitleColor(.black, for: .normal)
        button.addTarget(self, action: #selector(tap), for: .touchUpInside)
        button.heightAnchor.constraint(equalToConstant: 48).isActive = true
        button.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let stack = UIStackView(arrangedSubviews: [logo, button])
        stack.axis = .vertical
        stack.spacing = 24
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setButtonVisible(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setButtonVisible(_ v: Bool) { button.isHidden = !v }

    @objc private func tap() { onUnlock?() }
}
