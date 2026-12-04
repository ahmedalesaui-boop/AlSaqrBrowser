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
                if let toast = browser.toast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThickMaterial, in: Capsule())
                            .shadow(radius: 4)
                            .padding(.bottom, 16)
                            .padding(.horizontal, 20)
                    }
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: browser.toast)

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
    @Published var toast: String?
    weak var webView: WKWebView?
    private var toastTask: Task<Void, Never>?

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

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
        let script = WKUserScript(
            source: PlayerDownloadScript.source,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        configuration.userContentController.addUserScript(script)
        configuration.userContentController.add(
            WeakScriptHandler(context.coordinator), name: PlayerDownloadScript.handlerName
        )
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

    final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate, WKScriptMessageHandler {
        let model: BrowserModel
        private var blobFiles: [String: URL] = [:]
        init(model: BrowserModel) { self.model = model }

        // MARK: - زر التنزيل داخل المشغل
        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            let title = body["title"] as? String
            switch type {
            case "url":
                guard let raw = body["url"] as? String, let url = URL(string: raw) else { return }
                let referer = (body["page"] as? String) ?? message.frameInfo.request.url?.absoluteString
                downloadVideo(url: url, referer: referer, title: title)
            case "chunk":
                handleChunk(body, title: title)
            case "stream":
                model.showToast("هذا فيديو بث (m3u8/mpd) ولا يمكن تنزيله كملف واحد")
            default:
                model.showToast((body["msg"] as? String) ?? "تعذر تنزيل هذا الفيديو")
            }
        }

        private var downloadsFolder: URL {
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }

        private func safeName(_ raw: String) -> String {
            let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
            let cleaned = raw.components(separatedBy: bad).joined(separator: "_")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return String(cleaned.prefix(80))
        }

        private func uniqueURL(base: String, ext: String) -> URL {
            let folder = downloadsFolder
            var name = base.isEmpty ? "video" : base
            var url = folder.appendingPathComponent("\(name).\(ext)")
            var i = 1
            while FileManager.default.fileExists(atPath: url.path) {
                name = "\(base.isEmpty ? "video" : base) (\(i))"
                url = folder.appendingPathComponent("\(name).\(ext)")
                i += 1
            }
            return url
        }

        private func extensionFor(mime: String?, url: URL) -> String {
            let fromURL = url.pathExtension.lowercased()
            if ["mp4", "m4v", "mov", "webm", "mkv", "mp3", "m4a", "ogg"].contains(fromURL) { return fromURL }
            switch (mime ?? "").lowercased() {
            case let m where m.contains("webm"): return "webm"
            case let m where m.contains("quicktime"): return "mov"
            case let m where m.contains("mpeg") && m.contains("audio"): return "mp3"
            case let m where m.contains("ogg"): return "ogg"
            default: return "mp4"
            }
        }

        private func downloadVideo(url: URL, referer: String?, title: String?) {
            guard url.scheme == "http" || url.scheme == "https" else {
                model.showToast("رابط الفيديو غير مدعوم")
                return
            }
            model.showToast("بدأ تنزيل الفيديو…")
            let store = model.webView?.configuration.websiteDataStore.httpCookieStore
            let start: ([HTTPCookie]) -> Void = { [weak self] cookies in
                guard let self else { return }
                var request = URLRequest(url: url)
                if let referer { request.setValue(referer, forHTTPHeaderField: "Referer") }
                let host = url.host ?? ""
                let matching = cookies.filter { c in
                    let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
                    return host == d || host.hasSuffix("." + d)
                }
                for (k, v) in HTTPCookie.requestHeaderFields(with: matching) {
                    request.setValue(v, forHTTPHeaderField: k)
                }
                URLSession.shared.downloadTask(with: request) { tmp, response, error in
                    DispatchQueue.main.async {
                        guard let tmp, error == nil else {
                            self.model.showToast("فشل التنزيل")
                            return
                        }
                        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                            self.model.showToast("رفض الموقع التنزيل (\(http.statusCode))")
                            return
                        }
                        let suggested = response?.suggestedFilename ?? ""
                        var base = (suggested as NSString).deletingPathExtension
                        if base.isEmpty || base == "Unknown" || base == "video" { base = title ?? "" }
                        let dest = self.uniqueURL(
                            base: self.safeName(base),
                            ext: self.extensionFor(mime: response?.mimeType, url: url)
                        )
                        do {
                            try FileManager.default.moveItem(at: tmp, to: dest)
                            self.model.refreshDownloads()
                            self.model.showToast("تم التنزيل ✓ — تجده في التنزيلات")
                        } catch {
                            self.model.showToast("تعذر حفظ الملف")
                        }
                    }
                }.resume()
            }
            if let store { store.getAllCookies(start) } else { start([]) }
        }

        // فيديو من نوع blob: تصل بيانات الملف من الصفحة على دفعات
        private func handleChunk(_ body: [String: Any], title: String?) {
            guard let id = body["id"] as? String,
                  let b64 = body["data"] as? String,
                  let data = Data(base64Encoded: b64) else { return }
            let index = body["index"] as? Int ?? 0
            let last = body["last"] as? Bool ?? false
            let ext = (body["ext"] as? String) ?? "mp4"

            if index == 0 {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("blob-\(id)")
                try? FileManager.default.removeItem(at: tmp)
                FileManager.default.createFile(atPath: tmp.path, contents: nil)
                blobFiles[id] = tmp
                model.showToast("بدأ تنزيل الفيديو…")
            }
            guard let tmp = blobFiles[id], let handle = try? FileHandle(forWritingTo: tmp) else { return }
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()

            if last {
                blobFiles[id] = nil
                let dest = uniqueURL(base: safeName(title ?? ""), ext: ext)
                do {
                    try FileManager.default.moveItem(at: tmp, to: dest)
                    model.refreshDownloads()
                    model.showToast("تم التنزيل ✓ — تجده في التنزيلات")
                } catch {
                    model.showToast("تعذر حفظ الملف")
                }
            }
        }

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

