import AVKit
import SwiftUI

/// Toca a prévia em loop, sem som, igual vai rodar na tela de bloqueio.
struct PreviewPlayer: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var url: URL?
        var looper: AVPlayerLooper?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating      // aparece ao passar o mouse, dá pra pausar e arrastar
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
