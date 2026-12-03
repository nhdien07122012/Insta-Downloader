import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if store.filteredPhotos.isEmpty {
                    ContentUnavailableView(
                        "Không tìm thấy kết quả",
                        systemImage: "magnifyingglass",
                        description: Text("Thử tìm kiếm với tên tác giả @username hoặc từ khóa khác trong caption.")
                    )
                    .padding(.top, 48)
                } else {
                    PhotoGridView(
                        groups: store.groupedPhotos,
                        allFlatPhotos: store.filteredPhotos,
                        emptyTitle: "Không tìm thấy ảnh",
                        emptySubtitle: "Hãy thử một từ khóa tìm kiếm khác.",
                        emptySymbol: "magnifyingglass"
                    )
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color.black)
        .searchable(
            text: $store.searchQuery,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Tìm theo tác giả @username hoặc caption..."
        )
        .navigationTitle("Tìm kiếm")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !store.searchQuery.isEmpty {
                        Button {
                            store.searchQuery = ""
                        } label: {
                            Label("Xóa từ khóa tìm kiếm", systemImage: "xmark.circle")
                        }
                    }

                    Button {
                        Task { await store.refreshPhotos(isBackground: false) }
                    } label: {
                        Label("Làm mới thư viện", systemImage: "arrow.clockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
    }
}
