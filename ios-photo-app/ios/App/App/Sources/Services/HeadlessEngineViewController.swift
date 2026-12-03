import UIKit
@preconcurrency import WebKit
import Capacitor

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: HeadlessEngineViewController?

    init(target: HeadlessEngineViewController) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any] else { return }
        Task { @MainActor [weak self] in
            self?.target?.handleBridgeMessage(body)
        }
    }
}

@MainActor
final class HeadlessEngineViewController: CAPBridgeViewController {
    private var isReady = false
    private var readyContinuations: [CheckedContinuation<Void, Never>] = []
    private var pendingCalls: [String: CheckedContinuation<[String: Any], Error>] = [:]
    var onReady: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        webView?.isOpaque = false
        webView?.backgroundColor = .clear
        webView?.scrollView.isScrollEnabled = false
        webView?.isUserInteractionEnabled = false
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        webView?.resignFirstResponder()
    }

    override func webViewConfiguration(for instanceConfiguration: InstanceConfiguration) -> WKWebViewConfiguration {
        let config = super.webViewConfiguration(for: instanceConfiguration)
        let handler = WeakScriptMessageHandler(target: self)
        config.userContentController.removeScriptMessageHandler(forName: "nativeBridge")
        config.userContentController.add(handler, name: "nativeBridge")
        return config
    }

    func waitUntilReady() async {
        if isReady { return }
        await withCheckedContinuation { continuation in
            readyContinuations.append(continuation)
        }
    }

    func handleBridgeMessage(_ body: [String: Any]) {
        guard let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            isReady = true
            let waiters = readyContinuations
            readyContinuations.removeAll()
            waiters.forEach { $0.resume() }
            onReady?()

        case "saveMedia":
            guard let kind = body["kind"] as? String,
                  let messageId = body["messageId"] as? Int,
                  let ext = body["ext"] as? String,
                  let base64 = body["base64"] as? String else { return }
            MediaCacheManager.shared.saveBase64Media(
                kind: kind,
                messageId: messageId,
                ext: ext,
                base64: base64
            )

        case "saveMediaStart":
            guard let kind = body["kind"] as? String,
                  let messageId = body["messageId"] as? Int,
                  let ext = body["ext"] as? String else { return }
            MediaCacheManager.shared.startChunkedWrite(kind: kind, messageId: messageId, ext: ext)

        case "saveMediaChunk":
            guard let kind = body["kind"] as? String,
                  let messageId = body["messageId"] as? Int,
                  let ext = body["ext"] as? String,
                  let base64 = body["base64"] as? String else { return }
            MediaCacheManager.shared.appendChunk(
                kind: kind,
                messageId: messageId,
                ext: ext,
                base64: base64
            )

        case "saveMediaEnd":
            guard let kind = body["kind"] as? String,
                  let messageId = body["messageId"] as? Int,
                  let ext = body["ext"] as? String else { return }
            MediaCacheManager.shared.finishChunkedWrite(kind: kind, messageId: messageId, ext: ext)

        case "response":
            guard let requestId = body["requestId"] as? String,
                  let continuation = pendingCalls.removeValue(forKey: requestId) else { return }
            let ok = body["ok"] as? Bool ?? false
            if ok {
                let data = body["data"] as? [String: Any] ?? [:]
                continuation.resume(returning: data)
            } else {
                let errMsg = body["error"] as? String ?? "Lỗi không xác định từ Telegram Engine"
                continuation.resume(
                    throwing: NSError(
                        domain: "InstaPhotosBridge",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: errMsg]
                    )
                )
            }

        default:
            break
        }
    }

    func invoke(method: String, params: [String: Any] = [:]) async throws -> [String: Any] {
        await waitUntilReady()
        guard let webView else {
            throw NSError(
                domain: "InstaPhotosBridge",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "WebView Engine chưa sẵn sàng"]
            )
        }

        let requestId = UUID().uuidString
        let payload: [String: Any] = [
            "requestId": requestId,
            "method": method,
            "params": params,
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [])
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw NSError(
                domain: "InstaPhotosBridge",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Lỗi mã hóa JSON"]
            )
        }

        return try await withCheckedThrowingContinuation { continuation in
            pendingCalls[requestId] = continuation
            let script = "window.__INSTA_BRIDGE__ && window.__INSTA_BRIDGE__.invoke(\(jsonString));"
            webView.evaluateJavaScript(script) { _, error in
                if let error {
                    if let pending = self.pendingCalls.removeValue(forKey: requestId) {
                        pending.resume(throwing: error)
                    }
                }
            }
        }
    }
}
