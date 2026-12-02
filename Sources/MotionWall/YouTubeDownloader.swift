import Foundation

/// Downloads videos from YouTube (and any other site yt-dlp supports) right from the app.
/// Video only, in the best available quality — audio isn't used for the wallpaper.
enum YouTubeDownloader {
    enum Failure: LocalizedError {
        case missing, invalidLink, failed(String)
        var errorDescription: String? {
            switch self {
            case .missing: String(localized: "yt-dlp not found. In Terminal: brew install yt-dlp")
            case .invalidLink: String(localized: "That doesn't look like a link. Paste the full video address (https://…).")
            case .failed(let m): String(localized: "Couldn't download.\n\(m)")
            }
        }
    }

    static var isAvailable: Bool { VideoConverter.tool("yt-dlp") != nil }

    /// Where downloaded videos are saved.
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")

    /// Downloads and returns the file path. `progress` goes from 0 to 1.
    static func download(_ link: String, to folder: URL = folder,
                         progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let ytdlp = VideoConverter.tool("yt-dlp") else { throw Failure.missing }
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: link), let scheme = url.scheme, scheme.hasPrefix("http") else {
            throw Failure.invalidLink
        }

        let r = try await VideoConverter.run(ytdlp, [
            "--no-playlist",                 // a link with &list=… downloads just that video
            "-f", "bv*/b",                   // video only; if there is no separate stream, the best combined one
            // Preference order: resolution (up to 8K) > fps > SDR (the app doesn't convert HDR)
            // > direct download > more bits. Without this yt-dlp prefers AV1 even when it
            // has half the data of VP9 at the same resolution.
            "-S", "res,fps,+hdr,proto,vbr",
            "-P", folder.path,
            "-o", "%(title).150B [%(id)s].%(ext)s",
            "--progress", "--newline",
            "--progress-template", "download:MWPROG %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s",
            "--print", "after_move:MWFILE %(filepath)s",
            "--", url.absoluteString,
        ]) { line in
            // MWPROG <downloaded> <total> <estimated total>
            guard line.hasPrefix("MWPROG ") else { return }
            let parts = line.split(separator: " ").dropFirst().map { Double($0) }
            if let done = parts[safe: 0] ?? nil, let total = (parts[safe: 1] ?? nil) ?? (parts[safe: 2] ?? nil), total > 0 {
                progress(min(done / total, 1))
            }
        }
        if Task.isCancelled { throw CancellationError() }
        guard r.status == 0,
              let line = r.stdout.split(separator: "\n").last(where: { $0.hasPrefix("MWFILE ") })
        else {
            let msg = r.stderr.split(separator: "\n").filter { $0.contains("ERROR") }.last.map(String.init)
                ?? r.stderr.split(separator: "\n").suffix(2).joined(separator: "\n")
            throw Failure.failed(msg)
        }
        progress(1)
        return URL(fileURLWithPath: String(line.dropFirst("MWFILE ".count)))
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
