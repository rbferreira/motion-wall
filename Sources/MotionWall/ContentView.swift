import SwiftUI
import UniformTypeIdentifiers

// User-facing strings are written in English (the development language) and translated
// in Resources/Localization/<lang>.lproj/Localizable.strings.

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    static let videoTypes: [UTType] =
        [.movie, .video, .audiovisualContent] + ["mkv", "webm", "avi", "flv"].compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        VStack(spacing: 0) {
            Header()
            ScrollView {
                VStack(spacing: 14) {
                    if !model.ffmpegAvailable {
                        Notice(icon: "exclamationmark.triangle.fill", color: .orange,
                               text: String(localized: "ffmpeg not found. In Terminal: brew install ffmpeg"))
                    }
                    Stage()
                        .aspectRatio(16/9, contentMode: .fit)
                        .frame(minWidth: 427, maxWidth: .infinity, minHeight: 240, maxHeight: 420)
                        .frame(maxWidth: .infinity)
                    if let info = model.info {
                        TimelineCard(info: info)
                    } else {
                        HowItWorks()
                    }
                    if let err = model.loadError ?? model.downloadError {
                        Notice(icon: "xmark.octagon.fill", color: Theme.danger, text: err)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
            }
            Footer()
        }
        .frame(minWidth: 580, minHeight: 540)
        .background(Theme.background)
        .ignoresSafeArea(.container, edges: .top)   // content extends up to the traffic lights
        .background(WindowConfigurator())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $model.importing, allowedContentTypes: Self.videoTypes) { result in
            if case .success(let url) = result { model.choose(url) }
        }
        .disabled(model.isBusy)
    }
}

// MARK: - Header

/// Sits on the same row as the traffic lights: app name, link field and open button.
private struct Header: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20)
                Text(verbatim: "Motion Wall").font(.system(size: 13, weight: .semibold))
            }
            Spacer(minLength: 12)
            LinkField().frame(maxWidth: 340)
            Button { model.importing = true } label: {
                Label("Open…", systemImage: "folder")
            }
            .buttonStyle(GlassButtonStyle(height: 28))
        }
        .padding(.leading, 100)    // room for the traffic lights (unified title bar)
        .padding(.trailing, 14)
        .frame(height: 52)         // same height as the unified title bar (see WindowConfigurator)
        .padding(.bottom, 4)
    }
}

/// Capsule field to paste a YouTube link; turns into a progress bar while downloading.
private struct LinkField: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            if let p = model.downloadProgress {
                ProgressView(value: p).progressViewStyle(.linear).tint(Theme.accent)
                Text(verbatim: p > 0 ? "\(Int(p * 100))%" : "…").font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText).frame(width: 30, alignment: .trailing)
                Button { model.cancelDownload() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.secondaryText)
                    .help("Cancel download")
            } else {
                TextField("", text: $model.link, prompt: Text("Paste a YouTube link").foregroundStyle(Theme.tertiaryText))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .onSubmit { model.downloadLink() }
                if !model.link.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Download") { model.downloadLink() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Theme.accent, in: Capsule())
                        .disabled(!model.downloaderAvailable)
                }
            }
        }
        .padding(.leading, 11).padding(.trailing, 5)
        .frame(height: 28)
        .background(Theme.field, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
        .help(model.downloaderAvailable
              ? Text("Downloads the best available quality, video only, to ~/Downloads")
              : Text("Requires yt-dlp: brew install yt-dlp"))
    }
}

// MARK: - Stage

