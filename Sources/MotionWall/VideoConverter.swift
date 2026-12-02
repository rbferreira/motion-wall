import AppKit
import Foundation

/// O que o ffprobe descobriu sobre o vídeo escolhido.
struct VideoInfo: Equatable {
    let duration: Double
    let width: Int
    let height: Int
    /// Taxa de quadros como o ffmpeg escreve (ex.: "24000/1001").
    let frameRate: String

    var fps: Double {
        let parts = frameRate.split(separator: "/").compactMap { Double($0) }
        guard let n = parts.first, n > 0 else { return 24 }
        return parts.count == 2 && parts[1] > 0 ? n / parts[1] : n
    }
    var frameDuration: Double { 1 / fps }
    /// Último instante em que dá pra pegar um quadro.
    var lastFrameTime: Double { max(duration - frameDuration, 0) }
}

/// O que o usuário escolhe na barra de tempo. Tempos são do vídeo original.
///
/// Como o macOS usa o vídeo (visto nos logs do WallpaperAerialsExtension):
/// - o papel de parede parado é o **quadro do tempo zero** do vídeo;
/// - na tela de bloqueio o vídeo toca a partir do 0 e repete sozinho quando acaba;
/// - ao desbloquear, ele desacelera e assenta de volta no quadro parado.
///
/// Por isso o vídeo gerado começa (e termina, pro loop não pular) no quadro escolhido:
///
///     [papel de parede → fim]  +  fade  +  [início → papel de parede]
struct ConversionPlan: Equatable {
    var start: Double = 0
    var wallpaper: Double = 0
    var end: Double = 30

    /// Mesmo formato dos aerials da Apple: HEVC Main10 3840x2160 a 240 fps.
    static let width = 3840
    static let height = 2160
    static let crossfade: Double = 1
    static let minRange: Double = 1
    /// Os aerials da Apple têm 5 min. Mais que isso só ocupa espaço.
    static let maxLength: Double = 300

    /// Sugestão: os primeiros 30 s (ou o clipe todo), papel de parede no meio.
    static func suggested(for info: VideoInfo) -> ConversionPlan {
        let end = min(info.lastFrameTime, 30)
        return ConversionPlan(start: 0, wallpaper: end / 2, end: end)
    }
}

/// Os pedaços concretos que o ffmpeg vai montar.
struct Timeline: Equatable {
    let w: Double   // quadro do papel de parede
    let a: Double   // duração de [w → fim], incluindo o quadro do fim
    let s: Double   // início
    let b: Double   // duração de [início → w], incluindo o quadro w
    let fade: Double

    init(info: VideoInfo, plan: ConversionPlan) {
        let f = info.frameDuration
        w = plan.wallpaper
        s = plan.start
        a = plan.end + f - plan.wallpaper
        b = plan.wallpaper + f - plan.start
        // fade na emenda fim → início, se os dois lados tiverem tamanho pra isso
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
        case .ffmpegMissing: "ffmpeg não encontrado. Instale com: brew install ffmpeg"
        case .probeFailed(let msg): "Não consegui ler esse vídeo.\n\(msg)"
        case .ffmpegFailed(let msg): "A conversão falhou.\n\(msg)"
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

    /// Filtro que preenche a tela toda em 16:9 (corta as sobras, sem barra preta).
    static func fillFilter(width: Int, height: Int) -> String {
        "scale=\(width):\(height):force_original_aspect_ratio=increase,crop=\(width):\(height),setsar=1"
    }

    /// Um quadro já cortado do jeito que vai ficar. É exatamente o quadro que o
    /// vídeo final usa pra esse tempo (mesmo `-ss`).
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

    /// Faixa de miniaturas pra barra de tempo (`count` quadros lado a lado).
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

    /// Converte pro formato dos aerials. `progress` recebe de 0 a 1.
    ///
    /// 1. ffmpeg monta o trecho (começa e termina no papel de parede)
    /// 2. ffmpeg ajusta pra 3840×2160
    /// 3. VideoToolbox regrava a 240 fps com camadas temporais (ver TemporalEncoder)
    static func convert(_ input: URL, info: VideoInfo, plan: ConversionPlan,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let ffmpeg = tool("ffmpeg") else { throw ConverterError.ffmpegMissing }
        let tl = Timeline(info: info, plan: plan)

        let period = try await makePeriod(ffmpeg, input, info: info, tl: tl) { progress($0 * 0.05) }
        defer { try? FileManager.default.removeItem(at: period) }

        // 4K, só quadros únicos (mpdecimate tira os repetidos, comuns em anime) e a
        // pontuação de mudança de cena de cada um, pra não interpolar através de cortes.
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

    /// Mesma montagem do resultado final, mas em 960×540 pra sair rápido.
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

    // MARK: - Montagem

    /// Lê a saída do filtro `metadata=print` e devolve os instantes onde começa uma cena nova.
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

    /// Monta [w → fim] + emenda + [início → w] na resolução original, quase sem perda.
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
            // ffmpeg -progress manda linhas tipo "out_time_us=12345678"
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

    // MARK: - Rodar processos

    struct Result { let status: Int32; let stdout: String; let stderr: String }

    /// Roda o processo. Se a Task for cancelada, o processo é encerrado.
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
            // App aberto pelo Finder não tem o Homebrew no PATH; o yt-dlp precisa dele (deno, ffmpeg).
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
                // pega o que sobrou nos pipes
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
