import SwiftUI

@main
struct MotionWallApp: App {
    @StateObject private var model = AppModel()

    init() {
        // Necessário quando roda direto pelo `swift run`, fora de um .app.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
    }

    var body: some Scene {
        Window("Motion Wall", id: "main") {
            ContentView()
                .environmentObject(model)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
                // apaga a prévia temporária ao sair
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.cancelPreview()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 770, height: 750)
        .windowResizability(.contentMinSize)
    }
}
