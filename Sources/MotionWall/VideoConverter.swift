import AppKit
import Foundation

/// What ffprobe found out about the chosen video.
struct VideoInfo: Equatable {
    let duration: Double
    let width: Int
    let height: Int
    /// Frame rate as ffmpeg writes it (e.g. "24000/1001").
    let frameRate: String

    var fps: Double {
        let parts = frameRate.split(separator: "/").compactMap { Double($0) }
        guard let n = parts.first, n > 0 else { return 24 }
        return parts.count == 2 && parts[1] > 0 ? n / parts[1] : n
    }
    var frameDuration: Double { 1 / fps }
    /// Last instant a frame can be grabbed from.
    var lastFrameTime: Double { max(duration - frameDuration, 0) }
}

/// What the user picks on the timeline. Times are in the source video.
///
/// How macOS uses the video (as seen in the WallpaperAerialsExtension logs):
/// - the still desktop wallpaper is the video's **frame at time zero**;
/// - on the lock screen the video plays from 0 and loops on its own when it ends;
/// - on unlock it slows down and settles back on the still frame.
///
/// So the generated video starts (and ends, so the loop doesn't jump) on the chosen frame:
///
///     [wallpaper → end]  +  fade  +  [start → wallpaper]
struct ConversionPlan: Equatable {
    var start: Double = 0
    var wallpaper: Double = 0
    var end: Double = 30

    /// Same format as Apple's aerials: HEVC Main10 3840x2160 at 240 fps.
    static let width = 3840
    static let height = 2160
    static let crossfade: Double = 1
    static let minRange: Double = 1
    /// Apple's aerials are 5 min long. Anything longer just wastes space.
    static let maxLength: Double = 300

    /// Suggestion: the first 30 s (or the whole clip), wallpaper frame in the middle.
    static func suggested(for info: VideoInfo) -> ConversionPlan {
        let end = min(info.lastFrameTime, 30)
        return ConversionPlan(start: 0, wallpaper: end / 2, end: end)
    }
}

/// The concrete pieces ffmpeg will stitch together.
struct Timeline: Equatable {
    let w: Double   // wallpaper frame
    let a: Double   // length of [w → end], including the end frame
    let s: Double   // start
    let b: Double   // length of [start → w], including frame w
    let fade: Double

    init(info: VideoInfo, plan: ConversionPlan) {
        let f = info.frameDuration
        w = plan.wallpaper
        s = plan.start
        a = plan.end + f - plan.wallpaper
        b = plan.wallpaper + f - plan.start
        // crossfade at the end → start seam, if both sides are long enough
        let c = ConversionPlan.crossfade
        fade = a >= 2 * c && b >= 2 * c ? c : 0
    }

    var duration: Double { a + b - fade }
}

enum ConverterError: LocalizedError {
    case ffmpegMissing
    case probeFailed(String)
    case ffmpegFailed(String)

    var errorDescription: String? {
        switch self {
        case .ffmpegMissing: String(localized: "ffmpeg not found. In Terminal: brew install ffmpeg")
        case .probeFailed(let msg): String(localized: "Couldn't read this video.\n\(msg)")
        case .ffmpegFailed(let msg): String(localized: "Conversion failed.\n\(msg)")
        }
    }
}

