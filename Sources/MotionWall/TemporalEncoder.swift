import AVFoundation
import VideoToolbox

/// Writes the final video in the same format as Apple's aerials: HEVC Main10, 240 fps,
/// with temporal sub-layers (TSA frames). ffmpeg can't produce this.
///
/// Why it matters: on unlock, macOS slows the video down to a stop (`VideoRamp`,
/// "RAMP-DOWN switch from level 1 to level 2…"), decoding more temporal layers as it
/// slows. Without them reading fails (`VideoSampleReadingErrors` Code=4) and the
/// wallpaper goes black.
///
/// The 240 fps must be *different* frames: if they are just repeated, the slow-motion
/// ramp stutters. So the in-between frames are synthesized with motion interpolation
/// (`VTFrameRateConversion`).
enum TemporalEncoder {
    static let fps: Int32 = 240
    /// Base layer at 15 fps → 240/15 = 16 = 2⁴ → 5 layers, same as Apple's videos.
    static let baseLayerFPS: Double = 15
    static let bitrate = 30_000_000
    /// Maximum gap between two frames to interpolate across. Anything longer is a still
    /// shot: hold the frame instead of inventing motion.
    static let maxInterpolationGap = 0.25

    enum Failure: LocalizedError {
        case noVideoTrack, session(OSStatus), reader(String), writer(String), interpolation(String)
        var errorDescription: String? {
            switch self {
            case .noVideoTrack: String(localized: "The intermediate video has no video track.")
            case .session(let s): String(localized: "VideoToolbox rejected the encoder (\(Int(s))).")
            case .reader(let m): String(localized: "Failed to read the intermediate video: \(m)")
            case .writer(let m): String(localized: "Failed to write the final video: \(m)")
            case .interpolation(let m): String(localized: "Interpolation failed: \(m)")
            }
        }
    }

    /// Reads `input` (unique frames, variable rate), interpolates up to 240 fps and writes `output`.
    /// `cuts`: times (s) where a new scene starts; no interpolation across them.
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
        guard var a = nextFrame() else { throw Failure.reader(reader.error?.localizedDescription ?? "empty video") }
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
            // output ticks that fall between a and b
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

    /// Synthesizes in-between frames from two real frames (VTFrameRateConversion).
    final class Interpolator {
        let pixelFormat: OSType
        private let processor = VTFrameProcessor()
        private var pool: CVPixelBufferPool?
        /// The processor works in batches; more than this per call just wastes memory.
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
                    else { throw Failure.interpolation("no output buffer") }
                    return f
                }
                guard let src = VTFrameProcessorFrame(buffer: a.buffer, presentationTimeStamp: CMTime(seconds: a.time, preferredTimescale: 240_000)),
                      let nxt = VTFrameProcessorFrame(buffer: b.buffer, presentationTimeStamp: CMTime(seconds: b.time, preferredTimescale: 240_000)),
                      let params = VTFrameRateConversionParameters(
                          sourceFrame: src, nextFrame: nxt, opticalFlow: nil,
                          interpolationPhase: chunk.map(\.1),
                          submissionMode: first ? mode : .sequentialReferencesUnchanged,
                          destinationFrames: dests)
                else { throw Failure.interpolation("invalid parameters") }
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

    /// Receives compressed frames (on another thread) and writes them to the .mov.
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
            i.mediaTimeScale = 240_000   // same as Apple's
            w.add(i)
            w.shouldOptimizeForNetworkUse = true
            guard w.startWriting() else { throw Failure.writer(w.error?.localizedDescription ?? "start") }
            w.startSession(atSourceTime: .zero)
            writer = w
            input = i
        }

        func finish(at end: CMTime) async throws {
            guard let writer, let input else { throw Failure.writer("no frames written") }
            input.markAsFinished()
            writer.endSession(atSourceTime: end)
            await writer.finishWriting()
            if writer.status != .completed { throw Failure.writer(writer.error?.localizedDescription ?? "finish") }
        }
    }
}
