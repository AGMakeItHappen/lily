import AppKit
import SwiftUI
import WebKit

/// A web page inside the app.
struct WebPane: NSViewRepresentable {
    let url: URL
    /// Links that open a new window stay here for these sites and their sign-in pages; others go to the browser.
    var ownHosts: [String] = []
    var onAddress: (URL?) -> Void = { _ in }
    /// Which panel this is, for the note it shows after sending its sign-in to the browser.
    var signIn: String?
    /// Keeps the light or dark of the Mac instead of the theme around it.
    var keepsOwnLook = false

    func makeCoordinator() -> Coordinator { Coordinator(ownHosts: ownHosts, signIn: signIn, onAddress: onAddress) }

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        if keepsOwnLook { view.appearance = NSApp.effectiveAppearance }
        view.uiDelegate = context.coordinator
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        context.coordinator.requested = url
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if context.coordinator.requested != url {
            context.coordinator.requested = url
            view.load(URLRequest(url: url))
        }
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil) // Stops a playing video.
    }

    @MainActor
    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate, WKDownloadDelegate {
        var requested: URL?
        private let ownHosts: [String]
        private let onAddress: (URL?) -> Void

        private let signIn: String?
        /// Replaced in tests.
        static var openInBrowser: (URL) -> Void = { NSWorkspace.shared.open($0) }
        private var lastSent = Date.distantPast

        private func isOwn(_ host: String) -> Bool { ownHosts.contains { host == $0 || host.hasSuffix("." + $0) } }

        /// Hands a sign-in to the browser. What opens there is the panel's ordinary page, never the half-finished sign-in address.
        private func send(_ url: URL?, asked: Bool, from view: WKWebView) -> Bool {
            guard let signIn, let url, SignIn.isPage(url), let page = requested else { return false }
            // Pages also check for a sign-in by themselves, so it takes a click or key just before.
            let quiet = [CGEventType.leftMouseUp, .keyDown].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 99
            guard asked || quiet < 3 else { return false }
            if Date().timeIntervalSince(lastSent) > 2 {
                lastSent = Date()
                Coordinator.openInBrowser(page)
                SignInNotes.shared.shown[signIn] = .init(page: page)
            }
            return true
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if action.shouldPerformDownload { decisionHandler(.download) } else { let main = action.targetFrame?.isMainFrame ?? true; decisionHandler(main && send(action.request.url, asked: action.navigationType == .linkActivated, from: webView) ? .cancel : .allow) }
        }

        init(ownHosts: [String], signIn: String? = nil, onAddress: @escaping (URL?) -> Void) {
            self.signIn = signIn
            self.ownHosts = ownHosts
            self.onAddress = onAddress
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = navigationAction.request.url else { return nil }
            if send(navigationAction.request.url, asked: true, from: webView) { return nil }
            let host = url.host ?? ""
            if isOwn(host) { webView.load(navigationAction.request) }
            else if url.scheme == "https" || url.scheme == "http" { NSWorkspace.shared.open(url) }
            return nil
        }

        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.begin { completionHandler($0 == .OK ? panel.urls : nil) }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onAddress(webView.url) }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
            let attached = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?
                .lowercased().hasPrefix("attachment") ?? false
            decisionHandler(attached || !response.canShowMIMEType ? .download : .allow)
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                      completionHandler: @escaping @MainActor (URL?) -> Void) {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = suggestedFilename
            panel.begin { result in
                guard result == .OK, let url = panel.url else { completionHandler(nil); return }
                try? FileManager.default.removeItem(at: url) // The save window already asked about replacing it.
                completionHandler(url)
            }
        }
    }
}
