import UIKit

/// The list of saved accounts. Tap one to open it; the (i) button edits or removes it; + adds another.
final class AccountsViewController: UITableViewController {
    var onDone: ((_ changed: Bool) -> Void)?
    var onRemoved: ((_ profile: Profile) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Accounts"
        view.backgroundColor = .black
        tableView.backgroundColor = .black
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func numberOfSections(in tv: UITableView) -> Int { 2 }

    override func tableView(_ tv: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? Accounts.all.count : 1
    }

    override func tableView(_ tv: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 {
            return "Asks for Face ID (or your passcode) when the app opens, and when you come back after 30 seconds away."
        }
        return "Tap an account to open it. Tap (i) to rename, change its key or remove it. Tap + to add another bot."
    }

    @objc private func lockChanged(_ s: UISwitch) { AppLock.enabled = s.isOn }

    override func tableView(_ tv: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        if ip.section == 1 {
            let c = tv.dequeueReusableCell(withIdentifier: "c", for: ip)
            var cfg = c.defaultContentConfiguration()
            cfg.text = "Lock with Face ID"
            cfg.textProperties.color = .white
            c.contentConfiguration = cfg
            c.backgroundColor = UIColor(white: 0.1, alpha: 1)
            c.accessoryType = .none
            c.selectionStyle = .none
            let sw = UISwitch()
            sw.isOn = AppLock.enabled
            sw.onTintColor = UIColor(red: 0.80, green: 0.68, blue: 0.32, alpha: 1)
            sw.addTarget(self, action: #selector(lockChanged(_:)), for: .valueChanged)
            c.accessoryView = sw
            return c
        }
        let cell = tv.dequeueReusableCell(withIdentifier: "c", for: ip)
        cell.accessoryView = nil
        cell.selectionStyle = .default
        let p = Accounts.all[ip.row]
        let on = p.id == Accounts.active?.id
        var cfg = cell.defaultContentConfiguration()
        cfg.text = (on ? "✓ " : "") + p.name
        cfg.secondaryText = p.address
        cfg.textProperties.color = on ? UIColor(red: 0.80, green: 0.68, blue: 0.32, alpha: 1) : .white
        cfg.secondaryTextProperties.color = UIColor(white: 0.55, alpha: 1)
        cell.contentConfiguration = cfg
        cell.backgroundColor = UIColor(white: 0.1, alpha: 1)
        cell.accessoryType = .detailButton
        return cell
    }

    override func tableView(_ tv: UITableView, didSelectRowAt ip: IndexPath) {
        tv.deselectRow(at: ip, animated: true)
        guard ip.section == 0 else { return }
        Accounts.activeID = Accounts.all[ip.row].id
        dismiss(animated: true) { self.onDone?(true) }
    }

    override func tableView(_ tv: UITableView, accessoryButtonTappedForRowWith ip: IndexPath) {
        openEditor(Accounts.all[ip.row])
    }

    @objc private func add() { openEditor(nil) }

    @objc private func done() {
        dismiss(animated: true) { self.onDone?(false) }
    }

    private func openEditor(_ p: Profile?) {
        let s = SetupViewController(profile: p, firstRun: false)
        s.onDone = onDone
        s.onRemoved = onRemoved
        navigationController?.pushViewController(s, animated: true)
    }
}
