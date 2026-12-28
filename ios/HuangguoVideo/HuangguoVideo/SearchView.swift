import SwiftUI

struct SearchView: View {
    @ObservedObject var store: AppStore
    @State private var query: String = ""
    @FocusState private var focused: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]
    private let chipColumns = [
        GridItem(.adaptive(minimum: 78), spacing: 8)
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            contentArea
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .task {
            if query.isEmpty { query = store.searchQuery }
            await store.loadHotKeywords()
            if !store.searchDidRun {
                try? await Task.sleep(nanoseconds: 250_000_000)
                focused = true
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Button {
                focused = false
                store.screen = .home
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                TextField("搜索短剧、标签、演员", text: $query)
                    .font(.system(size: 14))
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { submit() }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Color(.systemBackground))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color(.separator), lineWidth: 0.6))

            Button("搜索") {
                submit()
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.pink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    @ViewBuilder
    private var contentArea: some View {
        if store.searchLoading && store.searchResults.isEmpty {
            loadingView
        } else if store.searchDidRun && store.searchResults.isEmpty {
            emptyView
        } else if store.searchDidRun {
            resultsView
        } else {
            idleView
        }
    }

    private var idleView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                if !store.searchHistory.isEmpty {
                    historySection
                }
                hotSection
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 30)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索历史")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
                Spacer()
                Button {
                    store.clearHistory()
                } label: {
                    Label("清空", systemImage: "trash")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            LazyVGrid(columns: chipColumns, alignment: .leading, spacing: 8) {
                ForEach(store.searchHistory, id: \.self) { w in
                    chip(w)
                }
            }
        }
    }

    private var hotSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 13))
                    .foregroundColor(.pink)
                Text("热门搜索")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
            }
            if store.hotKeywords.isEmpty {
                Text("暂无热门搜索，直接输入关键词试试")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                LazyVGrid(columns: chipColumns, alignment: .leading, spacing: 8) {
                    ForEach(store.hotKeywords, id: \.self) { w in
                        chip(w)
                    }
                }
            }
        }
    }

    private func chip(_ word: String) -> some View {
        Button {
            query = word
            submit()
        } label: {
            Text(word)
                .font(.system(size: 13))
                .foregroundColor(.primary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(Color(.systemBackground))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color(.separator), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private var resultsView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                Text("找到 \(store.searchResults.count) 部相关短剧")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(store.searchResults) { v in
                        VideoCard(video: v)
                            .onTapGesture { store.openDetail(v, from: .search) }
                    }
                }
                .padding(.horizontal, 12)

                if store.searchHasMore {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 14)
                    .onAppear {
                        Task { await store.loadMoreSearch() }
                    }
                } else {
                    Text("没有更多了")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
            }
            .padding(.bottom, 20)
        }
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("正在搜索…")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 34))
                .foregroundColor(.secondary.opacity(0.7))
            Text("未找到「\(store.searchQuery)」相关的短剧")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary)
                .multilineTextAlignment(.center)
            Text("换个关键词，或试试上方热门搜索")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submit() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        focused = false
        store.searchQuery = q
        Task { await store.runSearch() }
    }
}