private struct Stage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black)
            if let clip = model.previewClip {
                PreviewPlayer(url: clip)
            } else if let img = model.focusFrame {
                Image(nsImage: img).resizable().aspectRatio(16/9, contentMode: .fill)
            } else if model.video != nil && model.loadError == nil {
                ProgressView().controlSize(.large)
            } else {
                EmptyDrop()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(model.dropTargeted ? Theme.accent : Theme.panelBorder, lineWidth: model.dropTargeted ? 2 : 1))
        .overlay(alignment: .topLeading) { if model.video != nil { fileChip.padding(12) } }
        .overlay(alignment: .topTrailing) { topRight.padding(12) }
        .overlay(alignment: .bottom) { if model.info != nil { previewControl.padding(16) } }
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.choose(url)
            return true
        } isTargeted: { model.dropTargeted = $0 }
    }

    private var fileChip: some View {
        Chip {
            Image(systemName: "film").foregroundStyle(Theme.secondaryText)
            Text(verbatim: model.video?.deletingPathExtension().lastPathComponent ?? "")
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .leading)
            if let i = model.info {
                Text(verbatim: "\(i.height >= 2160 ? "4K" : "\(i.height)p") · \(Int(i.fps.rounded())) fps")
                    .foregroundStyle(Theme.secondaryText).fixedSize()
            }
        }
    }

    @ViewBuilder private var topRight: some View {
        if model.previewClip != nil {
            Button { model.cancelPreview() } label: { Image(systemName: "xmark") }
                .buttonStyle(OverlayButtonStyle()).help("Close preview")
        } else if model.info != nil {
            Chip {
                Circle().fill(model.focus == .wallpaper ? Theme.wallpaper : Theme.trim).frame(width: 7, height: 7)
                Text(model.focus.title)
                Text(verbatim: formatPreciseTime(model.time(of: model.focus))).monospacedDigit().foregroundStyle(Theme.secondaryText)
            }
        }
    }

    @ViewBuilder private var previewControl: some View {
        if model.previewClip != nil {
            Chip {
                Image(systemName: "repeat").foregroundStyle(Theme.secondaryText)
                Text("Looping preview, just like on the lock screen")
            }
        } else if let p = model.previewProgress {
            HStack(spacing: 10) {
                ProgressView(value: p).progressViewStyle(.linear).tint(.white).frame(width: 140)
                Text("Generating preview… \(Int(p * 100))%").font(.system(size: 12, weight: .medium).monospacedDigit())
                Button("Cancel") { model.cancelPreview() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 16).frame(height: 36)
            .background(Color.black.opacity(0.65), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
        } else {
            Button { model.renderPreview() } label: { Label("Preview", systemImage: "play.fill") }
                .buttonStyle(OverlayButtonStyle())
        }
    }
}

private struct EmptyDrop: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(model.dropTargeted ? 0.5 : 0.14), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                .padding(10)
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Theme.accent.opacity(0.35), Theme.accent2.opacity(0.25)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 64, height: 64)
                    Image(systemName: "play.rectangle.on.rectangle.fill").font(.system(size: 26))
                }
                Text("Drop a video here").font(.system(size: 17, weight: .semibold))
                Text("or paste a YouTube link above")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.secondaryText)
                Button("Choose File…") { model.importing = true }
                    .buttonStyle(GlassButtonStyle()).padding(.top, 4)
            }
        }
    }
}

/// Empty state: three short steps.
private struct HowItWorks: View {
    var body: some View {
        HStack(spacing: 10) {
            step(1, "film", "Pick a video", "Drag one in, open a file or paste a YouTube link.")
            step(2, "slider.horizontal.below.rectangle", "Mark the clip", "And the frame that stays still on the desktop.")
            step(3, "lock.display", "Apply", "Lock the screen (⌃⌘Q) and watch it move.")
        }
    }

    private func step(_ n: Int, _ icon: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(verbatim: "\(n)").font(.system(size: 11, weight: .bold))
                    .frame(width: 20, height: 20)
                    .background(LinearGradient(colors: [Theme.accent, Theme.accent2],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                Image(systemName: icon).foregroundStyle(Theme.secondaryText)
            }
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.panelBorder))
    }
}

// MARK: - Timeline

private struct TimelineCard: View {
    @EnvironmentObject var model: AppModel
    let info: VideoInfo

    var body: some View {
        let tl = model.timeline!
        VStack(alignment: .leading, spacing: 12) {
            TimelineBar(info: info)
            // wide window: three markers + duration; narrow window: just the markers
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    markers
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(verbatim: formatTime(tl.duration)).font(.system(size: 17, weight: .semibold).monospacedDigit())
                        Text(verbatim: "4K · 240 fps").font(.system(size: 10.5)).foregroundStyle(Theme.secondaryText)
                    }
                    .fixedSize()
                    .help("Length of the final video. It loops on the lock screen.")
                }
                HStack(spacing: 8) { markers }
            }
            Text("Drag the yellow edges to pick the clip and the white marker to pick the frame that stays on the desktop. The video starts and ends on that frame.")
                .font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.panelBorder))
    }
}

extension TimelineCard {
    @ViewBuilder var markers: some View {
        MarkerChip(marker: .start)
        MarkerChip(marker: .wallpaper)
        MarkerChip(marker: .end)
    }
}

