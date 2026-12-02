import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case converting(Double)
        case installing
        case done(String)
        case restored
        case failed(String)
    }

    /// The three timeline markers.
    enum Marker: CaseIterable {
        case start, wallpaper, end

        var title: LocalizedStringKey {
            switch self {
            case .start: "Start"
            case .wallpaper: "Wallpaper"
            case .end: "End"
            }
        }
    }

    @Published var aerials: [Aerial] = []
    @Published var target: Aerial?
    @Published var video: URL?
    @Published var info: VideoInfo?
    @Published var plan = ConversionPlan() {
        didSet { if plan != oldValue { planChanged() } }
    }
    @Published var phase: Phase = .idle
    @Published var loadError: String?

    /// Marker being edited; the stage shows its frame.
    @Published var focus: Marker = .wallpaper
    @Published var focusFrame: NSImage?
    @Published var wallpaperFrame: NSImage?
    @Published var filmstrip: NSImage?

    /// Video preview: only generated when the user asks for it.
    @Published var previewClip: URL?
    @Published var previewProgress: Double?   // non-nil while rendering

    /// Pasted link to download (YouTube etc.)
    @Published var link = ""
    @Published var downloadProgress: Double?   // non-nil while downloading
    @Published var downloadError: String?
    let downloaderAvailable = YouTubeDownloader.isAvailable
    private var downloadTask: Task<Void, Never>?

    // View state lives here because @State needs the full Xcode toolchain (SwiftUI macros) to compile
    @Published var importing = false
    @Published var dropTargeted = false

    let ffmpegAvailable = VideoConverter.isAvailable
    private var focusTask: Task<Void, Never>?
    private var wallpaperTask: Task<Void, Never>?
    private var clipTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var lastWallpaperTime: Double?

    var isBusy: Bool {
        switch phase {
        case .converting, .installing: true
        default: false
        }
    }

    var timeline: Timeline? { info.map { Timeline(info: $0, plan: plan) } }

    init() { reloadAerials() }

    func reloadAerials() {
        aerials = AerialStore.downloaded()
        if let t = target, let fresh = aerials.first(where: { $0.id == t.id }) {
            target = fresh
        } else {
            target = aerials.first
        }
    }

    // MARK: Video

    func choose(_ url: URL) {
        loadTask?.cancel()
        cancelPreview()
        video = url
        info = nil
        focusFrame = nil
        wallpaperFrame = nil
        lastWallpaperTime = nil
        filmstrip = nil
        loadError = nil
        phase = .idle
        loadTask = Task {
            do {
                let i = try await VideoConverter.probe(url)
                guard video == url else { return }
                info = i
                focus = .wallpaper
                plan = .suggested(for: i)
                planChanged()
                let strip = await VideoConverter.filmstrip(url, info: i)
                guard video == url else { return }
                filmstrip = strip
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    // MARK: Download from link

    func downloadLink() {
        let link = link
        guard !link.trimmingCharacters(in: .whitespaces).isEmpty, downloadProgress == nil else { return }
        downloadError = nil
        downloadProgress = 0
        downloadTask = Task {
            do {
                let file = try await YouTubeDownloader.download(link) { p in
                    Task { @MainActor in
                        if self.downloadProgress != nil { self.downloadProgress = p }
                    }
                }
                downloadProgress = nil
                self.link = ""
                choose(file)
            } catch {
                downloadProgress = nil
                if !(error is CancellationError) { downloadError = error.localizedDescription }
            }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadProgress = nil
    }

    // MARK: Markers

    func time(of m: Marker) -> Double {
        switch m {
        case .start: plan.start
        case .wallpaper: plan.wallpaper
        case .end: plan.end
        }
    }

    /// Moves a marker keeping start ≤ wallpaper ≤ end and the clip length within bounds.
    func set(_ m: Marker, _ t: Double) {
        guard let info else { return }
        var p = plan
        let minR = ConversionPlan.minRange, maxR = ConversionPlan.maxLength
        let t = min(max(t, 0), info.lastFrameTime)
        switch m {
        case .start:
            p.start = min(max(t, p.end - maxR), max(p.end - minR, 0))
            p.wallpaper = max(p.wallpaper, p.start)
        case .end:
            p.end = max(min(t, p.start + maxR), min(p.start + minR, info.lastFrameTime))
            p.wallpaper = min(p.wallpaper, p.end)
        case .wallpaper:
            p.wallpaper = min(max(t, p.start), p.end)
        }
        if focus != m { focus = m }
        plan = p
    }

    /// Moves one frame forward/backward.
    func step(_ m: Marker, _ delta: Int) {
        guard let info else { return }
        set(m, time(of: m) + Double(delta) * info.frameDuration)
    }

    func select(_ m: Marker) {
        guard focus != m else { return }
        focus = m
        refreshFocusFrame()
    }

    private func planChanged() {
        // the clip changed, so the video preview is stale
        cancelPreview()
        refreshFocusFrame()
        refreshWallpaperFrame()
    }

    private func refreshFocusFrame() {
        guard let url = video, info != nil else { return }
        let t = time(of: focus)
        focusTask?.cancel()
        focusTask = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let img = await VideoConverter.frame(url, at: t)
            guard !Task.isCancelled, let img else { return }
            focusFrame = img
        }
    }

    private func refreshWallpaperFrame() {
        guard let url = video, info != nil, plan.wallpaper != lastWallpaperTime else { return }
        lastWallpaperTime = plan.wallpaper
        let t = plan.wallpaper
        wallpaperTask?.cancel()
        wallpaperTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let img = await VideoConverter.frame(url, at: t, width: 320, height: 180)
            guard !Task.isCancelled, let img else { return }
            wallpaperFrame = img
        }
    }

    // MARK: Video preview

    func renderPreview() {
        guard let url = video, let info else { return }
        let plan = plan
        cancelPreview()
        previewProgress = 0
        clipTask = Task {
            do {
                let clip = try await VideoConverter.previewClip(url, info: info, plan: plan) { p in
                    Task { @MainActor in
                        if self.previewProgress != nil { self.previewProgress = p }
                    }
                }
                guard !Task.isCancelled, self.plan == plan else {
                    try? FileManager.default.removeItem(at: clip)
                    return
                }
                previewProgress = nil
                setPreviewClip(clip)
            } catch {
                if !(error is CancellationError) {
                    previewProgress = nil
                    loadError = error.localizedDescription
                }
            }
        }
    }

    func cancelPreview() {
        clipTask?.cancel()
        clipTask = nil
        previewProgress = nil
        setPreviewClip(nil)
    }

    private func setPreviewClip(_ url: URL?) {
        if let old = previewClip { try? FileManager.default.removeItem(at: old) }
        previewClip = url
    }

    // MARK: Apply / restore

    func apply() {
        guard let url = video, let info, let target else { return }
        let plan = plan
        phase = .converting(0)
        Task {
            do {
                let out = try await VideoConverter.convert(url, info: info, plan: plan) { p in
                    Task { @MainActor in
                        if case .converting = self.phase { self.phase = .converting(p) }
                    }
                }
                phase = .installing
                try AerialStore.install(out, over: target)
                reloadAerials()
                phase = .done(target.name)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func restore() {
        guard let target else { return }
        do {
            try AerialStore.restore(target)
            reloadAerials()
            phase = .restored
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
