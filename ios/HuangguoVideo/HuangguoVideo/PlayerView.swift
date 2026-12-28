import SwiftUI
import AVKit
import AVFoundation

struct HGPlayerView: UIViewControllerRepresentable {
    let url: String?
    var fill: Bool = false
    var muted: Bool = false
    var autoPlay: Bool = true
    var showsControls: Bool = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        HGAudio.configure()
        let vc = AVPlayerViewController()
        vc.showsPlaybackControls = showsControls
        vc.updatesNowPlayingInfoCenter = false
        vc.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        context.coordinator.attach(url: url, to: vc, muted: muted, autoPlay: autoPlay)
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        vc.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        vc.showsPlaybackControls = showsControls
        if context.coordinator.currentURL != url {
            context.coordinator.attach(url: url, to: vc, muted: muted, autoPlay: autoPlay)
        } else {
            HGAudio.activate()
            vc.player?.isMuted = muted
            vc.player?.volume = 1.0
            if autoPlay { vc.player?.play() } else { vc.player?.pause() }
        }
    }

    final class Coordinator {
        var currentURL: String?
        // 离线播放时持有 AVAssetResourceLoader 的代理，避免被提前释放
        var offlineLoader: HGOfflineResourceLoader?

        func attach(url: String?, to vc: AVPlayerViewController, muted: Bool, autoPlay: Bool) {
            currentURL = url
            vc.player?.pause()
            vc.player = nil
            offlineLoader = nil
            guard let s = url, let u = URL(string: s) else { return }
            HGAudio.configure()

            let player: AVPlayer
            if HGOfflineResourceLoader.isOfflineURL(u), let taskID = HGOfflineResourceLoader.taskID(from: u) {
                let loader = HGOfflineResourceLoader(taskID: taskID)
                let asset = AVURLAsset(url: u)
                asset.resourceLoader.setDelegate(loader, queue: loader.queue)
                offlineLoader = loader
                player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            } else {
                player = AVPlayer(url: u)
            }
            player.isMuted = muted
            player.volume = 1.0
            player.appliesMediaSelectionCriteriaAutomatically = true
            vc.player = player
            if autoPlay { player.play() }
        }
    }
}
