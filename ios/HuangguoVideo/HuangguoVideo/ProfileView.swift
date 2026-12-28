import SwiftUI
import UIKit

struct ProfileView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var downloads = DownloadManager.shared
    @State private var showingSources = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        storageCard

                        if downloads.tasks.isEmpty {
                            emptyState
                        } else {
                            if !downloads.activeTasks.isEmpty {
                                activeSection
                            }
                            if !downloads.completedTasks.isEmpty {
                                completedSection
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 88 + geo.safeAreaInsets.bottom)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                topBar
            }
        }
        .sheet(isPresented: $showingSources) {
            SourceSettingsView(api: HGAPI.shared)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Text("我的")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.primary)
            Spacer()
            Button {
                showingSources = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                    Text("视频源")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(.systemBackground))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color(.separator), lineWidth: 0.6))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color(.systemGroupedBackground).ignoresSafeArea(edges: .top))
    }

    private var storageCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 52, height: 52)
                Image(systemName: "arrow.down.to.line.alt")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("离线缓存")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                Text("已缓存 \(downloads.completedTasks.count) 集 · 占用 \(HGFormat.bytes(downloads.totalDiskBytes))")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.92))
                Text(storageSubtitle)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.82))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.98, green: 0.36, blue: 0.55),
                    Color(red: 0.58, green: 0.36, blue: 0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.pink.opacity(0.18), radius: 8, y: 4)
    }

    private var storageSubtitle: String {
        let active = downloads.activeTasks.count
        if active > 0 { return "\(active) 个任务进行中，保持 App 在前台可加快缓存" }
        return "缓存完成后无需网络，直接在「已缓存」中播放"
    }

    private var activeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("缓存任务")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
                Spacer()
                Text("\(downloads.activeTasks.count) 个")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(downloads.activeTasks) { task in
                    DownloadTaskRow(task: task, onPlay: nil)
                }
            }
        }
    }

    private var completedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("已缓存")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.primary)
                Spacer()
                Text("\(downloads.completedTasks.count) 集 · 可离线播放")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(downloads.completedTasks) { task in
                    DownloadTaskRow(task: task, onPlay: {
                        store.openDetail(task.video, ep: task.ep, from: .profile)
                    })
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 44))
                .foregroundColor(.secondary.opacity(0.55))
            Text("还没有缓存任务")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)
            Text("在视频详情页点击「缓存」，即可把当前剧集下载到本机离线观看")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
    }
}

struct DownloadTaskRow: View {
    let task: HGDownloadTask
    let onPlay: (() -> Void)?
    @ObservedObject var downloads = DownloadManager.shared

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            cover
            info
            Spacer(minLength: 2)
            actions
        }
        .padding(10)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Color.black.opacity(0.03), radius: 3, y: 1)
    }

    private var cover: some View {
        ZStack(alignment: .bottomTrailing) {
            HGTaskCover(task: task)
                .frame(width: 84, height: 52)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(task.episodeLabel)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.62))
                .clipShape(Capsule())
                .padding(4)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if task.status == .completed { onPlay?() }
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)

            Text(statusLine)
                .font(.system(size: 11))
                .foregroundColor(statusColor)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if task.status != .completed {
                ProgressView(value: min(max(task.progress, 0), 1))
                    .progressViewStyle(.linear)
                    .tint(progressTint)
                Text(progressLine)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 4) {
            iconButton(primaryIcon, tint: .pink) { handlePrimary() }
            iconButton("trash", tint: Color.gray) { downloads.remove(task) }
        }
    }

    private var primaryIcon: String {
        switch task.status {
        case .completed, .paused: return "play.fill"
        case .failed: return "arrow.clockwise"
        case .queued, .downloading: return "pause.fill"
        }
    }

    private func handlePrimary() {
        switch task.status {
        case .completed:
            onPlay?()
        case .paused, .failed:
            downloads.resume(task)
        case .queued, .downloading:
            downloads.pause(task)
        }
    }

    private func iconButton(_ name: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.12))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var statusLine: String {
        switch task.status {
        case .queued:
            if task.completedSegments > 0 {
                return "排队中 · 已缓存 \(task.completedSegments)/\(task.totalSegments) 段"
            }
            return "排队等待缓存"
        case .downloading:
            return task.stage.isEmpty ? "正在缓存" : task.stage
        case .paused:
            return "已暂停 · 已下载部分保留"
        case .completed:
            return "已缓存 · \(HGFormat.bytes(task.totalBytes)) · 可离线播放"
        case .failed:
            return task.errorMessage ?? "缓存失败，请重试"
        }
    }

    private var statusColor: Color {
        switch task.status {
        case .completed: return .green
        case .failed: return .red
        case .downloading: return .pink
        case .paused: return .orange
        case .queued: return Color.gray
        }
    }

    private var progressTint: Color {
        switch task.status {
        case .failed: return .red
        case .paused: return .orange
        case .queued: return .pink.opacity(0.55)
        default: return .pink
        }
    }

    private var progressLine: String {
        if task.totalSegments > 0 {
            return "\(task.percentText) · \(task.completedSegments)/\(task.totalSegments) 段 · \(HGFormat.bytes(task.bytesDownloaded))"
        }
        return "\(task.percentText) · \(HGFormat.bytes(task.bytesDownloaded))"
    }
}

struct HGTaskCover: View {
    let task: HGDownloadTask
    @State private var localImage: UIImage?

    var body: some View {
        ZStack {
            if let image = localImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                HGCoverImage(url: task.video.coverURL)
            }
        }
        .task(id: task.coverFile ?? "") {
            guard let name = task.coverFile else {
                localImage = nil
                return
            }
            let file = HGDownloadPaths.file(taskID: task.id, name: name)
            localImage = UIImage(contentsOfFile: file.path)
        }
    }
}
