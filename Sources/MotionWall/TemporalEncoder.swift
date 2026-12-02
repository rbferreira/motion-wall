import AVFoundation
import VideoToolbox

/// Grava o vídeo final no mesmo formato dos aerials da Apple: HEVC Main10, 240 fps,
/// com camadas temporais (quadros TSA). O ffmpeg não sabe gerar isso.
///
/// Por que importa: ao desbloquear, o macOS desacelera o vídeo até parar
/// (`VideoRamp`, "RAMP-DOWN switch from level 1 to level 2…"), decodificando mais
/// camadas temporais conforme desacelera. Sem elas a leitura falha
/// (`VideoSampleReadingErrors` Code=4) e o papel de parede fica preto.
///
/// Os 240 fps precisam ser quadros *diferentes*: se forem só repetidos, a
/// câmera lenta da desaceleração sai em trancos. Por isso os quadros do meio
/// são criados por interpolação de movimento (`VTFrameRateConversion`).
enum TemporalEncoder {
    static let fps: Int32 = 240
    /// Camada base a 15 fps → 240/15 = 16 = 2⁴ → 5 camadas, igual aos vídeos da Apple.
    static let baseLayerFPS: Double = 15
    static let bitrate = 30_000_000
    /// Intervalo máximo entre dois quadros pra interpolar. Mais que isso é cena parada:
    /// segura o quadro em vez de inventar movimento.
    static let maxInterpolationGap = 0.25

    enum Failure: LocalizedError {
        case noVideoTrack, session(OSStatus), reader(String), writer(String), interpolation(String)
        var errorDescription: String? {
            switch self {
            case .noVideoTrack: "Vídeo intermediário sem trilha de vídeo."
            case .session(let s): "VideoToolbox recusou o encoder (\(s))."
            case .reader(let m): "Falha lendo o vídeo intermediário: \(m)"
            case .writer(let m): "Falha gravando o vídeo final: \(m)"
            case .interpolation(let m): "Falha na interpolação: \(m)"
            }
        }
    }

