import Foundation

/// Locks the screen right away, like ⌃⌘Q.
enum LockScreen {
    static func lockNow() {
        // SACLockScreenImmediate is the same function the  › Lock Screen menu item uses.
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let sym = dlsym(handle, "SACLockScreenImmediate") {
            typealias Fn = @convention(c) () -> Int32
            _ = unsafeBitCast(sym, to: Fn.self)()
            return
        }
        // Fallback: put the display to sleep (locks if "require password immediately" is on).
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}
