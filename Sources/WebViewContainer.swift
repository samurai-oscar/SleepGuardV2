import SwiftUI
import WebKit

class WebViewModel: ObservableObject {
    let webView: WKWebView
    @Published var urlString: String = "https://m.youtube.com"
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false

    init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        self.webView = WKWebView(frame: .zero, configuration: config)
        loadURL(urlString)
    }

    func loadURL(_ string: String) {
        var formatted = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !formatted.hasPrefix("http://") && !formatted.hasPrefix("https://") {
            formatted = "https://" + formatted
        }
        guard let url = URL(string: formatted) else { return }
        urlString = formatted
        webView.load(URLRequest(url: url))
    }

    func pauseAllMedia() {
        let js = """
        document.querySelectorAll('video, audio').forEach(el => {
            try { el.pause(); } catch(e) {}
        });
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}

struct WebViewContainer: UIViewRepresentable {
    @ObservedObject var viewModel: WebViewModel

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        viewModel.webView.navigationDelegate = context.coordinator
        return viewModel.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebViewContainer
        init(_ parent: WebViewContainer) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.viewModel.canGoBack = webView.canGoBack
                self.parent.viewModel.canGoForward = webView.canGoForward
                if let currentURL = webView.url?.absoluteString {
                    self.parent.viewModel.urlString = currentURL
                }
            }
        }
    }
}
