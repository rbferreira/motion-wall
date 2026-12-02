import AVKit
import SwiftUI

/// Plays the preview muted and looping, just like it will run on the lock screen.
struct PreviewPlayer: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var url: URL?
        var looper: AVPlayerLooper?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating      // shows on hover; lets you pause and scrub
        view.videoGravity = .resizeAspectFill
        view.showsFullScreenToggleButton = true
        load(url, into: view, context.coordinator)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if context.coordinator.url != url { load(url, into: view, context.coordinator) }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        view.player?.pause()
        coordinator.looper = nil
        view.player = nil
    }

    private func load(_ url: URL, into view: AVPlayerView, _ c: Coordinator) {
        view.player?.pause()
        let player = AVQueuePlayer()
        player.isMuted = true
        c.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        c.url = url
        view.player = player
        player.play()
    }
}
