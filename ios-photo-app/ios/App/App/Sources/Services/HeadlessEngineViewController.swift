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
        MainActor.assumeIsolated {
            self.target?.handleBridgeMessage(body)
        }
    }
}

@MainActor
final class HeadlessEngineViewController: CAPBridgeViewController {
    private var isReady = false
    private var readyWaiters: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var pendingCalls: [String: CheckedContinuation<[String: Any], Error>] = [:]
    var onReady: (() -> Void)?

    var isEngineReady: Bool {
        isReady
    }

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        // Register nativeBridge AFTER prepareWebView overwrites userContentController with delegationHandler.contentController
        let handler = WeakScriptMessageHandler(target: self)
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "nativeBridge")
        webView?.configuration.userContentController.add(handler, name: "nativeBridge")
    }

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

    func waitUntilReady() async throws {
        if isReady { return }
        let waiterId = UUID()
        try await withCheckedThrowingContinuation { continuation in
            readyWaiters[waiterId] = continuation
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if let timedOut = self?.readyWaiters.removeValue(forKey: waiterId) {
                    timedOut.resume(
                        throwing: NSError(
                            domain: "InstaPhotosBridge",
                            code: -4,
                            userInfo: [NSLocalizedDescriptionKey: "Không thể kết nối Telegram Engine. Vui lòng đóng và mở lại ứng dụng."]
                        )
                    )
                }
            }
        }
    }

    func handleBridgeMessage(_ body: [String: Any]) {
        guard let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            isReady = true
            let waiters = readyWaiters.values
            readyWaiters.removeAll()
            waiters.forEach { $0.resume(returning: ()) }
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
        try await waitUntilReady()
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
            let script = "if (window.__INSTA_BRIDGE__) { void window.__INSTA_BRIDGE__.invoke(\(jsonString)); true; } else { false; }"
            webView.evaluateJavaScript(script) { result, error in
                if let error {
                    if let pending = self.pendingCalls.removeValue(forKey: requestId) {
                        pending.resume(throwing: error)
                    }
                } else if let started = result as? Bool, !started {
                    if let pending = self.pendingCalls.removeValue(forKey: requestId) {
                        pending.resume(
                            throwing: NSError(
                                domain: "InstaPhotosBridge",
                                code: -5,
                                userInfo: [NSLocalizedDescriptionKey: "Telegram Bridge chưa khởi tạo xong."]
                            )
                        )
                    }
                }
            }
        }
    }
}