enum VideoConverter {
    static func tool(_ name: String) -> URL? {
        ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
            .map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var isAvailable: Bool { tool("ffmpeg") != nil && tool("ffprobe") != nil }

    static func probe(_ url: URL) async throws -> VideoInfo {
        guard let ffprobe = tool("ffprobe") else { throw ConverterError.ffmpegMissing }
        let r = try await run(ffprobe, [
            "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=width,height,r_frame_rate:format=duration",
            "-of", "json", url.path,
        ])
        guard r.status == 0,
              let json = try? JSONSerialization.jsonObject(with: Data(r.stdout.utf8)) as? [String: Any],
              let stream = (json["streams"] as? [[String: Any]])?.first,
              let w = stream["width"] as? Int, let h = stream["height"] as? Int,
              let d = Double((json["format"] as? [String: Any])?["duration"] as? String ?? "")
        else { throw ConverterError.probeFailed(r.stderr.lastLines(3)) }
        let rate = stream["r_frame_rate"] as? String ?? "24/1"
        return VideoInfo(duration: d, width: w, height: h, frameRate: rate == "0/0" ? "24/1" : rate)
    }

    /// Filter that fills the whole 16:9 screen (crops the excess, no black bars).
    static func fillFilter(width: Int, height: Int) -> String {
        "scale=\(width):\(height):force_original_aspect_ratio=increase,crop=\(width):\(height),setsar=1"
    }

    /// A frame cropped the way it will look. It is exactly the frame the final
    /// video uses for this time (same `-ss`).
    static func frame(_ url: URL, at time: Double, width: Int = 960, height: Int = 540) async -> NSImage? {
        guard let ffmpeg = tool("ffmpeg") else { return nil }
        let out = tempURL("frame", "jpg")
        defer { try? FileManager.default.removeItem(at: out) }
        let r = try? await run(ffmpeg, [
            "-hide_banner", "-v", "error", "-y",
            "-ss", fmt(time), "-i", url.path,
            "-frames:v", "1", "-vf", fillFilter(width: width, height: height), out.path,
        ])
        guard r?.status == 0 else { return nil }
        return NSImage(contentsOf: out)
    }

    /// Filmstrip for the timeline (`count` frames side by side).
    static func filmstrip(_ url: URL, info: VideoInfo, count: Int = 14) async -> NSImage? {
        guard let ffmpeg = tool("ffmpeg"), count > 0 else { return nil }
        let out = tempURL("strip", "jpg")
        defer { try? FileManager.default.removeItem(at: out) }
        var args = ["-hide_banner", "-v", "error", "-y"]
        var filter = ""
        for i in 0..<count {
            let t = info.duration * (Double(i) + 0.5) / Double(count)
            args += ["-ss", fmt(t), "-i", url.path]
            filter += "[\(i):v]\(fillFilter(width: 160, height: 90)),trim=end_frame=1[v\(i)];"
        }
        filter += (0..<count).map { "[v\($0)]" }.joined() + "hstack=inputs=\(count)[v]"
        args += ["-filter_complex", filter, "-map", "[v]", "-frames:v", "1", out.path]
        let r = try? await run(ffmpeg, args)
        guard r?.status == 0 else { return nil }
        return NSImage(contentsOf: out)
    }

    /// Converts to the aerial format. `progress` goes from 0 to 1.
    ///
    /// 1. ffmpeg stitches the clip (starts and ends on the wallpaper frame)
    /// 2. ffmpeg scales it to 3840×2160
    /// 3. VideoToolbox re-encodes at 240 fps with temporal layers (see TemporalEncoder)
    static func convert(_ input: URL, info: VideoInfo, plan: ConversionPlan,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let ffmpeg = tool("ffmpeg") else { throw ConverterError.ffmpegMissing }
        let tl = Timeline(info: info, plan: plan)

        let period = try await makePeriod(ffmpeg, input, info: info, tl: tl) { progress($0 * 0.05) }
        defer { try? FileManager.default.removeItem(at: period) }

        // 4K, unique frames only (mpdecimate drops duplicates, common in anime) plus each
        // frame's scene-change score, so we never interpolate across a cut.
        let scaled = tempURL("scaled", "mov")
        let scenes = tempURL("scenes", "txt")
        defer {
            try? FileManager.default.removeItem(at: scaled)
            try? FileManager.default.removeItem(at: scenes)
        }
        try await ffmpegStep(ffmpeg, [
            "-i", period.path,
            "-vf", fillFilter(width: ConversionPlan.width, height: ConversionPlan.height)
                + ",mpdecimate,select='gte(scene\\,0)',metadata=print:key=lavfi.scene_score:file=\(scenes.path)",
            "-fps_mode", "vfr",
            "-c:v", "hevc_videotoolbox", "-profile:v", "main10", "-pix_fmt", "p010le",
            "-b:v", "80M", "-tag:v", "hvc1", "-an", scaled.path,
        ], total: tl.duration) { progress(0.05 + $0 * 0.15) }
        let cuts = sceneCuts(scenes)

        let out = tempURL("out", "mov")
        do {
            try await TemporalEncoder.encode(scaled, to: out, duration: tl.duration, cuts: cuts) { progress(0.2 + $0 * 0.8) }
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        progress(1)
        return out
    }

    /// Same assembly as the final result, but at 960×540 so it renders fast.
    static func previewClip(_ input: URL, info: VideoInfo, plan: ConversionPlan,
                            progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let ffmpeg = tool("ffmpeg") else { throw ConverterError.ffmpegMissing }
        let tl = Timeline(info: info, plan: plan)
        let period = try await makePeriod(ffmpeg, input, info: info, tl: tl) { progress($0 * 0.4) }
        defer { try? FileManager.default.removeItem(at: period) }
        let out = tempURL("preview", "mp4")
        do {
            try await ffmpegStep(ffmpeg, [
                "-i", period.path, "-vf", fillFilter(width: 960, height: 540),
                "-c:v", "h264_videotoolbox", "-b:v", "3M", "-pix_fmt", "yuv420p",
                "-an", "-movflags", "+faststart", out.path,
            ], total: tl.duration) { progress(0.4 + $0 * 0.6) }
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        progress(1)
        return out
    }

    // MARK: - Assembly

    /// Parses the `metadata=print` filter output and returns the times where a new scene starts.
    static func sceneCuts(_ file: URL, threshold: Double = 0.3) -> [Double] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var cuts: [Double] = []
        var time: Double?
        for line in text.split(separator: "\n") {
            if let r = line.range(of: "pts_time:") {
                time = Double(line[r.upperBound...].prefix { !$0.isWhitespace })
            } else if line.hasPrefix("lavfi.scene_score="), let t = time,
                      let score = Double(line.dropFirst("lavfi.scene_score=".count)), score > threshold {
                cuts.append(t)
            }
        }
        return cuts
    }

    /// Builds [w → end] + seam + [start → w] at source resolution, nearly lossless.
    private static func makePeriod(_ ffmpeg: URL, _ input: URL, info: VideoInfo, tl: Timeline,
                                   progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let out = tempURL("period", "mov")
        let prep = "fps=\(info.frameRate),setpts=PTS-STARTPTS"
        let join = tl.fade > 0
            ? "xfade=transition=fade:duration=\(fmt(tl.fade)):offset=\(fmt(tl.a - tl.fade))"
            : "concat=n=2:v=1:a=0"
        do {
            try await ffmpegStep(ffmpeg, [
                "-ss", fmt(tl.w), "-t", fmt(tl.a), "-i", input.path,
                "-ss", fmt(tl.s), "-t", fmt(tl.b), "-i", input.path,
                "-filter_complex", "[0:v]\(prep)[a];[1:v]\(prep)[b];[a][b]\(join)[v]",
                "-map", "[v]", "-c:v", "libx264", "-crf", "8", "-preset", "veryfast", "-pix_fmt", "yuv420p",
                out.path,
            ], total: tl.duration, progress: progress)
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        return out
    }

    private static func ffmpegStep(_ ffmpeg: URL, _ args: [String], total: Double,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let r = try await run(ffmpeg, ["-hide_banner", "-y", "-nostats", "-progress", "pipe:1"] + args) { line in
            // ffmpeg -progress emits lines like "out_time_us=12345678"
            if line.hasPrefix("out_time_us="), let us = Double(line.dropFirst(12)), total > 0 {
                progress(min(max(us / 1_000_000 / total, 0), 1))
            }
        }
        if Task.isCancelled { throw CancellationError() }
        guard r.status == 0 else { throw ConverterError.ffmpegFailed(r.stderr.lastLines(4)) }
    }

    private static func tempURL(_ kind: String, _ ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("motionwall-\(kind)-\(UUID().uuidString).\(ext)")
    }

    private static func fmt(_ x: Double) -> String { String(format: "%.4f", x) }

    // MARK: - Running processes

    struct Result { let status: Int32; let stdout: String; let stderr: String }

    /// Runs the process. If the Task is cancelled, the process is terminated.
    static func run(_ exe: URL, _ args: [String],
                    onLine: (@Sendable (String) -> Void)? = nil) async throws -> Result {
        let p = Process()
        return try await withTaskCancellationHandler {
            try await start(p, exe, args, onLine: onLine)
        } onCancel: {
            if p.isRunning { p.terminate() }
        }
    }

    private static func start(_ p: Process, _ exe: URL, _ args: [String],
                              onLine: (@Sendable (String) -> Void)?) async throws -> Result {
        try await withCheckedThrowingContinuation { cont in
            p.executableURL = exe
            p.arguments = args
            // Apps launched from Finder don't have Homebrew on PATH; yt-dlp needs it (deno, ffmpeg).
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
            p.environment = env
            let outPipe = Pipe(), errPipe = Pipe()
            p.standardOutput = outPipe
            p.standardError = errPipe
            p.standardInput = FileHandle.nullDevice

            let collector = Collector()
            outPipe.fileHandleForReading.readabilityHandler = { h in
                let data = h.availableData
                guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
                collector.appendOut(s)
                if let onLine { s.split(separator: "\n").forEach { onLine(String($0)) } }
            }
            errPipe.fileHandleForReading.readabilityHandler = { h in
                let data = h.availableData
                guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
                collector.appendErr(s)
            }
            p.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                // drain whatever is left in the pipes
                if let s = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) { collector.appendOut(s) }
                if let s = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) { collector.appendErr(s) }
                let (o, e) = collector.snapshot()
                cont.resume(returning: Result(status: proc.terminationStatus, stdout: o, stderr: e))
            }
            if Task.isCancelled { cont.resume(throwing: CancellationError()); return }
            do { try p.run() } catch { cont.resume(throwing: error) }
        }
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var out = "", err = ""
        func appendOut(_ s: String) { lock.lock(); out += s; lock.unlock() }
        func appendErr(_ s: String) { lock.lock(); err += s; lock.unlock() }
        func snapshot() -> (String, String) { lock.lock(); defer { lock.unlock() }; return (out, err) }
    }
}

private extension String {
    func lastLines(_ n: Int) -> String {
        split(separator: "\n").suffix(n).joined(separator: "\n")
    }
}
