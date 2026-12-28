import SwiftUI

struct DetailView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var api = HGAPI.shared
    @ObservedObject var downloads = DownloadManager.shared
    @State private var streamURL: String?
    @State private var loadingStream = true
    @State private var streamError = ""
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
                                HGCoverImage(url: video.coverURL)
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

                    // 缓存当前集
                    downloadCard
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Color(.systemBackground))
                        .padding(.top, 8)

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
                                        .overlay(alignment: .topTrailing) {
                                            episodeBadge(item.ep)
                                                .font(.system(size: 10))
                                                .padding(3)
                                        }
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
                                        .onTapGesture { store.openDetail(v, from: store.detailBackScreen) }
                                }
                            }
                        }
                        .padding(14)
                        .padding(.bottom, 30 + geo.safeAreaInsets.bottom)
                    }
                }
            }

            // 悬浮返回栏
            HStack(spacing: 10) {
                Button {
                    store.screen = store.detailBackScreen
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                }
                Spacer()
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

    // MARK: - 缓存 UI

    private var downloadTask: HGDownloadTask? {
        downloads.task(videoID: video.id, ep: ep)
    }

    private var downloadTint: Color {
        guard let t = downloadTask else { return .pink }
        switch t.status {
        case .failed: return .red
        case .completed: return .green
        case .paused: return .orange
        default: return .pink
        }
    }

    private var downloadIcon: String {
        guard let t = downloadTask else { return "arrow.down.circle" }
        switch t.status {
        case .queued: return "clock"
        case .downloading: return "arrow.down.circle.fill"
        case .paused: return "pause.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        case .completed: return "checkmark.circle.fill"
        }
    }

    private var downloadTitle: String {
        guard let t = downloadTask else { return "缓存本集 · 离线观看" }
        switch t.status {
        case .queued: return "排队等待缓存"
        case .downloading: return "正在缓存 · \(t.percentText)"
        case .paused: return "已暂停 · \(t.percentText)"
        case .failed: return "缓存失败"
        case .completed: return "已缓存 · 可离线播放"
        }
    }

    private var downloadDetailText: String {
        guard let t = downloadTask else { return "下载到本机，断网也能看" }
        switch t.status {
        case .queued:
            if t.completedSegments > 0 {
                return "已缓存 \(t.completedSegments)/\(t.totalSegments) 段，等待继续"
            }
            return "正在等待前面的任务完成"
        case .downloading:
            let prefix = t.stage.isEmpty ? "下载中" : t.stage
            return "\(prefix) · \(HGFormat.bytes(t.bytesDownloaded))"
        case .paused:
            return "\(t.completedSegments)/\(t.totalSegments) 段 · \(HGFormat.bytes(t.bytesDownloaded))，已下载部分保留"
        case .failed:
            return t.errorMessage ?? "请点击重试"
        case .completed:
            return "\(HGFormat.bytes(t.totalBytes)) · 保存在本机，可离线播放"
        }
    }

    private var downloadActionTitle: String {
        guard let t = downloadTask else { return "缓存" }
        switch t.status {
        case .queued, .downloading: return "暂停"
        case .paused: return "继续"
        case .failed: return "重试"
        case .completed: return "已缓存"
        }
    }

    private var downloadCard: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(downloadTint.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: downloadIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(downloadTint)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(downloadTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                if let t = downloadTask, t.status != .completed {
                    ProgressView(value: min(max(t.progress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(downloadTint)
                }
                Text(downloadDetailText)
                    .font(.system(size: 11))
                    .foregroundColor(downloadTask?.status == .failed ? .red : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button {
                handleDownloadTap()
            } label: {
                Text(downloadActionTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(downloadTask?.status == .completed ? .secondary : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(downloadTask?.status == .completed ? Color(.systemGray5) : downloadTint)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(downloadTask?.status == .completed)
        }
    }

    @ViewBuilder
    private func episodeBadge(_ episode: Int) -> some View {
        if let t = downloads.task(videoID: video.id, ep: episode) {
            switch t.status {
            case .completed:
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
            case .downloading, .queued:
                Image(systemName: "arrow.down.circle.fill").foregroundColor(.pink)
            case .paused:
                Image(systemName: "pause.circle.fill").foregroundColor(.orange)
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").foregroundColor(.red)
            }
        }
    }

    private func handleDownloadTap() {
        guard let t = downloadTask else {
            downloads.enqueue(video: video, ep: ep)
            store.showToast("已加入缓存，可在「我的」查看进度")
            return
        }
        switch t.status {
        case .queued, .downloading:
            downloads.pause(t)
            store.showToast("已暂停缓存")
        case .paused, .failed:
            downloads.resume(t)
            store.showToast("已继续缓存")
        case .completed:
            break
        }
    }

    private func loadStream() async {
        loadingStream = true
        streamError = ""
        streamURL = nil
        if let local = downloads.localPlaybackURLString(videoID: video.id, ep: ep) {
            streamURL = local
            loadingStream = false
            return
        }
        let url = await api.fetchPlayback(id: video.id, ep: ep)
        if Task.isCancelled { return }
        streamURL = url
        loadingStream = false
        if url == nil { streamError = "请尝试切换线路或重试" }
    }
}
