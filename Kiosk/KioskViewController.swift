import SwiftUI
import WebKit

extension KioskOrientation {
    fileprivate var mask: UIInterfaceOrientationMask {
        self == .portrait ? .portrait : .landscapeRight
    }
}

final class KioskViewController: UIViewController {
    private var settings = KioskSettings()
    private let scheduler = ReloadScheduler()
    private var page: WKWebView?
    private var navigation: WKNavigation?
    private var pendingRequest: URL?
    private var active = false
    private var showingSettings = false
    private var canLoad: Bool { active && !showingSettings }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        settings.orientation.mask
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
        let quarterTurn = windowIsLandscape != (settings.orientation == .landscape)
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
        setNeedsUpdateOfSupportedInterfaceOrientations()
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: settings.orientation.mask))
        layoutPage()
    }

    func setActive(_ active: Bool) {
        guard self.active != active else { return }
        self.active = active
        guard active else {
            scheduler.cancel()
            return
        }
        resumeDisplay()
    }

    private func resumeDisplay() {
        guard canLoad else { return }
        guard settings.url != nil else {
            openSettings()
            return
        }
        applyOrientation()
        loadPage()
    }

    @objc private func openSettings() {
        guard canLoad, presentedViewController == nil else { return }
        showingSettings = true
        scheduler.cancel()
        let form = SettingsView(settings: settings) { [weak self] changes in
            guard let self else { return }
            if let changes {
                changes.save()
                self.settings = changes
            }
            dismiss(animated: true) {
                self.showingSettings = false
                self.resumeDisplay()
            }
        }
        let controller = UIHostingController(rootView: form)
        controller.modalPresentationStyle = .fullScreen
        present(controller, animated: settings.url != nil)
    }

    private func loadPage() {
        guard canLoad, let url = settings.url else { return }
        let webView = page ?? makeWebView()
        pendingRequest = url
        navigation = webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        scheduleRefresh()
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
            let handler = PageMonitorHandler(target: self)
            for event in PageEvent.allCases {
                configuration.userContentController.add(handler, name: event.rawValue)
            }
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

    private func scheduleRefresh() {
        scheduler.schedule(after: settings.refreshSeconds) { [weak self] in self?.loadPage() }
    }

    private func retry() {
        guard canLoad else { return }
        scheduler.retry { [weak self] in self?.loadPage() }
    }
}

extension KioskViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let frame = action.targetFrame else { return .cancel }
        guard frame.isMainFrame else { return .allow }
        guard let pendingRequest, action.request.url == pendingRequest, action.navigationType == .other else {
            return .cancel
        }
        self.pendingRequest = nil
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async
        -> WKNavigationResponsePolicy
    {
        guard response.isForMainFrame else { return .allow }
        if let http = response.response as? HTTPURLResponse, (500...599).contains(http.statusCode) {
            retry()
            return .cancel
        }
        guard response.canShowMIMEType, let url = response.response.url else { return .cancel }
        return settings.allowsMainDocument(url) ? .allow : .cancel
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

    fileprivate func handle(_ event: PageEvent) {
        guard canLoad else { return }
        switch event {
        case .pageFailure: retry()
        case .pageRecovery:
            if scheduler.isRetrying { scheduleRefresh() }
        }
    }
}

private enum PageEvent: String, CaseIterable {
    case pageFailure, pageRecovery
}

private final class PageMonitorHandler: NSObject, WKScriptMessageHandler {
    private weak var target: KioskViewController?

    init(target: KioskViewController) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let event = PageEvent(rawValue: message.name) else { return }
        target?.handle(event)
    }
}
