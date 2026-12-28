import SwiftUI

struct HomeView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var api = HGAPI.shared
    @State private var showingLines = false

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(store.currentFeed) { video in
                            VideoCard(video: video)
                                .onTapGesture { store.openDetail(video) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
                .refreshable { await store.refreshCurrent() }

                // 顶部固定分类栏
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                        Text("黄果短剧")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.primary)
                        Spacer()
                        Button {
                            showingLines = true
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(Color.green).frame(width: 7, height: 7)
                                Text("线路 \(api.activeLineIndex + 1)")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.systemBackground))
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .background(Color(.systemBackground).opacity(0.96))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.categories) { cat in
                                Button {
                                    Task { await store.loadFeed(cat.key) }
                                } label: {
                                    Text(cat.name)
                                        .font(.system(size: 14, weight: store.selectedCategory == cat.key ? .semibold : .regular))
                                        .foregroundColor(store.selectedCategory == cat.key ? .white : .primary)
                                        .padding(.horizontal, 15)
                                        .padding(.vertical, 7)
                                        .background(store.selectedCategory == cat.key ? Color.pink : Color(.systemBackground))
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule().stroke(store.selectedCategory == cat.key ? Color.clear : Color(.separator), lineWidth: 0.6)
                                        )
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 9)
                    }
                    .background(Color(.systemBackground).opacity(0.96))
                    .shadow(color: Color.black.opacity(0.04), radius: 4, y: 2)
                }
                .ignoresSafeArea(edges: .top)

                if store.isLoading && store.currentFeed.isEmpty {
                    ProgressView("正在加载推荐流…")
                        .padding(.top, 180)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showingLines) {
                LinePickerView(api: api)
            }
        }
    }
}

struct VideoCard: View {
    let video: HGVideo

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: video.coverURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Rectangle()
                            .fill(LinearGradient(colors: [.purple.opacity(0.25), .pink.opacity(0.2)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Image(systemName: "film").font(.title).foregroundColor(.white.opacity(0.6)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                HStack(spacing: 3) {
                    Image(systemName: "play.fill").font(.system(size: 9))
                    Text(video.hotText).font(.system(size: 10, weight: .medium))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
                .padding(6)

                Text("\(video.episodeCount)集")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.pink.opacity(0.9))
                    .clipShape(Capsule())
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .cornerRadius(10)

            Text(video.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(2)
                .frame(height: 36, alignment: .top)

            HStack(spacing: 5) {
                Image(systemName: "person.circle.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.pink)
                Text(video.author.isEmpty ? "黄果官方" : video.author)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                if video.score > 0 {
                    Text(String(format: "%.1f", video.score))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(8)
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 3, y: 1)
    }
}

struct LinePickerView: View {
    @ObservedObject var api: HGAPI
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("发布页可用线路（自动切换）") {
                    ForEach(Array(api.lines.enumerated()), id: \.element.id) { idx, line in
                        Button {
                            api.selectLine(idx)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(line.name).font(.system(size: 15, weight: .medium))
                                    Text(line.url).font(.system(size: 11)).foregroundColor(.secondary)
                                }
                                Spacer()
                                if api.activeLineIndex == idx {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.pink)
                                }
                            }
                        }
                        .foregroundColor(.primary)
                    }
                }
                Section {
                    Text("数据源：\(api.catalog.source.isEmpty ? "黄果短剧公开接口" : api.catalog.source)")
                    Text("目录快照：\(api.catalog.crawledAt)")
                } footer: {
                    Text("某条线路失效时，App 会自动尝试下一条可用线路。")
                }
            }
            .navigationTitle("线路选择")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
