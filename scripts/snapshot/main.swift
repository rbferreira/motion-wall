import AppKit
import SwiftUI

// Renders the app window to a PNG without needing screen-recording permission.
// Run it through scripts/snapshot.sh, which puts the translations next to the binary.
// usage: Snapshot <out.png> [video|-] [width] [height] [dark|light] [wait_s]
let args = CommandLine.arguments
let out = URL(fileURLWithPath: args[1])
let video = args.count > 2 && args[2] != "-" ? URL(fileURLWithPath: args[2]) : nil
let w = args.count > 3 ? Double(args[3])! : 680
let h = args.count > 4 ? Double(args[4])! : 760
let scheme = args.count > 5 ? args[5] : "dark"
let wait = args.count > 6 ? Double(args[6])! : 6

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
// Outside an .app there's no icon; use the repo's (the script runs from the project root).
if let icon = NSImage(contentsOfFile: "Resources/AppIcon.icns") { app.applicationIconImage = icon }
app.appearance = NSAppearance(named: scheme == "dark" ? .darkAqua : .aqua)

MainActor.assumeIsolated {
    let model = AppModel()
    if let video { model.choose(video) }
    let host = NSHostingView(rootView: ContentView().environmentObject(model))
    let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: w, height: h),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.appearance = app.appearance
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.contentView = host
    window.orderFrontRegardless()   // off-screen
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
        host.layoutSubtreeIfNeeded()
        // capture our own window (no screen-recording permission needed for that)
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW)
        let fn = unsafeBitCast(dlsym(h, "CGWindowListCreateImage")!, to: Fn.self)
        // kCGWindowListOptionIncludingWindow = 8, kCGWindowImageBoundsIgnoreFraming = 1, BestResolution = 8
        // the window server occasionally isn't ready yet; retry a few times
        var captured: CGImage?
        for _ in 0..<10 {
            captured = fn(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue()
            if captured != nil { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        guard let img = captured else { print("capture failed"); exit(1) }
        let rep = NSBitmapImageRep(cgImage: img)
        try! rep.representation(using: .png, properties: [:])!.write(to: out)
        print("ok", out.path)
        exit(0)
    }
}
app.run()