/// Filmstrip with the yellow trim (start/end) and the white wallpaper marker.
private struct TimelineBar: View {
    @EnvironmentObject var model: AppModel
    let info: VideoInfo
    private let stripHeight: CGFloat = 52
    private let knob: CGFloat = 18      // marker knob, above the strip

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let inset: CGFloat = 8          // keeps the handles inside the view
            let usable = w - inset * 2
            let x = { (t: Double) in inset + CGFloat(t / max(info.duration, 0.001)) * usable }
            let t = { (px: CGFloat) in Double(min(max(px - inset, 0), usable) / max(usable, 1)) * info.duration }
            let s = x(model.plan.start), e = x(model.plan.end), p = x(model.plan.wallpaper)
            let top = knob / 2 + 2

            ZStack(alignment: .topLeading) {
                Group {
                    if let strip = model.filmstrip {
                        Image(nsImage: strip).resizable()
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                .frame(width: usable, height: stripHeight)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .offset(x: inset, y: top)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar"))
                    .onChanged { v in model.set(model.focus, t(v.location.x)) })

                // dim what's outside the clip
                Color.black.opacity(0.62).frame(width: max(s - inset, 0), height: stripHeight)
                    .offset(x: inset, y: top).allowsHitTesting(false)
                Color.black.opacity(0.62).frame(width: max(inset + usable - e, 0), height: stripHeight)
                    .offset(x: e, y: top).allowsHitTesting(false)

                // yellow trim
                TrimFrame(width: max(e - s, 2), height: stripHeight)
                    .offset(x: s, y: top).allowsHitTesting(false)
                handle(.start, at: s, top: top, t: t)
                handle(.end, at: e, top: top, t: t)

                // wallpaper frame
                wallpaperPin(at: p, top: top, t: t)
            }
            .coordinateSpace(name: "bar")
        }
        .frame(height: stripHeight + knob / 2 + 4)
    }

    private func handle(_ m: AppModel.Marker, at px: CGFloat, top: CGFloat, t: @escaping (CGFloat) -> Double) -> some View {
        let w: CGFloat = 12
        return ZStack {
            UnevenRoundedRectangle(cornerRadii: m == .start
                ? .init(topLeading: 6, bottomLeading: 6) : .init(bottomTrailing: 6, topTrailing: 6), style: .continuous)
                .fill(Theme.trim)
            Image(systemName: m == .start ? "chevron.compact.left" : "chevron.compact.right")
                .font(.system(size: 13, weight: .heavy)).foregroundStyle(.black.opacity(0.7))
        }
        .frame(width: w, height: stripHeight)
        .shadow(color: model.focus == m ? Theme.trim.opacity(0.7) : .clear, radius: 6)
        .position(x: m == .start ? px - w / 2 + 2 : px + w / 2 - 2, y: top + stripHeight / 2)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar"))
            .onChanged { v in model.set(m, t(v.location.x)) })
        .help(m.title)
    }

    private func wallpaperPin(at px: CGFloat, top: CGFloat, t: @escaping (CGFloat) -> Double) -> some View {
        let focused = model.focus == .wallpaper
        return ZStack(alignment: .top) {
            Rectangle().fill(Theme.wallpaper).frame(width: 2, height: stripHeight)
                .shadow(color: .black.opacity(0.6), radius: 2)
                .offset(y: knob / 2)
            ZStack {
                Circle().fill(Theme.wallpaper)
                Image(systemName: "photo.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
            }
            .frame(width: knob, height: knob)
            .shadow(color: focused ? .white.opacity(0.6) : .black.opacity(0.5), radius: focused ? 6 : 3)
        }
        .frame(width: 24, height: stripHeight + knob / 2)
        .contentShape(Rectangle())
        .position(x: px, y: top - knob / 2 + (stripHeight + knob / 2) / 2)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar"))
            .onChanged { v in model.set(.wallpaper, t(v.location.x)) })
        .help("Wallpaper: the frame that stays still on the desktop")
    }
}

/// Yellow trim frame.
private struct TrimFrame: View {
    let width: CGFloat
    let height: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Theme.trim, lineWidth: 3)
            .frame(width: width, height: height)
    }
}

/// Exact time of a marker, with frame-by-frame nudging.
private struct MarkerChip: View {
    @EnvironmentObject var model: AppModel
    let marker: AppModel.Marker

