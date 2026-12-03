import SwiftUI
import UIKit

struct AddPhotoSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var urlText: String = ""
    @State private var isLoading: Bool = false
    @State private var isSuccess: Bool = false
    @State private var stepText: String = ""
    @State private var errorMsg: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Dán liên kết bài viết Instagram hoặc Twitter/X (ảnh, album hoặc video MP4) để Bot tự động tải và lưu vào Kênh Telegram.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let errorMsg {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(errorMsg)
                                .font(.caption)
                                .foregroundStyle(.white)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .darkFlatCard(cornerRadius: 12)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Liên kết bài viết:")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                if let pasted = UIPasteboard.general.string {
                                    urlText = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                    errorMsg = nil
                                }
                            } label: {
                                Label("Dán từ bộ nhớ tạm", systemImage: "doc.on.clipboard")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.blue)
                            }
                            .disabled(isLoading)
                        }

                        TextField("https://instagram.com/p/... hoặc https://x.com/...", text: $urlText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .disabled(isLoading)
                    }
                    .padding(14)
                    .darkFlatCard(cornerRadius: 16)

                    if isLoading {
                        VStack(spacing: 10) {
                            if isSuccess {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(.green)
                            } else {
                                ProgressView()
                                    .tint(.blue)
                            }
                            Text(stepText)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(18)
                        .darkFlatCard(cornerRadius: 16)
                    } else {
                        Button {
                            startDownload()
                        } label: {
                            Label("Tải & Đẩy Lên Kho Lưu Trữ", systemImage: "paperplane.fill")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                        }
                        .liquidGlassButton(prominent: true, tint: .pink)
                    }

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(.yellow)
                        Text("Mẹo chia sẻ nhanh: Sao chép liên kết trên ứng dụng Instagram hoặc X rồi quay lại đây, hệ thống sẽ tự động gợi ý tải xuống.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .darkFlatCard(cornerRadius: 14)
                }
                .padding(16)
            }
            .background(Color.black)
            .navigationTitle("Tải Ảnh & Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") {
                        dismiss()
                    }
                    .disabled(isLoading)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Tải") {
                        startDownload()
                    }
                    .disabled(isLoading)
                }
            }
            .onAppear {
                if !store.pendingAddURL.isEmpty {
                    urlText = store.pendingAddURL
                }
            }
        }
    }

    private func startDownload() {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMsg = "Vui lòng nhập hoặc dán liên kết bài viết."
            return
        }

        let isInsta = trimmed.contains("instagram.com")
        let isTwitter = trimmed.contains("twitter.com") || trimmed.contains("x.com")
        guard isInsta || isTwitter else {
            errorMsg = "Liên kết không hợp lệ. Vui lòng nhập link Instagram hoặc Twitter/X."
            return
        }

        errorMsg = nil
        isLoading = true
        isSuccess = false
        let platformName = isTwitter ? "Twitter (X)" : "Instagram"

        Task {
            do {
                stepText = "Đang gửi liên kết đến Kênh Telegram..."
                try await store.sendMediaLink(trimmed)

                stepText = "Bot TX3 Mini đang trích xuất media từ \(platformName)..."
                try? await Task.sleep(nanoseconds: 4_000_000_000)

                stepText = "Đang đẩy ảnh và video gốc vào Kho lưu trữ..."
                try? await Task.sleep(nanoseconds: 3_000_000_000)

                stepText = "Đã hoàn tất. Đang làm mới thư viện..."
                isSuccess = true
                await store.refreshPhotos(isBackground: false)

                try? await Task.sleep(nanoseconds: 1_200_000_000)
                isLoading = false
                urlText = ""
                store.pendingAddURL = ""
                dismiss()
            } catch {
                errorMsg = error.localizedDescription
                isLoading = false
            }
        }
    }
}
