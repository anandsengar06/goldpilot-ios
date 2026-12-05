import UIKit

/// First-launch and settings screen: server address + dashboard key.
/// The address goes to UserDefaults; the key goes only to the Keychain.
final class SetupViewController: UIViewController, UITextFieldDelegate {
    var onDone: ((_ changed: Bool) -> Void)?
    var onForget: (() -> Void)?

    private let firstRun: Bool
    private let address = UITextField()
    private let key = UITextField()
    private let status = UILabel()
    private let hasKey = Keychain.readKey() != nil

    init(firstRun: Bool) {
        self.firstRun = firstRun
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "GoldPilot settings"
        view.backgroundColor = .black
        if !firstRun || hasKey {
            navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                                               target: self, action: #selector(cancel))
        }

        let intro = label(firstRun
            ? "Enter the bot's address and your dashboard key once. The key is kept in this iPhone's Keychain."
            : "Change the bot's address or key. Shake the phone, or hold two fingers on the screen, to come back here.",
            size: 15, color: UIColor(white: 0.75, alpha: 1))

        field(address, placeholder: AppConfig.defaultAddress)
        address.text = AppConfig.savedAddress ?? ""
        address.keyboardType = .URL
        address.textContentType = .URL

        field(key, placeholder: hasKey ? "Saved (leave empty to keep it)" : "Dashboard key")
        key.isSecureTextEntry = true
        key.textContentType = .password

        status.numberOfLines = 0
        status.font = .systemFont(ofSize: 14)
        status.textColor = UIColor(red: 0.95, green: 0.55, blue: 0.55, alpha: 1)

        let save = button("Save and open", filled: true, action: #selector(saveTapped))
        let forget = button("Forget saved key", filled: false, action: #selector(forgetTapped))
        forget.isHidden = !hasKey
        let reset = button("Use the default address", filled: false, action: #selector(resetAddress))

        let tip = label("Needs the Tailscale app switched on and signed in to the same account as the server.",
                        size: 13, color: UIColor(white: 0.55, alpha: 1))

        let stack = UIStackView(arrangedSubviews: [intro, label("Server address", size: 13, color: .lightGray), address,
                                                   label("Dashboard key", size: 13, color: .lightGray), key,
                                                   status, save, reset, forget, tip])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(20, after: intro)
        stack.setCustomSpacing(20, after: key)

        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -20),
            address.heightAnchor.constraint(equalToConstant: 46),
            key.heightAnchor.constraint(equalToConstant: 46),
            save.heightAnchor.constraint(equalToConstant: 50),
            reset.heightAnchor.constraint(equalToConstant: 44),
            forget.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    // MARK: - Actions

    @objc private func saveTapped() {
        guard let url = AppConfig.normalize(address.text ?? "") else {
            status.text = "That address does not look right. Example: \(AppConfig.defaultAddress)"
            return
        }
        let typed = (key.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty && !hasKey {
            status.text = "Type the dashboard key."
            return
        }
        if !typed.isEmpty && !Keychain.saveKey(typed) {
            status.text = "Could not save the key in the Keychain. Try again."
            return
        }
        AppConfig.savedAddress = url.absoluteString
        key.text = nil
        dismiss(animated: true) { self.onDone?(true) }
    }

    @objc private func cancel() {
        dismiss(animated: true) { self.onDone?(false) }
    }

    @objc private func resetAddress() {
        address.text = ""
    }

    @objc private func forgetTapped() {
        let a = UIAlertController(title: "Forget the key?",
                                  message: "The key and the dashboard's saved data on this iPhone are removed. You will need to type the key again.",
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Forget", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.onForget?()
            let next = SetupViewController(firstRun: true)
            next.onDone = self.onDone
            next.onForget = self.onForget
            self.navigationController?.setViewControllers([next], animated: true)
        })
        present(a, animated: true)
    }

    func textFieldShouldReturn(_ tf: UITextField) -> Bool {
        if tf === address { key.becomeFirstResponder() } else { saveTapped() }
        return true
    }

    // MARK: - Small builders

    private func label(_ t: String, size: CGFloat, color: UIColor) -> UILabel {
        let l = UILabel()
        l.text = t
        l.numberOfLines = 0
        l.font = .systemFont(ofSize: size)
        l.textColor = color
        return l
    }

    private func field(_ f: UITextField, placeholder: String) {
        f.delegate = self
        f.borderStyle = .none
        f.backgroundColor = UIColor(white: 0.12, alpha: 1)
        f.textColor = .white
        f.layer.cornerRadius = 8
        f.autocapitalizationType = .none
        f.autocorrectionType = .no
        f.spellCheckingType = .no
        f.clearButtonMode = .whileEditing
        f.attributedPlaceholder = NSAttributedString(string: placeholder,
                                                     attributes: [.foregroundColor: UIColor(white: 0.45, alpha: 1)])
        f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        f.leftViewMode = .always
    }

    private func button(_ t: String, filled: Bool, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(t, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 17, weight: filled ? .semibold : .regular)
        b.layer.cornerRadius = 10
        if filled {
            b.backgroundColor = UIColor(red: 0.80, green: 0.68, blue: 0.32, alpha: 1)
            b.setTitleColor(.black, for: .normal)
        } else {
            b.setTitleColor(UIColor(white: 0.85, alpha: 1), for: .normal)
        }
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }
}
