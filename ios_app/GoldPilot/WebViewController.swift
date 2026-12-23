import UIKit
import WebKit

/// Full-screen dashboard. Auth: the key from the Keychain is put into the dashboard's own cookie
/// ("fxdash") before the page loads, so the key never appears in a URL. If the server still answers
/// 404 (cookie not taken), it retries ONCE with ?k= (the dashboard then sets the cookie itself) and
/// strips ?k= from the history afterwards. A second 404 means the key is wrong.
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate,
                                WKDownloadDelegate, UIGestureRecognizerDelegate {

    private var webView: WKWebView!
    private let refresh = UIRefreshControl()
    private let overlay = MessageOverlay()
    private var base: URL?
    private var triedQueryFallback = false
    private var usedQueryFallback = false
    private var downloadFiles: [ObjectIdentifier: URL] = [:]
    private var settingsOpen = false
    private let pill = UIButton(type: .system)
    private let snapView = UIImageView()
    private let banner = UILabel()
    private var slowWork: DispatchWorkItem?
    private var lastSeenText = ""
    private var networkDown = false

    // d948: the strip behind the clock and battery takes the page's own colour (its <meta name="theme-color">),
    // so the light theme no longer has a black bar on top; the clock text turns dark on a light page.
    private var themeObs: NSKeyValueObservation?
    private var lightPage = false
    override var preferredStatusBarStyle: UIStatusBarStyle { lightPage ? .darkContent : .lightContent }

    private func applyPageColour(_ c: UIColor?) {
        let col = c ?? .black
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        col.getRed(&r, green: &g, blue: &b, alpha: &a)
        lightPage = (0.299 * r + 0.587 * g + 0.114 * b) > 0.6
        view.backgroundColor = col
        webView.backgroundColor = col
        webView.scrollView.backgroundColor = col
        setNeedsStatusBarAppearanceUpdate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()             // keeps localStorage (theme, tabs, filters) between launches
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []   // trade sounds play without a tap
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        // A light tap from the phone's haptic motor when a button on the page is pressed.
        cfg.userContentController.add(HapticBridge(), name: "haptic")
        // The page shows the account name in its own header and asks for the account list through this.
        cfg.userContentController.add(AccountsBridge(self), name: "accounts")
        cfg.userContentController.addUserScript(WKUserScript(source: HapticBridge.js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.bounces = true              // needed for pull-to-refresh (vertical only)
        webView.customUserAgent = nil
        themeObs = webView.observe(\.themeColor, options: [.initial, .new]) { [weak self] wv, _ in
            DispatchQueue.main.async { self?.applyPageColour(wv.themeColor) }
        }
        if #available(iOS 16.4, *) { webView.isInspectable = false }

        refresh.tintColor = UIColor(white: 0.8, alpha: 1)
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        // Two fingers held on the screen for a second also opens settings (shake does too).
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        lp.numberOfTouchesRequired = 2
        lp.minimumPressDuration = 1.0
        lp.cancelsTouchesInView = false
        lp.delegate = self
        webView.addGestureRecognizer(lp)

        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        // The page pads the bottom and sides itself (viewport-fit=cover); it has no top inset, so the
        // web view starts under the status bar / notch.
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])

        // The last screen seen, shown at once while the live page loads (marked as old).
        snapView.translatesAutoresizingMaskIntoConstraints = false
        snapView.contentMode = .scaleAspectFill      // the old picture keeps its shape if the phone is turned sideways
        snapView.clipsToBounds = true
        snapView.isUserInteractionEnabled = true      // taps on the old picture do nothing
        snapView.isHidden = true
        view.addSubview(snapView)
        NSLayoutConstraint.activate([
            snapView.topAnchor.constraint(equalTo: webView.topAnchor),
            snapView.bottomAnchor.constraint(equalTo: webView.bottomAnchor),
            snapView.leadingAnchor.constraint(equalTo: webView.leadingAnchor),
            snapView.trailingAnchor.constraint(equalTo: webView.trailingAnchor),
        ])
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.font = .systemFont(ofSize: 12, weight: .semibold)
        banner.textColor = UIColor(red: 0.80, green: 0.68, blue: 0.32, alpha: 1)
        banner.backgroundColor = UIColor(white: 0.08, alpha: 0.95)
        snapView.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: snapView.topAnchor),
            banner.leadingAnchor.constraint(equalTo: snapView.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: snapView.trailingAnchor),
            banner.heightAnchor.constraint(equalToConstant: 26),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(saveSnapshot),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        // Coming back from the Tailscale app: try again by itself if the last try failed for lack of a connection.
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)

        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.isHidden = true
        overlay.onRetry = { [weak self] in self?.start() }
        overlay.onSettings = { [weak self] in self?.openSettings() }
        overlay.onTailscale = { UIApplication.shared.open(URL(string: "tailscale://")!) }
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // The name of the open account, bottom left. Tap it to switch accounts.
        pill.setTitleColor(.white, for: .normal)
        pill.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        pill.backgroundColor = UIColor(white: 0.12, alpha: 0.92)
        pill.layer.cornerRadius = 14
        pill.layer.borderWidth = 1
        pill.layer.borderColor = UIColor(white: 0.3, alpha: 1).cgColor
        pill.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        pill.addTarget(self, action: #selector(pillTapped), for: .touchUpInside)
        // The account button used to float over the page and covered numbers; it now lives in the page's header (see pushAccount).
        updatePill()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if base == nil { start() }
    }

    // MARK: - Loading

    /// (Re)loads the dashboard from the saved address and key; asks for them when missing.
    func start() {
        overlay.isHidden = true
        networkDown = false
        Accounts.migrateIfNeeded()
        updatePill()
        guard let prof = Accounts.active else {
            openSettings(firstRun: true)
            return
        }
        guard let b = AppConfig.normalize(prof.address), let key = Accounts.activeKey() else {
            openSettings(firstRun: true, editing: prof)
            return
        }
        base = b
        triedQueryFallback = false
        usedQueryFallback = false
        if webView.url == nil { showSnapshot(for: prof) }
        guard let props = AppConfig.cookieProperties(base: b, key: key),
              let cookie = HTTPCookie(properties: props) else {
            load(AppConfig.startURL(base: b, key: key, withKeyInQuery: true))
            return
        }
        webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { [weak self] in
            self?.load(b)
        }
    }

    // MARK: - Last-seen picture

    private func snapURL(_ id: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("snap-\(id).jpg")
    }

    private func showSnapshot(for p: Profile) {
        let u = snapURL(p.id)
        guard let data = try? Data(contentsOf: u), let img = UIImage(data: data) else {
            snapView.isHidden = true
            return
        }
        let when = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
        let f = DateFormatter()
        f.dateFormat = "d MMM, HH:mm"
        lastSeenText = "Last seen \(f.string(from: when))"
        snapView.image = img
        banner.text = "  \(lastSeenText) \u{00B7} updating\u{2026}"
        snapView.isHidden = false
        slowWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, !self.snapView.isHidden else { return }
            self.banner.text = "  \(self.lastSeenText) \u{00B7} still connecting. Is Tailscale on?"
        }
        slowWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: w)
    }

    private func hideSnapshot() {
        slowWork?.cancel()
        snapView.isHidden = true
    }

    /// Keeps a small picture of the live page when the app goes to the background, for the next start.
    @objc private func saveSnapshot() {
        guard let prof = Accounts.active, snapView.isHidden, overlay.isHidden,
              webView.url != nil, presentedViewController == nil else { return }
        let cfg = WKSnapshotConfiguration()
        cfg.snapshotWidth = 700
        let dest = snapURL(prof.id)
        webView.takeSnapshot(with: cfg) { image, _ in
            guard let image = image, let data = image.jpegData(compressionQuality: 0.7) else { return }
            try? data.write(to: dest, options: .atomic)
        }
    }

    private func load(_ url: URL) {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        webView.load(req)
    }

    @objc private func becameActive() {
        if networkDown && !overlay.isHidden && presentedViewController == nil { start() }
    }

    @objc private func pulled() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if webView.url == nil || !overlay.isHidden { start() } else { webView.reload() }
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        if g.state == .began { openSettings() }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // MARK: - Settings

    func openSettings(firstRun: Bool = false, editing: Profile? = nil) {
        guard !settingsOpen else { return }
        settingsOpen = true
        let done: (Bool) -> Void = { [weak self] changed in
            guard let self = self else { return }
            self.settingsOpen = false
            self.updatePill()
            if changed || self.webView.url == nil { self.start() }
        }
        let removed: (Profile) -> Void = { [weak self] p in
            try? FileManager.default.removeItem(at: self?.snapURL(p.id) ?? URL(fileURLWithPath: "/dev/null"))
            self?.clearData(for: p.address)
        }
        let root: UIViewController
        if Accounts.all.isEmpty || editing != nil {
            let s = SetupViewController(profile: editing, firstRun: firstRun || Accounts.all.isEmpty)
            s.onDone = done
            s.onRemoved = removed
            root = s
        } else {
            let a = AccountsViewController(style: .insetGrouped)
            a.onDone = done
            a.onRemoved = removed
            root = a
        }
        let nav = UINavigationController(rootViewController: root)
        nav.modalPresentationStyle = .fullScreen
        nav.overrideUserInterfaceStyle = .dark
        (presentedViewController ?? self).present(nav, animated: true)
    }

    /// Tells the page which account is open, so its header can show the name.
    private func pushAccount() {
        let name = Accounts.active?.name ?? ""
        guard let data = try? JSONSerialization.data(withJSONObject: [name], options: []),
              let arr = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__gpAcct=\(arr)[0];if(window.gpAcctChanged)window.gpAcctChanged();", completionHandler: nil)
    }

    fileprivate func showAccountSheet() { pillTapped() }

    private func updatePill() {
        pushAccount()
        if let p = Accounts.active {
            pill.setTitle(p.name + " \u{25BE}", for: .normal)
            pill.isHidden = false
        } else {
            pill.isHidden = true
        }
    }

    @objc private func pillTapped() {
        guard presentedViewController == nil else { return }
        let sheet = UIAlertController(title: "Switch account", message: nil, preferredStyle: .actionSheet)
        for p in Accounts.all {
            let on = p.id == Accounts.active?.id
            sheet.addAction(UIAlertAction(title: (on ? "\u{2713} " : "") + p.name, style: .default) { [weak self] _ in
                if !on {
                    UISelectionFeedbackGenerator().selectionChanged()
                    Accounts.activeID = p.id
                    self?.start()
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "Add or manage accounts\u{2026}", style: .default) { [weak self] _ in
            self?.openSettings()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = pill
        sheet.popoverPresentationController?.sourceRect = pill.bounds
        present(sheet, animated: true)
    }

    /// Remove the page's saved data (theme, filters, cookie) for one bot's address from this phone.
    private func clearData(for address: String) {
        guard let host = AppConfig.normalize(address)?.host else { return }
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let mine = records.filter { $0.displayName.contains(host) }
            store.removeData(ofTypes: types, for: mine) { }
        }
        if Accounts.all.isEmpty {
            webView.loadHTMLString("<html><body style='background:#000'></body></html>", baseURL: nil)
            base = nil
        }
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload { decisionHandler(.download); return }
        guard let url = action.request.url, let b = base else { decisionHandler(.allow); return }
        if url.scheme == "about" || url.scheme == "blob" || url.scheme == "data" {
            decisionHandler(.allow); return
        }
        if AppConfig.isSameServer(url, base: b) { decisionHandler(.allow); return }
        // Anything else (t.me, claude.ai, tradingview...) opens outside the app.
        if action.navigationType == .linkActivated || action.targetFrame == nil || action.targetFrame?.isMainFrame == true {
            UIApplication.shared.open(url)
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)   // sub-frames / resources from CDNs (chart library) load normally
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !response.canShowMIMEType { decisionHandler(.download); return }
        guard response.isForMainFrame, let http = response.response as? HTTPURLResponse else {
            decisionHandler(.allow); return
        }
        if http.statusCode == 404 {
            decisionHandler(.cancel)
            if !triedQueryFallback, let b = base, let key = Accounts.activeKey() {
                triedQueryFallback = true
                usedQueryFallback = true
                load(AppConfig.startURL(base: b, key: key, withKeyInQuery: true))
            } else {
                endRefreshing()
                hideSnapshot()
                overlay.show(title: "Key not accepted",
                             text: "The bot answered, but it did not accept the saved dashboard key.\n\nOpen Settings and type the key again (it is DASHBOARD_KEY in the bot's .env).",
                             showRetry: true)
            }
            return
        }
        if http.statusCode >= 500 {
            decisionHandler(.cancel)
            endRefreshing()
            hideSnapshot()
            overlay.show(title: "The bot answered with an error (\(http.statusCode))",
                         text: "The server is up but the dashboard page could not be served. Try again in a minute.",
                         showRetry: true)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endRefreshing()
        pushAccount()
        overlay.isHidden = true
        hideSnapshot()
        if usedQueryFallback {
            usedQueryFallback = false
            webView.evaluateJavaScript(AppConfig.stripKeyJS, completionHandler: nil)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        endRefreshing()
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }   // our own cancel / a new load
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }                 // frame load interrupted (download)
        hideSnapshot()
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        let offline = ns.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut,
                                                       NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost,
                                                       NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed].contains(ns.code)
        networkDown = offline
        overlay.show(title: offline ? "No connection to the bot" : "Cannot reach the bot",
                     text: offline
                        ? "Your phone cannot reach the bot's private address.\n\n1. Open Tailscale and check it says Connected.\n2. Come back here: the app tries again by itself.\n\nIf Tailscale is fine, the bot's server may be down."
                        : "Check that the Tailscale app is on and connected, then tap Retry.\n\n(\(ns.localizedDescription))",
                     showRetry: true, showTailscale: offline)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        start()
    }

    private func endRefreshing() {
        if refresh.isRefreshing { refresh.endRefreshing() }
    }

    // MARK: - JavaScript dialogs (the page uses confirm() before removing channels)

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        presentOrRun(a) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        presentOrRun(a) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        presentOrRun(a) { completionHandler(nil) }
    }

    private func presentOrRun(_ a: UIAlertController, fallback: () -> Void) {
        guard presentedViewController == nil, view.window != nil else { fallback(); return }
        present(a, animated: true)
    }

    /// target=_blank links: same server -> load here, otherwise Safari.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if let b = base, AppConfig.isSameServer(url, base: b) { webView.load(action.request) }
            else { UIApplication.shared.open(url) }
        }
        return nil
    }

    // MARK: - Downloads (CSV exports, saved images) -> share sheet

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = suggestedFilename.isEmpty ? "goldpilot-download" : suggestedFilename
        let dest = dir.appendingPathComponent(name)
        downloadFiles[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let f = downloadFiles.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let share = UIActivityViewController(activityItems: [f], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        (presentedViewController ?? self).present(share, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadFiles.removeValue(forKey: ObjectIdentifier(download))
    }
}

/// Native "Cannot reach the bot" / "Key not accepted" screen with Retry and Settings.
final class MessageOverlay: UIView {
    var onRetry: (() -> Void)?
    var onSettings: (() -> Void)?
    var onTailscale: (() -> Void)?
    private let tailscale = UIButton(type: .system)
    private let logo = UIImageView(image: UIImage(named: "LaunchLogo"))
    private let title = UILabel()
    private let body = UILabel()
    private let retry = UIButton(type: .system)
    private let settings = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        logo.contentMode = .scaleAspectFit
        logo.heightAnchor.constraint(equalToConstant: 72).isActive = true
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = .white
        title.textAlignment = .center
        title.numberOfLines = 0
        body.font = .systemFont(ofSize: 15)
        body.textColor = UIColor(white: 0.75, alpha: 1)
        body.textAlignment = .center
        body.numberOfLines = 0
        style(retry, "Retry", filled: true)
        style(settings, "Settings", filled: false)
        style(tailscale, "Open Tailscale", filled: false)
        tailscale.isHidden = true
        tailscale.addTarget(self, action: #selector(tapTailscale), for: .touchUpInside)
        retry.addTarget(self, action: #selector(tapRetry), for: .touchUpInside)
        settings.addTarget(self, action: #selector(tapSettings), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [logo, title, body, tailscale, retry, settings])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -32),
            retry.heightAnchor.constraint(equalToConstant: 48),
            settings.heightAnchor.constraint(equalToConstant: 48),
            tailscale.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func style(_ b: UIButton, _ t: String, filled: Bool) {
        b.setTitle(t, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        b.layer.cornerRadius = 10
        if filled {
            b.backgroundColor = UIColor(red: 0.80, green: 0.68, blue: 0.32, alpha: 1)
            b.setTitleColor(.black, for: .normal)
        } else {
            b.layer.borderWidth = 1
            b.layer.borderColor = UIColor(white: 0.4, alpha: 1).cgColor
            b.setTitleColor(.white, for: .normal)
        }
    }

    /// On a phone turned sideways there is no room for the logo.
    override func layoutSubviews() {
        super.layoutSubviews()
        logo.isHidden = bounds.height < 500
    }

    func show(title t: String, text: String, showRetry: Bool, showTailscale: Bool = false) {
        tailscale.isHidden = !showTailscale
        title.text = t
        body.text = text
        retry.isHidden = !showRetry
        isHidden = false
    }

    @objc private func tapRetry() { onRetry?() }
    @objc private func tapSettings() { onSettings?() }
    @objc private func tapTailscale() { onTailscale?() }
}

/// Receives "a button was pressed" from the page and answers with a light tap. At most one every 60 ms.
final class HapticBridge: NSObject, WKScriptMessageHandler {
    private let gen = UIImpactFeedbackGenerator(style: .light)
    private var last = Date.distantPast
    static let js = """
    document.addEventListener('click', function (e) {
      var t = e.target && e.target.closest ? e.target.closest('button, [data-do], .sw, select, summary') : null;
      if (t && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.haptic) {
        window.webkit.messageHandlers.haptic.postMessage('tap');
      }
    }, true);
    """

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        let now = Date()
        guard now.timeIntervalSince(last) > 0.06 else { return }
        last = now
        gen.impactOccurred()
    }
}

/// The page's account chip was tapped: open the account list.
final class AccountsBridge: NSObject, WKScriptMessageHandler {
    private weak var vc: WebViewController?
    init(_ vc: WebViewController) { self.vc = vc }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        DispatchQueue.main.async { [weak self] in self?.vc?.showAccountSheet() }
    }
}
