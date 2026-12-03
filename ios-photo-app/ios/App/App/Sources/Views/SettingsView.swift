import SwiftUI
import UniformTypeIdentifiers
import UIKit

private enum SettingsSubTab: String, CaseIterable, Identifiable {
    case api = "Thông số API"
    case login = "Đăng nhập"
    case backup = "Sao lưu"

    var id: String { rawValue }
}

private enum LoginStep {
    case phone
    case code
    case password
}

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var subTab: SettingsSubTab = .api
    @State private var formConfig: TelegramConfig = .defaultConfig

    // Login state
    @State private var phone: String = ""
    @State private var phoneCodeHash: String = ""
    @State private var code: String = ""
    @State private var password: String = ""
    @State private var loginStep: LoginStep = .phone
    @State private var loginLoading: Bool = false

    // Status & Scan
    @State private var statusBanner: String? = nil
    @State private var isScanning: Bool = false
    @State private var scanStatusText: String? = nil

    // File import / export
    @State private var isImporterPresented: Bool = false
    @State private var backupFileToShare: URL? = nil

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Picker("Chế độ cài đặt", selection: $subTab) {
                    ForEach(SettingsSubTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if let statusBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.yellow)
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .darkFlatCard(cornerRadius: 14)
                    .padding(.horizontal, 16)
                }

                switch subTab {
                case .api:
                    apiSettingsSection
                case .login:
                    loginSection
                case .backup:
                    backupSection
                }

                offlineCacheSection

                VStack(spacing: 4) {
                    Text("InstaPhotos v2.0.2 • Build 26")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Native SwiftUI Liquid Glass iOS 26")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        copyConfigToClipboard()
                    } label: {
                        Label("Sao chép cấu hình JSON", systemImage: "doc.on.doc")
                    }

                    Button(role: .destructive) {
                        Task {
                            await store.clearCache()
                            statusBanner = "Đã dọn dẹp sạch bộ nhớ đệm ảnh."
                        }
                    } label: {
                        Label("Xóa bộ nhớ đệm Offline", systemImage: "trash")
                    }

                    Divider()

                    Button {
                        store.isVersionAlertOpen = true
                    } label: {
                        Label("Thông tin phiên bản", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }

            if subTab == .api {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        saveAPIConfig()
                    }
                }
            }
        }
        .onAppear {
            formConfig = store.config
            phone = store.config.phoneNumber ?? ""
            if !store.config.apiId.isEmpty && !store.config.apiHash.isEmpty && !store.config.isLoggedIn {
                subTab = .login
            }
        }
        .onChange(of: store.config) { _, updated in
            formConfig = updated
            if let p = updated.phoneNumber, !p.isEmpty {
                phone = p
            }
        }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.json, .plainText, .text, .data],
            allowsMultipleSelection: false
        ) { result in
            handleImportedFile(result)
        }
        .sheet(
            isPresented: Binding(
                get: { backupFileToShare != nil },
                set: { if !$0 { backupFileToShare = nil } }
            )
        ) {
            if let url = backupFileToShare {
                ActivityViewController(activityItems: [url])
            }
        }
    }

    // MARK: - Tab 1: API Settings

    @ViewBuilder
    private var apiSettingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if formConfig.apiId.isEmpty || formConfig.apiHash.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "icloud.and.arrow.down")
                        .font(.title3)
                        .foregroundStyle(.blue)
                    Text("Đã có file sao lưu trên iCloud?")
                        .font(.caption)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Khôi phục") {
                        isImporterPresented = true
                    }
                    .font(.caption.weight(.semibold))
                    .liquidGlassButton(prominent: true, tint: .blue)
                }
                .padding(12)
                .darkFlatCard(cornerRadius: 14)
            }

            HStack(spacing: 6) {
                Text("Lấy API ID & Hash tại")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let url = URL(string: "https://my.telegram.org/") {
                    Link(destination: url) {
                        Label("my.telegram.org", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.blue)
                    }
                }
            }

            VStack(spacing: 12) {
                labeledInput(title: "API ID", symbol: "key.fill", text: $formConfig.apiId, placeholder: "Ví dụ: 28471923")
                labeledInput(title: "API Hash", symbol: "checkmark.shield.fill", text: $formConfig.apiHash, placeholder: "Chuỗi hash 32 ký tự...", mono: true)
                labeledInput(title: "Bot Token", symbol: "cpu", text: $formConfig.botToken, placeholder: "Bot token Telegram", mono: true)
                labeledInput(title: "ID Kênh lưu trữ", symbol: "number", text: $formConfig.channelId, placeholder: "-100...", mono: true)
            }
            .padding(14)
            .darkFlatCard(cornerRadius: 16)

            if formConfig.isLoggedIn {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Quét link tồn đọng trên Kênh (/scan)", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.cyan)

                    Text("Kích hoạt bot TX3 Mini quét các link Instagram / X đang chờ xử lý trên Kênh lưu trữ.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {
                            triggerManualScan(limit: 20)
                        } label: {
                            HStack(spacing: 6) {
                                if isScanning {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                }
                                Text("Quét 20 tin")
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .liquidGlassButton(prominent: true, tint: .cyan)
                        .disabled(isScanning)

                        Button {
                            triggerManualScan(limit: 50)
                        } label: {
                            Text("Quét 50 tin")
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .liquidGlassButton()
                        .disabled(isScanning)
                    }

                    if let scanStatusText {
                        Text(scanStatusText)
                            .font(.caption)
                            .foregroundStyle(.cyan)
                    }
                }
                .padding(14)
                .darkFlatCard(cornerRadius: 16)
            }

            Button {
                saveAPIConfig()
            } label: {
                Label("Lưu cấu hình Telegram", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .liquidGlassButton(prominent: true, tint: .blue)
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Tab 2: MTProto Login

    @ViewBuilder
    private var loginSection: some View {
        VStack(spacing: 14) {
            if store.config.isLoggedIn {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.green)

                    Text("Đã kết nối Telegram cá nhân")
                        .font(.headline)
                        .foregroundStyle(.green)

                    Text("Đang dùng tài khoản cá nhân để đồng bộ trực tiếp ảnh và video chất lượng cao từ Kênh lưu trữ.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button(role: .destructive) {
                        Task {
                            await store.logout()
                            statusBanner = "Đã đăng xuất tài khoản Telegram."
                        }
                    } label: {
                        Label("Đăng xuất tài khoản", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .liquidGlassButton(tint: .red)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .darkFlatCard(cornerRadius: 16)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Đăng nhập tài khoản Telegram cá nhân để đọc toàn bộ tin nhắn ảnh và video trong Kênh lưu trữ.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    switch loginStep {
                    case .phone:
                        labeledInput(title: "Số điện thoại Telegram", symbol: "phone.fill", text: $phone, placeholder: "+84xxxxxxxxx")
                        Button {
                            sendOTPCode()
                        } label: {
                            HStack {
                                if loginLoading { ProgressView().controlSize(.small) }
                                Text("Nhận mã xác nhận Telegram")
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .liquidGlassButton(prominent: true, tint: .blue)
                        .disabled(loginLoading)

                    case .code:
                        labeledInput(title: "Mã xác thực Telegram", symbol: "lock.fill", text: $code, placeholder: "12345", mono: true)
                        Button {
                            verifyOTPCode()
                        } label: {
                            HStack {
                                if loginLoading { ProgressView().controlSize(.small) }
                                Text("Xác thực & Kết nối")
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .liquidGlassButton(prominent: true, tint: .green)
                        .disabled(loginLoading)

                    case .password:
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Mật khẩu xác thực 2 lớp (2FA)", systemImage: "lock.shield.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            SecureField("Nhập mật khẩu 2FA...", text: $password)
                                .textFieldStyle(.plain)
                                .padding(10)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        Button {
                            verifyOTPCode()
                        } label: {
                            HStack {
                                if loginLoading { ProgressView().controlSize(.small) }
                                Text("Đăng nhập bằng 2FA")
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .liquidGlassButton(prominent: true, tint: .purple)
                        .disabled(loginLoading)
                    }
                }
                .padding(16)
                .darkFlatCard(cornerRadius: 16)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Tab 3: Backup & Restore

    @ViewBuilder
    private var backupSection: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "icloud.fill")
                    .font(.title2)
                    .foregroundStyle(.blue)
                    .frame(width: 42, height: 42)
                    .background(Color.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Sao lưu & Khôi phục qua iCloud Drive")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Lưu toàn bộ API ID, API Hash, ID Kênh và phiên đăng nhập thành file .json qua ứng dụng Tệp (Files).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .darkFlatCard(cornerRadius: 16)

            VStack(alignment: .leading, spacing: 10) {
                Label("Dữ liệu cấu hình hiện tại", systemImage: "doc.text.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    statusTile(
                        label: "API ID",
                        value: formConfig.apiId.isEmpty ? "(Chưa có)" : String(formConfig.apiId.prefix(4)) + "••••",
                        accent: .white
                    )
                    statusTile(
                        label: "API Hash",
                        value: formConfig.apiHash.isEmpty ? "(Chưa có)" : "Đã cấu hình",
                        accent: .white
                    )
                    statusTile(
                        label: "ID Kênh",
                        value: formConfig.channelId.isEmpty ? "(Chưa có)" : formConfig.channelId,
                        accent: .white
                    )
                    statusTile(
                        label: "Trạng thái",
                        value: formConfig.isLoggedIn ? "Đã kết nối" : "Chưa kết nối",
                        accent: formConfig.isLoggedIn ? .green : .orange
                    )
                }
            }
            .padding(14)
            .darkFlatCard(cornerRadius: 16)

            VStack(spacing: 10) {
                Button {
                    if let url = store.exportBackupFileURL() {
                        backupFileToShare = url
                    } else {
                        statusBanner = "Không thể tạo file sao lưu."
                    }
                } label: {
                    Label("Sao lưu ra iCloud Drive (Tệp)", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .liquidGlassButton(prominent: true, tint: .blue)

                Button {
                    isImporterPresented = true
                } label: {
                    Label("Khôi phục từ iCloud Drive (Tệp)", systemImage: "icloud.and.arrow.down")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .liquidGlassButton(prominent: true, tint: .green)

                Button {
                    restoreFromClipboardJSON()
                } label: {
                    Label("Khôi phục từ Clipboard (JSON)", systemImage: "doc.on.clipboard")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .liquidGlassButton()

                Button {
                    copyConfigToClipboard()
                } label: {
                    Label("Sao chép cấu hình vào Clipboard", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .liquidGlassButton()
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Offline Cache Card

    @ViewBuilder
    private var offlineCacheSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Bộ nhớ đệm ảnh (Offline)", systemImage: "externaldrive.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(
                        store.cacheStats.count > 0
                            ? "\(store.cacheStats.count) ảnh trong máy (\(store.cacheStats.sizeMB) MB)"
                            : "Chưa có ảnh nào lưu trong máy"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if store.cacheStats.count > 0 {
                    Button(role: .destructive) {
                        Task {
                            await store.clearCache()
                            statusBanner = "Đã xóa sạch bộ nhớ đệm."
                        }
                    } label: {
                        Label("Xóa cache", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                    }
                    .liquidGlassButton(tint: .red)
                }
            }

            Text("Ảnh được lưu trực tiếp trong bộ nhớ đệm iPhone để mở ứng dụng xem ngay tức thì.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .darkFlatCard(cornerRadius: 16)
        .padding(.horizontal, 16)
    }

    // MARK: - Form Helpers & Actions

    @ViewBuilder
    private func labeledInput(
        title: String,
        symbol: String,
        text: Binding<String>,
        placeholder: String,
        mono: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(mono ? .caption.monospaced() : .subheadline)
                .foregroundStyle(.white)
                .padding(10)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    @ViewBuilder
    private func statusTile(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium).monospaced())
                .foregroundStyle(accent)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func saveAPIConfig() {
        var trimmed = formConfig
        trimmed.apiId = trimmed.apiId.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed.apiHash = trimmed.apiHash.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed.botToken = trimmed.botToken.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed.channelId = trimmed.channelId.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            await store.saveConfig(trimmed)
            store.showToast("Đã lưu cấu hình Telegram", symbol: "checkmark.circle.fill")
            if !trimmed.isLoggedIn && !trimmed.apiId.isEmpty && !trimmed.apiHash.isEmpty {
                subTab = .login
                statusBanner = "Đã lưu API ID & Hash. Nhập SĐT để nhận mã xác thực Telegram."
            } else {
                await store.refreshPhotos(isBackground: false)
            }
        }
    }

    private func sendOTPCode() {
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !formConfig.apiId.isEmpty, !formConfig.apiHash.isEmpty else {
            statusBanner = "Vui lòng nhập API ID và API Hash trước."
            return
        }
        guard !trimmedPhone.isEmpty else {
            statusBanner = "Vui lòng nhập số điện thoại Telegram (ví dụ: +84...)."
            return
        }
        loginLoading = true
        statusBanner = nil
        Task {
            await store.saveConfig(formConfig)
            do {
                let hash = try await store.requestOTP(phone: trimmedPhone)
                phoneCodeHash = hash
                loginStep = .code
                statusBanner = "Mã xác thực đã được gửi đến ứng dụng Telegram."
            } catch {
                statusBanner = error.localizedDescription
            }
            loginLoading = false
        }
    }

    private func verifyOTPCode() {
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty else {
            statusBanner = "Vui lòng nhập mã xác thực Telegram."
            return
        }
        loginLoading = true
        statusBanner = nil
        Task {
            do {
                _ = try await store.verifyOTP(
                    phone: trimmedPhone,
                    phoneCodeHash: phoneCodeHash,
                    code: trimmedCode,
                    password: password
                )
                loginStep = .phone
                statusBanner = "Đăng nhập Telegram MTProto thành công."
                await store.refreshPhotos(isBackground: false)
            } catch {
                let msg = error.localizedDescription
                if msg.contains("SESSION_PASSWORD_NEEDED") {
                    loginStep = .password
                    statusBanner = "Tài khoản yêu cầu mật khẩu xác thực 2 lớp (2FA)."
                } else {
                    statusBanner = msg
                }
            }
            loginLoading = false
        }
    }

    private func triggerManualScan(limit: Int) {
        isScanning = true
        scanStatusText = "Đang gửi lệnh /scan \(limit) đến kênh..."
        Task {
            let ok = await store.triggerScan(limit: limit)
            scanStatusText = ok
                ? "Đã gửi /scan \(limit). Bot đang quét kênh."
                : "Cần đăng nhập Telegram cá nhân để gửi lệnh."
            isScanning = false
        }
    }

    private func copyConfigToClipboard() {
        guard let data = store.makeBackupJSONData(),
              let str = String(data: data, encoding: .utf8) else {
            statusBanner = "Không thể tạo văn bản cấu hình."
            return
        }
        UIPasteboard.general.string = str
        statusBanner = "Đã sao chép cấu hình vào bộ nhớ tạm."
    }

    private func restoreFromClipboardJSON() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            statusBanner = "Bộ nhớ tạm (Clipboard) hiện đang trống."
            return
        }
        statusBanner = "Đang khôi phục cấu hình từ Clipboard..."
        Task {
            let outcome = await store.restoreConfigFromString(raw)
            applyRestoreOutcome(outcome)
        }
    }

    private func handleImportedFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            statusBanner = "Đang tải và đọc file cấu hình từ Tệp / iCloud Drive..."
            Task {
                do {
                    let data = try await Task.detached(priority: .userInitiated) {
                        try readCoordinatedFileData(from: url)
                    }.value
                    let outcome = await store.restoreConfigFromJSONData(data)
                    applyRestoreOutcome(outcome)
                } catch {
                    statusBanner = "Không thể đọc file đã chọn: \(error.localizedDescription)"
                }
            }
        case .failure(let error):
            statusBanner = error.localizedDescription
        }
    }

    private func applyRestoreOutcome(_ outcome: RestoreConfigResult) {
        switch outcome {
        case .success(let restored):
            formConfig = restored
            phone = restored.phoneNumber ?? ""
            statusBanner = "Khôi phục cấu hình thành công."
        case .failure(let reason):
            statusBanner = reason
        }
    }
}

private func readCoordinatedFileData(from url: URL) throws -> Data {
    let hasAccess = url.startAccessingSecurityScopedResource()
    defer {
        if hasAccess {
            url.stopAccessingSecurityScopedResource()
        }
    }

    var coordinatorError: NSError?
    var readError: Error?
    var fileData: Data?

    let coordinator = NSFileCoordinator()
    coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
        do {
            fileData = try Data(contentsOf: coordinatedURL)
        } catch {
            readError = error
        }
    }

    if let coordinatorError {
        throw coordinatorError
    }
    if let readError {
        throw readError
    }
    guard let fileData else {
        throw NSError(
            domain: "InstaPhotos",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "File trống hoặc chưa tải xong từ iCloud Drive."]
        )
    }
    return fileData
}
