import Foundation

/// Um papel de parede "Aerial" da Apple que já foi baixado pro Mac.
struct Aerial: Identifiable, Hashable {
    let id: String
    let name: String
    let videoURL: URL
    let thumbnailURL: URL?
    let isReplaced: Bool
}

/// Lê e troca os vídeos dos aerials em ~/Library/Application Support/com.apple.wallpaper.
enum AerialStore {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let base = home.appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials")
    static let videos = base.appendingPathComponent("videos")
    static let thumbnails = base.appendingPathComponent("thumbnails")
    static let manifest = base.appendingPathComponent("manifest/entries.json")
    static let backup = home.appendingPathComponent("Library/Application Support/MotionWall/backup")

    /// Aerials que têm vídeo baixado (só esses dá pra substituir).
    static func downloaded() -> [Aerial] {
        let fm = FileManager.default
        let names = manifestNames()
        let files = (try? fm.contentsOfDirectory(at: videos, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "mov" }
            .map { url in
                let id = url.deletingPathExtension().lastPathComponent
                let thumb = thumbnails.appendingPathComponent("\(id).png")
                return Aerial(
                    id: id,
                    name: names[id] ?? id,
                    videoURL: url,
                    thumbnailURL: fm.fileExists(atPath: thumb.path) ? thumb : nil,
                    isReplaced: fm.fileExists(atPath: backupURL(id).path)
                )
            }
            .sorted { $0.name < $1.name }
    }

    /// Coloca `video` no lugar do aerial. Faz backup do original da Apple na primeira vez.
    static func install(_ video: URL, over aerial: Aerial) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: backup, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: backupURL(aerial.id).path) {
            try fm.copyItem(at: aerial.videoURL, to: backupURL(aerial.id))
        }
        try replace(aerial.videoURL, with: video, keepSource: false)
        restartWallpaperAgent()
    }

    /// Volta o vídeo original da Apple.
    static func restore(_ aerial: Aerial) throws {
        let original = backupURL(aerial.id)
        guard FileManager.default.fileExists(atPath: original.path) else { return }
        try replace(aerial.videoURL, with: original, keepSource: false)
        restartWallpaperAgent()
    }

    static func restartWallpaperAgent() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["WallpaperAgent"]
        try? p.run()
        p.waitUntilExit()
    }

    // MARK: - Privado

    private static func backupURL(_ id: String) -> URL {
        backup.appendingPathComponent("\(id).mov")
    }

    private static func replace(_ target: URL, with source: URL, keepSource: Bool) throws {
        let fm = FileManager.default
        // Copia pra uma pasta temporária no mesmo volume do destino e troca de uma vez só,
        // assim o sistema nunca vê um arquivo pela metade.
        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: target, create: true)
        let staged = staging.appendingPathComponent(target.lastPathComponent)
        if keepSource { try fm.copyItem(at: source, to: staged) } else { try fm.moveItem(at: source, to: staged) }
        _ = try fm.replaceItemAt(target, withItemAt: staged)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        try? fm.removeItem(at: staging)
    }

    private static func manifestNames() -> [String: String] {
        guard let data = try? Data(contentsOf: manifest),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = json["assets"] as? [[String: Any]] else { return [:] }
        var out: [String: String] = [:]
        for a in assets {
            if let id = a["id"] as? String, let name = a["accessibilityLabel"] as? String { out[id] = name }
        }
        return out
    }
}
