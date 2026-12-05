import Foundation

/// One saved bot: a name, its address. Its dashboard key is in the Keychain under Keychain.keyAccount(id).
struct Profile: Codable, Equatable {
    var id: String
    var name: String
    var address: String
}

/// The list of saved accounts and which one is open. Addresses and names are in UserDefaults; keys never are.
enum Accounts {
    private static let listKey = "accountsList"
    private static let activeIDKey = "activeAccountID"

    static var all: [Profile] {
        get {
            guard let d = UserDefaults.standard.data(forKey: listKey),
                  let l = try? JSONDecoder().decode([Profile].self, from: d) else { return [] }
            return l
        }
        set {
            if let d = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(d, forKey: listKey) }
        }
    }

    static var activeID: String? {
        get { UserDefaults.standard.string(forKey: activeIDKey) }
        set { UserDefaults.standard.set(newValue, forKey: activeIDKey) }
    }

    /// The open account (the first one when none was chosen or the chosen one was removed).
    static var active: Profile? {
        let l = all
        if let id = activeID, let p = l.first(where: { $0.id == id }) { return p }
        return l.first
    }

    static func activeKey() -> String? {
        guard let p = active else { return nil }
        return Keychain.readKey(account: Keychain.keyAccount(p.id))
    }

    static func newID() -> String { UUID().uuidString }

    /// Version 1 stored one address and one key. They become the account "Main".
    static func migrateIfNeeded() {
        guard all.isEmpty, let addr = AppConfig.savedAddress, !addr.isEmpty else { return }
        let p = Profile(id: "main", name: "Main", address: addr)
        if let k = Keychain.readKey(account: Keychain.legacyAccount) {
            Keychain.saveKey(k, account: Keychain.keyAccount(p.id))
            Keychain.deleteKey(account: Keychain.legacyAccount)
        }
        all = [p]
        activeID = p.id
    }

    static func save(_ p: Profile) {
        var l = all
        if let i = l.firstIndex(where: { $0.id == p.id }) { l[i] = p } else { l.append(p) }
        all = l
    }

    static func remove(_ id: String) {
        all = all.filter { $0.id != id }
        Keychain.deleteKey(account: Keychain.keyAccount(id))
        if activeID == id { activeID = all.first?.id }
    }
}