/// يمنع WKUserContentController من الإبقاء القوي على الـ Coordinator
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// سكربت يضيف زر "تنزيل" فوق كل مشغل فيديو داخل الصفحة
enum PlayerDownloadScript {
    static let handlerName = "alsaqrDownload"

    static let source = #"""
    (function () {
      if (window.__alsaqrDL) return;
      window.__alsaqrDL = true;
      var H = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.alsaqrDownload;
      if (!H) return;
      var buttons = new Map();

      function srcOf(v) {
        var s = v.currentSrc || v.src;
        if (!s) { var so = v.querySelector('source'); if (so) s = so.src; }
        return s || '';
      }
      function toB64(blob) {
        return new Promise(function (res, rej) {
          var r = new FileReader();
          r.onload = function () { res(String(r.result).split(',')[1] || ''); };
          r.onerror = rej;
          r.readAsDataURL(blob);
        });
      }
      function extOf(mime) {
        mime = (mime || '').toLowerCase();
        if (mime.indexOf('webm') >= 0) return 'webm';
        if (mime.indexOf('quicktime') >= 0) return 'mov';
        if (mime.indexOf('audio/mpeg') >= 0) return 'mp3';
        if (mime.indexOf('ogg') >= 0) return 'ogg';
        return 'mp4';
      }
      async function sendBlob(url) {
        try {
          var blob = await (await fetch(url)).blob();
          var id = String(Date.now());
          var size = 3 * 256 * 1024; // مضاعف للرقم 3 ليبقى base64 سليماً
          var total = Math.max(1, Math.ceil(blob.size / size));
          for (var i = 0; i < total; i++) {
            var data = await toB64(blob.slice(i * size, (i + 1) * size));
            H.postMessage({ type: 'chunk', id: id, index: i, last: i === total - 1,
                            ext: extOf(blob.type), title: document.title, data: data });
          }
        } catch (e) {
          H.postMessage({ type: 'error', msg: 'هذا المشغل يمنع تنزيل الفيديو' });
        }
      }
      function startDownload(v) {
        var s = srcOf(v);
        if (!s) { H.postMessage({ type: 'error', msg: 'لم يتم العثور على رابط الفيديو' }); return; }
        if (s.indexOf('blob:') === 0) { sendBlob(s); return; }
        if (/\.(m3u8|mpd)(\?|$)/i.test(s)) { H.postMessage({ type: 'stream' }); return; }
        H.postMessage({ type: 'url', url: s, title: document.title, page: location.href });
      }
      function makeButton(v) {
        var b = document.createElement('button');
        b.textContent = '⬇ تنزيل';
        b.setAttribute('style',
          'position:fixed;z-index:2147483647;display:none;padding:7px 12px;border:0;' +
          'border-radius:16px;background:rgba(0,0,0,.65);color:#fff;font:600 14px -apple-system,sans-serif;' +
          '-webkit-backdrop-filter:blur(6px);backdrop-filter:blur(6px);');
        var handler = function (e) { e.preventDefault(); e.stopPropagation(); startDownload(v); };
        b.addEventListener('click', handler, true);
        document.documentElement.appendChild(b);
        buttons.set(v, b);
      }
      function layout() {
        document.querySelectorAll('video').forEach(function (v) { if (!buttons.has(v)) makeButton(v); });
        buttons.forEach(function (b, v) {
          if (!v.isConnected) { b.remove(); buttons.delete(v); return; }
          var r = v.getBoundingClientRect();
          var visible = r.width > 120 && r.height > 80 && r.bottom > 40 && r.top < window.innerHeight;
          b.style.display = visible ? 'block' : 'none';
          if (visible) {
            b.style.top = (Math.max(r.top, 0) + 8) + 'px';
            b.style.left = (Math.max(r.left, 0) + 8) + 'px';
          }
        });
      }
      setInterval(layout, 500);
      window.addEventListener('scroll', layout, { passive: true });
      window.addEventListener('resize', layout);
      layout();
    })();
    """#
}