    /// Lê `input` (quadros únicos, taxa variável), interpola até 240 fps e grava em `output`.
    /// `cuts`: instantes (s) em que começa uma cena nova; ali não interpola.
    static func encode(_ input: URL, to output: URL, duration: Double, cuts: [Double],
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: input)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideoTrack }
        let size = try await track.load(.naturalSize)
        let width = Int32(size.width), height = Int32(size.height)

        let interpolator = Interpolator(width: Int(width), height: Int(height))
        let pixelFormat = interpolator?.pixelFormat ?? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange

        let reader = try AVAssetReader(asset: asset)
        let readerOut = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        readerOut.alwaysCopiesSampleData = false
        reader.add(readerOut)
        guard reader.startReading() else { throw Failure.reader(reader.error?.localizedDescription ?? "?") }
        func nextFrame() -> Frame? {
            guard let s = readerOut.copyNextSampleBuffer(), let px = CMSampleBufferGetImageBuffer(s) else { return nil }
            return Frame(buffer: px, time: CMSampleBufferGetPresentationTimeStamp(s).seconds)
        }

        let session = try makeEncoder(width: width, height: height)
        defer { VTCompressionSessionInvalidate(session) }
        let sink = Sink(output: output)
        let frameDur = CMTime(value: 1, timescale: fps)

        func encodeFrame(_ px: CVPixelBuffer, tick: Int) throws {
            let t = CMTime(value: CMTimeValue(tick), timescale: fps)
            let status = VTCompressionSessionEncodeFrame(
                session, imageBuffer: px, presentationTimeStamp: t, duration: frameDur,
                frameProperties: nil, infoFlagsOut: nil
            ) { status, _, sample in
                if status == noErr, let sample { sink.append(sample) } else { sink.fail("encode \(status)") }
            }
            guard status == noErr else { throw Failure.session(status) }
            try sink.drain()
        }

        let total = Int((duration * Double(fps)).rounded())
        let isCut = { (t: Double) in cuts.contains { abs($0 - t) < 0.002 } }
        guard var a = nextFrame() else { throw Failure.reader(reader.error?.localizedDescription ?? "vídeo vazio") }
        var b = nextFrame()
        var tick = 0
        var previousPairEnd: Double? = nil

        while tick < total {
            try Task.checkCancellation()
            let t = Double(tick) / Double(fps)
            if let nb = b, t >= nb.time {
                a = nb
                b = nextFrame()
                continue
            }
            // ticks que caem entre a e b
            let endTick = b.map { min(total, Int((($0.time) * Double(fps)).rounded(.up))) } ?? total
            let ticks = Array(tick..<max(endTick, tick + 1))

            if let nb = b, let interpolator, !isCut(nb.time), nb.time - a.time <= maxInterpolationGap {
                let span = nb.time - a.time
                let phases = ticks.map { Float((Double($0) / Double(fps) - a.time) / span) }
                let mode: VTFrameRateConversionParameters.SubmissionMode =
                    previousPairEnd == a.time ? .sequential : .random
                let frames = try await interpolator.interpolate(from: a, to: nb, phases: phases, mode: mode)
                for (tk, px) in zip(ticks, frames) { try encodeFrame(px, tick: tk) }
                previousPairEnd = nb.time
            } else {
                for tk in ticks { try encodeFrame(a.buffer, tick: tk) }
                previousPairEnd = nil
            }
            tick = ticks.last! + 1
            progress(Double(tick) / Double(total))
        }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        try sink.drain()
        reader.cancelReading()
        interpolator?.end()
        try await sink.finish(at: CMTime(value: CMTimeValue(total), timescale: fps))
        progress(1)
    }

    struct Frame {
        let buffer: CVPixelBuffer
        let time: Double
    }

    private static func makeEncoder(width: Int32, height: Int32) throws -> VTCompressionSession {
        var sessionOut: VTCompressionSession?
        var status = VTCompressionSessionCreate(
            allocator: nil, width: width, height: height, codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &sessionOut)
        guard status == noErr, let session = sessionOut else { throw Failure.session(status) }
        let props: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: false,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_HEVC_Main10_AutoLevel,
            kVTCompressionPropertyKey_ExpectedFrameRate: fps,
            kVTCompressionPropertyKey_BaseLayerFrameRate: baseLayerFPS,
            kVTCompressionPropertyKey_AllowFrameReordering: true,
            kVTCompressionPropertyKey_AverageBitRate: bitrate,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: Int(fps) * 4,
            kVTCompressionPropertyKey_ColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kVTCompressionPropertyKey_TransferFunction: kCVImageBufferTransferFunction_ITU_R_709_2,
            kVTCompressionPropertyKey_YCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        ]
        for (k, v) in props {
            status = VTSessionSetProperty(session, key: k, value: v as CFTypeRef)
            guard status == noErr else { VTCompressionSessionInvalidate(session); throw Failure.session(status) }
        }
        VTCompressionSessionPrepareToEncodeFrames(session)
        return session
    }

    /// Cria quadros intermediários entre dois quadros reais (VTFrameRateConversion).
    final class Interpolator {
        let pixelFormat: OSType
        private let processor = VTFrameProcessor()
        private var pool: CVPixelBufferPool?
        /// O processador trabalha em lotes; mais que isso por chamada gasta memória à toa.
        private let batch = 16

        init?(width: Int, height: Int) {
            guard VTFrameRateConversionConfiguration.isSupported,
                  let config = VTFrameRateConversionConfiguration(
                      frameWidth: width, frameHeight: height, usePrecomputedFlow: false,
                      qualityPrioritization: .normal, revision: VTFrameRateConversionConfiguration.defaultRevision)
            else { return nil }
            let formats = config.supportedPixelFormats
            if formats.contains(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) {
                pixelFormat = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            } else if let first = formats.first {
                pixelFormat = first
            } else { return nil }

            var attrs = config.destinationPixelBufferAttributes
            attrs[kCVPixelBufferWidthKey as String] = width
            attrs[kCVPixelBufferHeightKey as String] = height
            attrs[kCVPixelBufferPixelFormatTypeKey as String] = pixelFormat
            guard CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool) == kCVReturnSuccess,
                  (try? processor.startSession(configuration: config)) != nil
            else { return nil }
        }

        func interpolate(from a: Frame, to b: Frame, phases: [Float],
                         mode: VTFrameRateConversionParameters.SubmissionMode) async throws -> [CVPixelBuffer] {
            var out: [CVPixelBuffer] = []
            out.reserveCapacity(phases.count)
            var pending: [(Int, Float)] = []
            for (i, p) in phases.enumerated() {
                if p <= 0.0005 { out.append(a.buffer) } else { pending.append((i, p)); out.append(a.buffer) }
            }
            var first = true
            for chunkStart in stride(from: 0, to: pending.count, by: batch) {
                let chunk = Array(pending[chunkStart..<min(chunkStart + batch, pending.count)])
                let dests = try chunk.map { (_, p) -> VTFrameProcessorFrame in
                    var px: CVPixelBuffer?
                    guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &px) == kCVReturnSuccess, let px,
                          let f = VTFrameProcessorFrame(buffer: px, presentationTimeStamp: CMTime(
                              seconds: a.time + Double(p) * (b.time - a.time), preferredTimescale: 240_000))
                    else { throw Failure.interpolation("sem buffer de saída") }
                    return f
                }
                guard let src = VTFrameProcessorFrame(buffer: a.buffer, presentationTimeStamp: CMTime(seconds: a.time, preferredTimescale: 240_000)),
                      let nxt = VTFrameProcessorFrame(buffer: b.buffer, presentationTimeStamp: CMTime(seconds: b.time, preferredTimescale: 240_000)),
                      let params = VTFrameRateConversionParameters(
                          sourceFrame: src, nextFrame: nxt, opticalFlow: nil,
                          interpolationPhase: chunk.map(\.1),
                          submissionMode: first ? mode : .sequentialReferencesUnchanged,
                          destinationFrames: dests)
                else { throw Failure.interpolation("parâmetros inválidos") }
                first = false
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    processor.process(parameters: params) { _, error in
                        if let error { cont.resume(throwing: Failure.interpolation(error.localizedDescription)) }
                        else { cont.resume() }
                    }
                }
                for ((i, _), d) in zip(chunk, dests) { out[i] = d.buffer }
            }
            return out
        }

        func end() { processor.endSession() }
    }

    /// Recebe os quadros comprimidos (em outra thread) e grava no .mov.
    private final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var pending: [CMSampleBuffer] = []
        private var error: String?
        private let output: URL
        private var writer: AVAssetWriter?
        private var input: AVAssetWriterInput?

        init(output: URL) { self.output = output }

        func append(_ s: CMSampleBuffer) { lock.lock(); pending.append(s); lock.unlock() }
        func fail(_ m: String) { lock.lock(); error = m; lock.unlock() }

        func drain() throws {
            lock.lock()
            let batch = pending; pending.removeAll()
            let err = error
            lock.unlock()
            if let err { throw Failure.writer(err) }
            for s in batch {
                if writer == nil { try start(with: s) }
                guard let input, let writer else { return }
                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed { throw Failure.writer(writer.error?.localizedDescription ?? "?") }
                    usleep(500)
                }
                guard input.append(s) else { throw Failure.writer(writer.error?.localizedDescription ?? "append") }
            }
        }

        private func start(with first: CMSampleBuffer) throws {
            try? FileManager.default.removeItem(at: output)
            let w = try AVAssetWriter(outputURL: output, fileType: .mov)
            let i = AVAssetWriterInput(mediaType: .video, outputSettings: nil,
                                       sourceFormatHint: CMSampleBufferGetFormatDescription(first))
            i.expectsMediaDataInRealTime = false
            i.mediaTimeScale = 240_000   // igual aos da Apple
            w.add(i)
            w.shouldOptimizeForNetworkUse = true
            guard w.startWriting() else { throw Failure.writer(w.error?.localizedDescription ?? "start") }
            w.startSession(atSourceTime: .zero)
            writer = w
            input = i
        }

        func finish(at end: CMTime) async throws {
            guard let writer, let input else { throw Failure.writer("nenhum quadro gravado") }
            input.markAsFinished()
            writer.endSession(atSourceTime: end)
            await writer.finishWriting()
            if writer.status != .completed { throw Failure.writer(writer.error?.localizedDescription ?? "finish") }
        }
    }
}
