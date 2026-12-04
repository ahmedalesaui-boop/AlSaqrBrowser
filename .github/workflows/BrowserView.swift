import SwiftUI
import WebKit
import Translation

struct BrowserView: View {
    @StateObject private var browser = BrowserModel()
    @State private var address = "https://www.google.com"
    @State private var showDownloads = false
    @State private var showTranslate = false
    @State private var translatedText = ""
    @State private var translationSource = ""
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var isPrivate = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "safari.fill").foregroundStyle(.blue)
                TextField("ابحث أو اكتب عنوان الموقع", text: $address)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit { openAddress() }
                    .padding(.vertical, 10)
                Button { openAddress() } label: {
                    Image(systemName: "arrow.right.circle.fill")
                }
            }
            .padding(.horizontal, 12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .padding(10)

            ZStack {
                WebView(model: browser, isPrivate: isPrivate)
                    .id(isPrivate)
                if browser.isLoading {
                    VStack {
                        ProgressView(value: browser.progress)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                }
            }

            HStack {
                Button { browser.goBack() } label: { Image(systemName: "chevron.backward") }
                    .disabled(!browser.canGoBack)
                Spacer()
                Button { browser.goForward() } label: { Image(systemName: "chevron.forward") }
                    .disabled(!browser.canGoForward)
                Spacer()
                Button { browser.reload() } label: { Image(systemName: "arrow.clockwise") }
                Spacer()
                Button { translatePage() } label: { Image(systemName: "character.bubble") }
                Spacer()
                Button { showDownloads = true } label: { Image(systemName: "arrow.down.circle") }
                Spacer()
                Button { isPrivate.toggle() } label: {
                    Image(systemName: isPrivate ? "eye.slash.fill" : "eye")
                        .foregroundStyle(isPrivate ? .orange : .primary)
                }
            }
            .font(.system(size: 19, weight: .medium))
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(.bar)
        }
        .sheet(isPresented: $showDownloads) {
            DownloadsView(files: browser.downloads)
        }
        .sheet(isPresented: $showTranslate) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("ترجمة محتوى الصفحة").font(.headline)
                        Text(translatedText.isEmpty ? "جارٍ تجهيز النص للترجمة…" : translatedText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                }
                .navigationTitle("الترجمة العربية")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("تم") { showTranslate = false }
                    }
                }
            }
            .translationTask(translationConfig) { session in
                do {
                    let response = try await session.translate(translationSource)
                    translatedText = response.targetText
                } catch {
                    translatedText = "تعذرت الترجمة. تأكد من توفر حزمة اللغة."
                }
            }
        }
        .onReceive(browser.$currentURL) { url in
            if let url { address = url.absoluteString }
        }
    }

    private func openAddress() {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let candidate: String
        if raw.contains(".") && !raw.contains(" ") && !raw.contains(":") {
            candidate = "https://\(raw)"
        } else {
            candidate = "https://www.google.com/search?q=" +
                (raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw)
        }
        if let url = URL(string: candidate) { browser.load(url) }
    }

    private func translatePage() {
        browser.webView?.evaluateJavaScript("document.body ? document.body.innerText : ''") { result, _ in
            let pageText = String(describing: result ?? "")
            DispatchQueue.main.async {
                translationSource = String(pageText.prefix(12000))
                translatedText = ""
                translationConfig = TranslationSession.Configuration(
                    source: nil,
                    target: Locale.Language(identifier: "ar")
                )
                showTranslate = true
            }
        }
    }
}

final class BrowserModel: ObservableObject {
    @Published var currentURL: URL?
    @Published var isLoading = false
    @Published var progress = 0.0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var downloads: [URL] = []
    weak var webView: WKWebView?

    func load(_ url: URL) { webView?.load(URLRequest(url: url)) }
    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    func update(_ view: WKWebView) {
        currentURL = view.url
        isLoading = view.isLoading
        progress = view.estimatedProgress
        canGoBack = view.canGoBack
        canGoForward = view.canGoForward
    }

    func refreshDownloads() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        downloads = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil
        )) ?? []
    }
}

struct WebView: UIViewRepresentable {
    @ObservedObject var model: BrowserModel
    let isPrivate: Bool

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        if isPrivate { configuration.websiteDataStore = .nonPersistent() }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        model.webView = view
        model.refreshDownloads()
        view.load(URLRequest(url: URL(string: "https://www.google.com")!))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        model.webView = uiView
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate {
        let model: BrowserModel
        init(model: BrowserModel) { self.model = model }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.update(webView)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.update(webView)
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            model.update(webView)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
        }

        func webView(
            _ webView: WKWebView,
            navigationResponse: WKNavigationResponse,
            didBecome download: WKDownload
        ) {
            download.delegate = self
        }

        func webView(
            _ webView: WKWebView,
            navigationAction: WKNavigationAction,
            didBecome download: WKDownload
        ) {
            download.delegate = self
        }

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true
            )
            completionHandler(folder.appendingPathComponent(suggestedFilename))
        }

        func downloadDidFinish(_ download: WKDownload) {
            DispatchQueue.main.async { self.model.refreshDownloads() }
        }
    }
}

struct DownloadsView: View {
    let files: [URL]
    var body: some View {
        NavigationStack {
            List(files, id: \.self) { file in
                ShareLink(item: file) {
                    Label(file.lastPathComponent, systemImage: "doc")
                }
            }
            .navigationTitle("التنزيلات")
            .overlay {
                if files.isEmpty {
                    ContentUnavailableView(
                        "لا توجد تنزيلات",
                        systemImage: "arrow.down.circle",
                        description: Text("الملفات التي تنزّلها ستظهر هنا")
                    )
                }
            }
        }
    }
}
