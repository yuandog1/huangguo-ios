import SwiftUI

struct DetailView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var api = HGAPI.shared
    @State private var streamURL: String?
    @State private var loadingStream = true
    @State private var streamError = ""
    @State private var dragStart: CGPoint?
    @State private var descExpanded = false

    let video: HGVideo
    let ep: Int

    private var episodes: [HGEpisode] {
        if !video.episodes.isEmpty { return video.episodes }
        return (1...max(1, video.episodeCount)).map {
            HGEpisode(ep: $0, title: "第\($0)集", duration: video.duration, status: 1)
        }
    }

    private var related: [HGVideo] {
        let all = store.feeds[video.category] ?? api.localVideos(for: video.category)
        return all.filter { $0.id != video.id }.prefix(6).map { $0 }
    }

    var body: some View {
        GeometryReader { geo in
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground).ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // 播放器
                    ZStack(alignment: .center) {
                        if let url = streamURL {
                            HGPlayerView(url: url, fill: false, muted: false)
                        } else {
                            ZStack {
                                AsyncImage(url: video.coverURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Color.black
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .blur(radius: 3)
                                if loadingStream {
                                    ProgressView("正在获取播放地址…")
                                        .foregroundColor(.white)
                                        .padding(12)
                                        .background(Color.black.opacity(0.6))
                                        .clipShape(Capsule())
                                } else {
                                    VStack(spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle")
                                            .font(.title)
                                            .foregroundColor(.white)
                                        Text(streamError.isEmpty ? "播放地址获取失败，请切换线路" : streamError)
                                            .font(.caption)
                                            .foregroundColor(.white)
                                        Button("重试") {
                                            Task { await loadStream() }
                                        }
                                        .font(.caption.bold())
                                        .foregroundColor(.pink)
                                    }
                                }
                            }
                        }
                    }
                    .frame(height: 230)
                    .background(Color.black)

                    // 左滑提示
                    Button {
                        store.enterShortMode()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "hand.draw")
                            Text("播放后左滑，进入沉浸式短视频模式（上下滑动切换）")
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.pink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color(.systemBackground))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(video.title)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(.primary)

                        HStack(spacing: 12) {
                            Label(video.author.isEmpty ? "黄果官方" : video.author, systemImage: "person.circle.fill")
                            Label(video.hotText + " 热度", systemImage: "flame.fill")
                            if video.score > 0 {
                                Label(String(format: "%.1f", video.score), systemImage: "star.fill")
                                    .foregroundColor(.orange)
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                        if !video.tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(video.tags, id: \.self) { t in
                                        Text("#\(t)")
                                            .font(.system(size: 11))
                                            .foregroundColor(.pink)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.pink.opacity(0.10))
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }

                        if !video.description.isEmpty {
                            Text(video.description)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .lineLimit(descExpanded ? nil : 3)
                                .onTapGesture { descExpanded.toggle() }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color(.systemBackground))

                    // 分集选择
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("选集")
                                .font(.system(size: 16, weight: .bold))
                            Text("共 \(episodes.count) 集 · 当前第 \(ep) 集")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Spacer()
                            if video.isFinished {
                                Text("已完结")
                                    .font(.system(size: 11))
                                    .foregroundColor(.green)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.green.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)], spacing: 8) {
                            ForEach(episodes) { item in
                                Button {
                                    store.setEp(item.ep)
                                } label: {
                                    Text(String(format: "%02d", item.ep))
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(item.ep == ep ? Color.pink : Color(.systemGray6))
                                        .foregroundColor(item.ep == ep ? .white : .primary)
                                        .cornerRadius(8)
                                }
                            }
                        }
                        if let cur = episodes.first(where: { $0.ep == ep }), !cur.title.isEmpty {
                            Text("本集：\(cur.title)")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(14)
                    .background(Color(.systemBackground))
                    .padding(.top, 8)

                    // 相关推荐
                    if !related.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("相关推荐")
                                .font(.system(size: 16, weight: .bold))
                            LazyVGrid(columns: [
                                GridItem(.flexible(), spacing: 10),
                                GridItem(.flexible(), spacing: 10)
                            ], spacing: 12) {
                                ForEach(related) { v in
                                    VideoCard(video: v)
                                        .onTapGesture { store.openDetail(v) }
                                }
                            }
                        }
                        .padding(14)
                        .padding(.bottom, 30 + geo.safeAreaInsets.bottom)
                    }
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 30)
                    .onChanged { value in
                        if dragStart == nil { dragStart = value.startLocation }
                    }
                    .onEnded { value in
                        defer { dragStart = nil }
                        let dx = value.location.x - value.startLocation.x
                        let dy = value.location.y - value.startLocation.y
                        if dx < -60 && abs(dx) > abs(dy) * 1.4 {
                            store.enterShortMode()
                        }
                    }
            )

            // 悬浮返回栏
            HStack(spacing: 10) {
                Button {
                    store.screen = .home
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                }
                Spacer()
                Button {
                    store.enterShortMode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 12))
                        Text("短视频")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, geo.safeAreaInsets.top + 8)
        }
        }
        .navigationBarHidden(true)
        .task(id: "\(video.id)-\(ep)") {
            await loadStream()
        }
    }

    private func loadStream() async {
        loadingStream = true
        streamError = ""
        let url = await api.fetchPlayback(id: video.id, ep: ep)
        streamURL = url
        loadingStream = false
        if url == nil { streamError = "请尝试切换线路或重试" }
    }
}
