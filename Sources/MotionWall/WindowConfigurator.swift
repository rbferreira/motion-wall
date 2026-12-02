import AppKit
import SwiftUI

/// Deixa a barra de título no estilo "unificado" (52 pt, como Finder/Safari): os botões
/// vermelho/amarelo/verde ficam centralizados verticalmente e o nosso cabeçalho cabe
/// com folga na mesma faixa. A toolbar é vazia; o conteúdo é desenhado pelo SwiftUI.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ConfigView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ConfigView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.toolbar == nil else { return }
            let toolbar = NSToolbar(identifier: "MotionWallToolbar")
            toolbar.showsBaselineSeparator = false
            window.toolbar = toolbar
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
        }
    }
}