    var body: some View {
        let focused = model.focus == marker
        let color = marker == .wallpaper ? Theme.wallpaper : Theme.trim
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if marker == .wallpaper {
                    Image(systemName: "photo.fill").font(.system(size: 8.5)).foregroundStyle(color)
                } else {
                    Circle().fill(color).frame(width: 6, height: 6)
                }
                Text(marker.title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    .lineLimit(1).fixedSize()
            }
            HStack(spacing: 6) {
                Text(verbatim: formatPreciseTime(model.time(of: marker)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 2)
                Button { model.step(marker, -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(IconButtonStyle()).help("Previous frame")
                Button { model.step(marker, 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(IconButtonStyle()).help("Next frame")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(minWidth: 142, maxWidth: 175)
        .background(Color.white.opacity(focused ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(focused ? color.opacity(0.7) : Color.white.opacity(0.06), lineWidth: focused ? 1.5 : 1))
        .contentShape(Rectangle())
        .onTapGesture { model.select(marker) }
    }
}

// MARK: - Footer

private struct Footer: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            TargetView()
            Spacer(minLength: 8)
            status
        }
        .padding(.horizontal, 16)
        .frame(height: 60)
        .background(Theme.footer)
        .overlay(alignment: .top) { Rectangle().fill(Theme.panelBorder).frame(height: 1) }
    }

    @ViewBuilder private var status: some View {
        switch model.phase {
        case .converting(let p):
            VStack(alignment: .trailing, spacing: 4) {
                Text("Converting… \(Int(p * 100))%").font(.system(size: 12, weight: .medium).monospacedDigit())
                ProgressView(value: p).progressViewStyle(.linear).tint(Theme.accent).frame(width: 200)
            }
        case .installing:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Installing…").font(.system(size: 12)) }
        case .done:
            HStack(spacing: 10) {
                Label("Applied", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.success)
                Button { LockScreen.lockNow() } label: { Label("Lock Screen to See It", systemImage: "lock.fill") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        default:
            HStack(spacing: 10) {
                if case .failed(let msg) = model.phase {
                    Label(msg, systemImage: "xmark.octagon.fill")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.danger)
                        .lineLimit(2).frame(maxWidth: 220, alignment: .trailing).help(msg)
                } else if case .restored = model.phase {
                    Label("Original restored", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                }
                if model.target?.isReplaced == true {
                    Button { model.restore() } label: { Text("Restore Original").lineLimit(1).fixedSize() }
                        .buttonStyle(GlassButtonStyle(height: 34))
                        .help("Puts Apple's original video back")
                }
                Button { model.apply() } label: {
                    // full label when it fits, otherwise just "Apply"
                    ViewThatFits(in: .horizontal) {
                        Label("Apply to Lock Screen", systemImage: "lock.display").fixedSize()
                        Label("Apply", systemImage: "lock.display").fixedSize()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .help("Converts the video and puts it on the lock screen")
                .keyboardShortcut(.defaultAction)
                .disabled(model.info == nil || model.target == nil || !model.ffmpegAvailable)
            }
        }
    }
}

/// Which Apple wallpaper gets replaced.
private struct TargetView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.aerials.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("No animated wallpaper downloaded").font(.system(size: 12, weight: .medium))
                    Text("System Settings › Wallpaper › pick an animated one").font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondaryText)
                }
                Button { model.reloadAerials() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconButtonStyle()).help("Refresh")
            }
        } else if model.aerials.count == 1, let a = model.target {
            row(a, menu: false)
        } else if let a = model.target {
            Menu {
                ForEach(model.aerials) { item in
                    Button { model.target = item } label: {
                        if item.isReplaced { Text("\(item.name) (with your video)") } else { Text(verbatim: item.name) }
                    }
                }
            } label: { row(a, menu: true) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }

    private func row(_ a: Aerial, menu: Bool) -> some View {
        HStack(spacing: 10) {
            Group {
                if let t = a.thumbnailURL, let img = NSImage(contentsOf: t) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.1)
                }
            }
            .frame(width: 52, height: 30)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text("Replaces").font(.system(size: 10.5)).foregroundStyle(Theme.secondaryText)
                HStack(spacing: 5) {
                    Text(verbatim: a.name).font(.system(size: 12.5, weight: .semibold))
                    if a.isReplaced {
                        Text("YOUR VIDEO").font(.system(size: 8.5, weight: .bold))
                            .padding(.horizontal, 5).frame(height: 14)
                            .background(Theme.accent.opacity(0.35), in: Capsule())
                    }
                    if menu {
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
        .help("The Apple animated wallpaper that will play your video. Keep it selected in System Settings › Wallpaper.")
    }
}

// MARK: - Bits

private struct Notice: View {
    let icon: String
    let color: Color
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(verbatim: text).font(.system(size: 12)).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(color.opacity(0.25)))
    }
}

func formatPreciseTime(_ s: Double) -> String {
    let m = Int(s) / 60
    return String(format: "%d:%05.2f", m, s - Double(m * 60))
}

func formatTime(_ s: Double) -> String {
    let t = Int(s.rounded())
    return String(format: "%d:%02d", t / 60, t % 60)
}
