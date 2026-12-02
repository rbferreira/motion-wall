import Foundation

/// Bloqueia a tela na hora, igual ao ⌃⌘Q.
enum LockScreen {
    static func lockNow() {
        // SACLockScreenImmediate é a mesma função que o menu  > Bloquear Tela usa.
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let sym = dlsym(handle, "SACLockScreenImmediate") {
            typealias Fn = @convention(c) () -> Int32
            _ = unsafeBitCast(sym, to: Fn.self)()
            return
        }
        // Plano B: apaga a tela (bloqueia se "pedir senha imediatamente" estiver ligado).
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}
