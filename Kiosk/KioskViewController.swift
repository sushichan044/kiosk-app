import SwiftUI
import WebKit

enum KioskOrientation: String {
    case portrait
    case landscape

    var mask: UIInterfaceOrientationMask {
        self == .portrait ? .portrait : .landscapeRight
    }
}

final class KioskViewController: UIViewController, WKNavigationDelegate {
    private let defaults = UserDefaults.standard
    private var page: WKWebView?
    private var navigation: WKNavigation?
    private var pendingRequest: URL?
    private var reloadTimer: Timer?
    private var retryScheduled = false
    private var active = false
    private var showingSettings = false
    private var refreshSeconds: Int {
        let saved = defaults.integer(forKey: "refreshSeconds")
        return (15...86_400).contains(saved) ? saved : 300
    }
    private var pageURL: URL? {
        SettingsView.pageURL(from: defaults.string(forKey: "pageURL") ?? "")
    }

    private var orientation: KioskOrientation {
        KioskOrientation(rawValue: defaults.string(forKey: "orientation") ?? "") ?? .portrait
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        orientation.mask
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let taps = UITapGestureRecognizer(target: self, action: #selector(openSettings))
        taps.numberOfTapsRequired = 5
        view.addGestureRecognizer(taps)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutPage()
    }

    private func layoutPage() {
        guard let page else { return }
        let bounds = view.bounds
        // Use the laid-out bounds because scene geometry can lag during rotation.
        let windowIsLandscape = bounds.width > bounds.height
        let quarterTurn = windowIsLandscape != (orientation == .landscape)
        let rotation: CGFloat = quarterTurn ? (windowIsLandscape ? -.pi / 2 : .pi / 2) : 0
        page.bounds = CGRect(
            origin: .zero,
            size: quarterTurn
                ? CGSize(width: bounds.height, height: bounds.width)
                : bounds.size)
        page.center = CGPoint(x: bounds.midX, y: bounds.midY)
        page.transform = CGAffineTransform(rotationAngle: rotation)
    }

    private func applyOrientation() {
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientation.mask))
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
        layoutPage()
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active {
            guard !showingSettings else { return }
            if pageURL == nil {
                openSettings()
            } else {
                applyOrientation()
                if page == nil || reloadTimer == nil { loadPage() }
            }
        } else {
            reloadTimer?.invalidate()
            reloadTimer = nil
        }
    }

    @objc private func openSettings() {
        guard !showingSettings, presentedViewController == nil else { return }
        showingSettings = true
        reloadTimer?.invalidate()
        reloadTimer = nil
        let settings = SettingsView(
            address: defaults.string(forKey: "pageURL") ?? "",
            seconds: String(refreshSeconds),
            orientation: orientation,
            canCancel: pageURL != nil
        ) { [weak self] changes in
            guard let self else { return }
            if let changes {
                self.defaults.set(changes.url.absoluteString, forKey: "pageURL")
                self.defaults.set(changes.seconds, forKey: "refreshSeconds")
                self.defaults.set(changes.orientation.rawValue, forKey: "orientation")
            }
            self.dismiss(animated: true) {
                self.showingSettings = false
                self.applyOrientation()
                self.loadPage()
            }
        }
        let controller = UIHostingController(rootView: settings)
        controller.modalPresentationStyle = .fullScreen
        present(controller, animated: pageURL != nil)
    }

    private func loadPage() {
        guard active, !showingSettings, let url = pageURL else { return }
        let webView = page ?? makeWebView()
        pendingRequest = url
        navigation = webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        scheduleReload(after: TimeInterval(refreshSeconds))
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        if let scriptURL = Bundle.main.url(forResource: "PageMonitor", withExtension: "js"),
            let source = try? String(contentsOf: scriptURL, encoding: .utf8)
        {
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            )
            configuration.userContentController.add(PageFailureHandler(target: self), name: "pageFailure")
            configuration.userContentController.add(PageRecoveryHandler(target: self), name: "pageRecovery")
        }

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(webView)
        page = webView
        layoutPage()
        return webView
    }

    private func scheduleReload(after seconds: TimeInterval) {
        reloadTimer?.invalidate()
        retryScheduled = false
        reloadTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.loadPage() }
        }
    }

    private func retry() {
        guard active, !showingSettings else { return }
        scheduleReload(after: 5)
        retryScheduled = true
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let frame = action.targetFrame else {
            decisionHandler(.cancel)
            return
        }
        if !frame.isMainFrame {
            decisionHandler(.allow)
        } else if let pendingRequest, action.request.url == pendingRequest, action.navigationType == .other {
            self.pendingRequest = nil
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        guard response.isForMainFrame else {
            decisionHandler(.allow)
            return
        }
        let status = (response.response as? HTTPURLResponse)?.statusCode
        if let status, (500...599).contains(status) {
            decisionHandler(.cancel)
            retry()
        } else {
            let actualURL = response.response.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            let configuredURL = pageURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            var expectedURL = configuredURL
            expectedURL?.fragment = actualURL?.fragment
            decisionHandler(actualURL == expectedURL && response.canShowMIMEType ? .allow : .cancel)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation failed: WKNavigation!, withError error: Error) {
        handleFailure(failed, error: error)
    }

    func webView(_ webView: WKWebView, didFail failed: WKNavigation!, withError error: Error) {
        handleFailure(failed, error: error)
    }

    private func handleFailure(_ failed: WKNavigation?, error: Error) {
        guard let failed, failed === navigation else { return }
        let error = error as NSError
        guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled else { return }
        retry()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        retry()
    }

    fileprivate func pageReportedFailure() {
        // A series of failures must not continually postpone the retry.
        if (reloadTimer?.fireDate.timeIntervalSinceNow ?? .infinity) > 5 {
            retry()
        }
    }

    fileprivate func pageReportedRecovery() {
        guard active, !showingSettings, retryScheduled else { return }
        scheduleReload(after: TimeInterval(refreshSeconds))
    }
}

private final class PageFailureHandler: NSObject, WKScriptMessageHandler {
    weak var target: KioskViewController?

    init(target: KioskViewController) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        target?.pageReportedFailure()
    }
}

private final class PageRecoveryHandler: NSObject, WKScriptMessageHandler {
    weak var target: KioskViewController?

    init(target: KioskViewController) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        target?.pageReportedRecovery()
    }
}
