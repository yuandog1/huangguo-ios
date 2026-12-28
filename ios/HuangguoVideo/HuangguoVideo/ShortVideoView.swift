import SwiftUI

struct ShortVideoView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var api = HGAPI.shared
    @State private var streamURL: String?
    @State private var offsetY: CGFloat = 0
    @State private var showingEpisodes = false
    @State private var liked = false
    @State private var collected = false
    @State private var paused = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                if let video = store.currentVideo {
                    ZStack {
                        if let url = streamURL {
                            HGPlayerView(url: url, fill: true, muted: false, autoPlay: !paused, showsControls: false)
                                .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            AsyncImage(url: video.coverURL) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    Color.black
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .blur(radius: 4)
                            ProgressView("正在加载播放源…")
                                .foregroundColor(.white)
                        }

                        // 顶部渐变与返回
                        VStack {
                            HStack {
                                Button {
                                    store.screen = .detail
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "chevron.left")
                                        Text("返回详情")
                                    }
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.black.opacity(0.45))
                                    .clipShape(Capsule())
                                }
                                Spacer()
                                Text("短视频模式")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.9))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color.black.opacity(0.45))
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 8)
                            Spacer()
                        }

                        // 点击暂停/播放
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { paused.toggle() }

                        if paused {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 64))
                                .foregroundColor(.white.opacity(0.85))
                        }

                        // 右侧操作栏
                        VStack(spacing: 20) {
                            actionButton(system: liked ? "heart.fill" : "heart",
                                         text: liked ? "已赞" : "点赞",
                                         color: liked ? .pink : .white) {
                                liked.toggle()
                            }
                            actionButton(system: collected ? "bookmark.fill" : "bookmark",
                                         text: collected ? "已藏" : "收藏",
                                         color: collected ? .yellow : .white) {
                                collected.toggle()
                            }
                            actionButton(system: "list.bullet", text: "选集", color: .white) {
                                showingEpisodes = true
                            }
                            actionButton(system: "square.and.arrow.up", text: "分享", color: .white) {
                                store.showToast("已复制《\(video.title)》")
                            }
                        }
                        .padding(.trailing, 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)

                        // 底部信息
                        VStack(alignment: .leading, spacing: 8) {
                            Text("@\(video.author.isEmpty ? "黄果官方" : video.author)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                            Text(video.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(2)
                            if !video.description.isEmpty {
                                Text(video.description)
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.85))
                                    .lineLimit(2)
                            }
                            HStack(spacing: 8) {
                                ForEach(video.tags.prefix(3), id: \.self) { t in
                                    Text("#\(t)")
                                        .font(.system(size: 11))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.white.opacity(0.2))
                                        .clipShape(Capsule())
                                }
                            }
                            HStack {
                                Text("第 \(store.currentEp)/\(max(1, video.episodeCount)) 集")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.white)
                                Spacer()
                                Text("上下滑动切换 · \(store.shortIndex + 1)/\(store.shortQueue.count)")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.7))
                            }
                            .padding(.top, 4)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .background(
                            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
                                .ignoresSafeArea()
                        )
                    }
                    .offset(y: offsetY)
                    .gesture(
                        DragGesture()
                            .onChanged { v in offsetY = v.translation.height * 0.35 }
                            .onEnded { v in
                                let dy = v.translation.height
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    offsetY = 0
                                }
                                if dy < -60 { store.moveShort(by: 1) }
                                else if dy > 60 { store.moveShort(by: -1) }
                            }
                    )
                    .sheet(isPresented: $showingEpisodes) {
                        ShortEpisodeSheet(video: video, currentEp: store.currentEp) { ep in
                            store.setEp(ep)
                            showingEpisodes = false
                        }
                    }
                    .task(id: "\(video.id)-\(store.currentEp)") {
                        await loadStream(video.id)
                    }
                }
            }
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                if let t = store.toast {
                    Text(t)
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.7))
                        .clipShape(Capsule())
                        .padding(.top, 60)
                }
            }
        }
    }

    private func actionButton(system: String, text: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: system)
                    .font(.system(size: 26))
                    .foregroundColor(color)
                Text(text)
                    .font(.system(size: 11))
                    .foregroundColor(.white)
            }
        }
    }

    private func loadStream(_ vid: String) async {
        streamURL = nil
        let url = await api.fetchPlayback(id: vid, ep: store.currentEp)
            ?? (store.currentEp == 1 ? api.localVideo(id: vid)?.snapshotStream : nil)
        streamURL = url
    }
}

struct ShortEpisodeSheet: View {
    let video: HGVideo
    let currentEp: Int
    let pick: (Int) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 10)], spacing: 10) {
                    ForEach(1...max(1, video.episodeCount), id: \.self) { ep in
                        Button { pick(ep) } label: {
                            Text(String(format: "%02d", ep))
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(ep == currentEp ? Color.pink : Color(.systemGray6))
                                .foregroundColor(ep == currentEp ? .white : .primary)
                                .cornerRadius(8)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("选集 · \(video.title)")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
