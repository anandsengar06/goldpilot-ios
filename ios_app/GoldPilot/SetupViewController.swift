import UIKit

/// Add or edit one account: a name, the bot's address and its dashboard key.
/// Name and address go to UserDefaults (through Accounts); the key goes only to the Keychain.
final class SetupViewController: UIViewController, UITextFieldDelegate {
    var onDone: ((_ changed: Bool) -> Void)?
    var onRemoved: ((_ profile: Profile) -> Void)?

    private let profile: Profile?
    private let firstRun: Bool
    private let nameField = UITextField()
    private let address = UITextField()
    private let key = UITextField()
    private let status = UILabel()

    private var hasKey: Bool {
        guard let p = profile else { return false }
        return Keychain.readKey(account: Keychain.keyAccount(p.id)) != nil
    }

    init(profile: Profile?, firstRun: Bool) {
        self.profile = profile
        self.firstRun = firstRun
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = profile == nil ? "Add account" : "Edit account"
        view.backgroundColor = .black
        if !firstRun && navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                                               target: self, action: #selector(cancel))
        }

        let intro = label(firstRun
            ? "Enter a name, the bot's address and your dashboard key once. The key is kept in this iPhone's Keychain."
            : "Each account is one bot. Its key stays in this iPhone's Keychain. Shake the phone, or tap the name at the bottom left, to switch accounts.",
            size: 15, color: UIColor(white: 0.75, alpha: 1))

        field(nameField, placeholder: "Name, for example Main demo")
        nameField.text = profile?.name
        nameField.autocapitalizationType = .words

        field(address, placeholder: "Address, for example 100.x.x.x:8788")
        address.text = profile?.address ?? ""
        address.keyboardType = .URL
        address.textContentType = .URL

        field(key, placeholder: hasKey ? "Saved (leave empty to keep it)" : "Dashboard key")
        key.isSecureTextEntry = true
        key.textContentType = .password

        status.numberOfLines = 0
        status.font = .systemFont(ofSize: 14)
        status.textColor = UIColor(red: 0.95, green: 0.55, blue: 0.55, alpha: 1)

        let save = button("Save and open", filled: true, action: #selector(saveTapped))
        let remove = button("Remove this account", filled: false, action: #selector(removeTapped))
        remove.isHidden = profile == nil

        let tip = label("Needs the Tailscale app switched on and signed in to the same account as the server.",
                        size: 13, color: UIColor(white: 0.55, alpha: 1))

        let stack = UIStackView(arrangedSubviews: [intro,
                                                   label("Name", size: 13, color: .lightGray), nameField,
                                                   label("Server address", size: 13, color: .lightGray), address,
                                                   label("Dashboard key", size: 13, color: .lightGray), key,
                                                   status, save, remove, tip])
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
            nameField.heightAnchor.constraint(equalToConstant: 46),
            address.heightAnchor.constraint(equalToConstant: 46),
            key.heightAnchor.constraint(equalToConstant: 46),
            save.heightAnchor.constraint(equalToConstant: 50),
            remove.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    // MARK: - Actions

    /// Closes the whole settings stack (it is shown as one modal navigation controller).
    private func finish(_ changed: Bool) {
        let top: UIViewController = navigationController ?? self
        top.dismiss(animated: true) { self.onDone?(changed) }
    }

    @objc private func saveTapped() {
        guard let url = AppConfig.normalize(address.text ?? "") else {
            status.text = "That address does not look right. Example: 100.x.x.x:8788"
            return
        }
        let typed = (key.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty && !hasKey {
            status.text = "Type the dashboard key."
            return
        }
        let id = profile?.id ?? Accounts.newID()
        if !typed.isEmpty && !Keychain.saveKey(typed, account: Keychain.keyAccount(id)) {
            status.text = "Could not save the key in the Keychain. Try again."
            return
        }
        var name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = url.host ?? "Account" }
        Accounts.save(Profile(id: id, name: name, address: url.absoluteString))
        Accounts.activeID = id
        key.text = nil
        finish(true)
    }

    @objc private func cancel() {
        finish(false)
    }

    @objc private func removeTapped() {
        guard let p = profile else { return }
        let a = UIAlertController(title: "Remove \(p.name)?",
                                  message: "Its key and the dashboard's saved data for this bot are removed from this iPhone. The bot itself is not touched.",
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            Accounts.remove(p.id)
            self.onRemoved?(p)
            self.finish(true)
        })
        present(a, animated: true)
    }

    func textFieldShouldReturn(_ tf: UITextField) -> Bool {
        if tf === nameField { address.becomeFirstResponder() }
        else if tf === address { key.becomeFirstResponder() }
        else { saveTapped() }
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
