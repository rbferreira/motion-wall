import SwiftUI

@main
struct MotionWallApp: App {
    @StateObject private var model = AppModel()

    init() {
        // Needed when running straight from `swift run`, outside an .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
    }

    var body: some Scene {
        Window("Motion Wall", id: "main") {
            ContentView()
                .environmentObject(model)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
                // delete the temporary preview on quit
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.cancelPreview()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 770, height: 750)
        .windowResizability(.contentMinSize)
    }
}
