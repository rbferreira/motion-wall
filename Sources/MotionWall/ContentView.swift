import SwiftUI
import UniformTypeIdentifiers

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
                               text: "ffmpeg não encontrado. No Terminal: brew install ffmpeg")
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
        .ignoresSafeArea(.container, edges: .top)   // conteúdo sobe até a altura dos botões da janela
        .background(WindowConfigurator())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $model.importing, allowedContentTypes: Self.videoTypes) { result in
            if case .success(let url) = result { model.choose(url) }
        }
        .disabled(model.isBusy)
    }
}

// MARK: - Cabeçalho

/// Fica na altura dos botões da janela: nome do app, campo de link e abrir arquivo.
private struct Header: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20)
                Text("Motion Wall").font(.system(size: 13, weight: .semibold))
            }
            Spacer(minLength: 12)
            LinkField().frame(maxWidth: 340)
            Button { model.importing = true } label: {
                Label("Abrir…", systemImage: "folder")
            }
            .buttonStyle(GlassButtonStyle(height: 28))
        }
        .padding(.leading, 100)    // espaço dos botões vermelho/amarelo/verde (barra unificada)
        .padding(.trailing, 14)
        .frame(height: 52)         // mesma faixa da barra de título unificada (ver WindowConfigurator)
        .padding(.bottom, 4)
    }
}

/// Campo em cápsula pra colar link do YouTube; vira barra de progresso enquanto baixa.
private struct LinkField: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            if let p = model.downloadProgress {
                ProgressView(value: p).progressViewStyle(.linear).tint(Theme.accent)
                Text(p > 0 ? "\(Int(p * 100))%" : "…").font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText).frame(width: 30, alignment: .trailing)
                Button { model.cancelDownload() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.secondaryText)
                    .help("Cancelar download")
            } else {
                TextField("", text: $model.link, prompt: Text("Cole um link do YouTube").foregroundStyle(Theme.tertiaryText))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .onSubmit { model.downloadLink() }
                if !model.link.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Baixar") { model.downloadLink() }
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
        .help(model.downloaderAvailable ? "Baixa a melhor qualidade disponível, só o vídeo, em ~/Downloads"
                                        : "Precisa do yt-dlp: brew install yt-dlp")
    }
}

// MARK: - Área do vídeo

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
            Text(model.video?.deletingPathExtension().lastPathComponent ?? "")
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .leading)
            if let i = model.info {
                Text("\(i.height >= 2160 ? "4K" : "\(i.height)p") · \(Int(i.fps.rounded())) fps")
                    .foregroundStyle(Theme.secondaryText).fixedSize()
            }
        }
    }

    @ViewBuilder private var topRight: some View {
        if model.previewClip != nil {
            Button { model.cancelPreview() } label: { Image(systemName: "xmark") }
                .buttonStyle(OverlayButtonStyle()).help("Fechar prévia")
        } else if model.info != nil {
            Chip {
                Circle().fill(model.focus == .wallpaper ? Theme.wallpaper : Theme.trim).frame(width: 7, height: 7)
                Text(model.focus.rawValue)
                Text(formatPreciseTime(model.time(of: model.focus))).monospacedDigit().foregroundStyle(Theme.secondaryText)
            }
        }
    }

    @ViewBuilder private var previewControl: some View {
        if model.previewClip != nil {
            Chip {
                Image(systemName: "repeat").foregroundStyle(Theme.secondaryText)
                Text("Prévia em loop, como na tela de bloqueio")
            }
        } else if let p = model.previewProgress {
            HStack(spacing: 10) {
                ProgressView(value: p).progressViewStyle(.linear).tint(.white).frame(width: 140)
                Text("Gerando prévia… \(Int(p * 100))%").font(.system(size: 12, weight: .medium).monospacedDigit())
                Button("Cancelar") { model.cancelPreview() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 16).frame(height: 36)
            .background(Color.black.opacity(0.65), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
        } else {
            Button { model.renderPreview() } label: { Label("Ver prévia", systemImage: "play.fill") }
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
                Text("Arraste um vídeo aqui").font(.system(size: 17, weight: .semibold))
                Text("ou cole um link do YouTube lá em cima")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.secondaryText)
                Button("Escolher arquivo…") { model.importing = true }
                    .buttonStyle(GlassButtonStyle()).padding(.top, 4)
            }
        }
    }
}

/// Tela vazia: três passos curtos.
private struct HowItWorks: View {
    var body: some View {
        HStack(spacing: 10) {
            step(1, "film", "Escolha um vídeo", "Arraste, abra um arquivo ou cole um link do YouTube.")
            step(2, "slider.horizontal.below.rectangle", "Marque o trecho", "E o quadro que fica parado no desktop.")
            step(3, "lock.display", "Aplique", "Bloqueie a tela (⌃⌘Q) e veja se mexendo.")
        }
    }

    private func step(_ n: Int, _ icon: String, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(n)").font(.system(size: 11, weight: .bold))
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

// MARK: - Barra de tempo

private struct TimelineCard: View {
    @EnvironmentObject var model: AppModel
    let info: VideoInfo

    var body: some View {
        let tl = model.timeline!
        VStack(alignment: .leading, spacing: 12) {
            TimelineBar(info: info)
            // com espaço: três tempos + duração; janela estreita: só os três tempos
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    markers
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(formatTime(tl.duration)).font(.system(size: 17, weight: .semibold).monospacedDigit())
                        Text("4K · 240 fps").font(.system(size: 10.5)).foregroundStyle(Theme.secondaryText)
                    }
                    .fixedSize()
                    .help("Duração do vídeo final. Na tela de bloqueio ele toca em loop.")
                }
                HStack(spacing: 8) { markers }
            }
            Text("Arraste as bordas amarelas pra escolher o trecho e o marcador branco pro quadro que fica no desktop. O vídeo começa e termina nele.")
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

/// Faixa de miniaturas com o recorte amarelo (início/fim) e o marcador branco do papel de parede.
private struct TimelineBar: View {
    @EnvironmentObject var model: AppModel
    let info: VideoInfo
    private let stripHeight: CGFloat = 52
    private let knob: CGFloat = 18      // bolinha do marcador, em cima da faixa

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let inset: CGFloat = 8          // pras alças não saírem pra fora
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

                // fora do trecho fica escuro
                Color.black.opacity(0.62).frame(width: max(s - inset, 0), height: stripHeight)
                    .offset(x: inset, y: top).allowsHitTesting(false)
                Color.black.opacity(0.62).frame(width: max(inset + usable - e, 0), height: stripHeight)
                    .offset(x: e, y: top).allowsHitTesting(false)

                // recorte amarelo
                TrimFrame(width: max(e - s, 2), height: stripHeight)
                    .offset(x: s, y: top).allowsHitTesting(false)
                handle(.start, at: s, top: top, t: t)
                handle(.end, at: e, top: top, t: t)

                // papel de parede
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
        .help(m.rawValue)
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
        .help("Papel de parede: o quadro que fica parado no desktop")
    }
}

/// Moldura amarela de recorte.
private struct TrimFrame: View {
    let width: CGFloat
    let height: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Theme.trim, lineWidth: 3)
            .frame(width: width, height: height)
    }
}

/// Tempo exato de um marcador, com ajuste quadro a quadro.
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
                Text(marker.rawValue).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    .lineLimit(1).fixedSize()
            }
            HStack(spacing: 6) {
                Text(formatPreciseTime(model.time(of: marker)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 2)
                Button { model.step(marker, -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(IconButtonStyle()).help("Quadro anterior")
                Button { model.step(marker, 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(IconButtonStyle()).help("Próximo quadro")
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

// MARK: - Rodapé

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
                Text("Convertendo… \(Int(p * 100))%").font(.system(size: 12, weight: .medium).monospacedDigit())
                ProgressView(value: p).progressViewStyle(.linear).tint(Theme.accent).frame(width: 200)
            }
        case .installing:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Instalando…").font(.system(size: 12)) }
        case .done:
            HStack(spacing: 10) {
                Label("Aplicado", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.success)
                Button { LockScreen.lockNow() } label: { Label("Bloquear tela pra ver", systemImage: "lock.fill") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        default:
            HStack(spacing: 10) {
                if case .failed(let msg) = model.phase {
                    Label(msg, systemImage: "xmark.octagon.fill")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.danger)
                        .lineLimit(2).frame(maxWidth: 220, alignment: .trailing).help(msg)
                } else if case .restored = model.phase {
                    Label("Original restaurado", systemImage: "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                }
                if model.target?.isReplaced == true {
                    Button { model.restore() } label: { Text("Restaurar original").lineLimit(1).fixedSize() }
                        .buttonStyle(GlassButtonStyle(height: 34))
                        .help("Volta o vídeo original da Apple")
                }
                Button { model.apply() } label: {
                    // texto completo se couber; senão, só "Aplicar"
                    ViewThatFits(in: .horizontal) {
                        Label("Aplicar na tela de bloqueio", systemImage: "lock.display").fixedSize()
                        Label("Aplicar", systemImage: "lock.display").fixedSize()
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .help("Converte e coloca o vídeo na tela de bloqueio")
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.info == nil || model.target == nil || !model.ffmpegAvailable)
            }
        }
    }
}

/// Qual papel de parede da Apple vai ser substituído.
private struct TargetView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.aerials.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Nenhum papel de parede animado baixado").font(.system(size: 12, weight: .medium))
                    Text("Ajustes › Papel de Parede › escolha um animado").font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondaryText)
                }
                Button { model.reloadAerials() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconButtonStyle()).help("Atualizar")
            }
        } else if model.aerials.count == 1, let a = model.target {
            row(a, menu: false)
        } else if let a = model.target {
            Menu {
                ForEach(model.aerials) { item in
                    Button(item.name + (item.isReplaced ? " (com o seu vídeo)" : "")) { model.target = item }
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
                Text("Substitui").font(.system(size: 10.5)).foregroundStyle(Theme.secondaryText)
                HStack(spacing: 5) {
                    Text(a.name).font(.system(size: 12.5, weight: .semibold))
                    if a.isReplaced {
                        Text("SEU VÍDEO").font(.system(size: 8.5, weight: .bold))
                            .padding(.horizontal, 5).frame(height: 14)
                            .background(Theme.accent.opacity(0.35), in: Capsule())
                    }
                    if menu {
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
        .help("Papel de parede animado da Apple que vai tocar o seu vídeo. Deixe ele selecionado em Ajustes › Papel de Parede.")
    }
}

// MARK: - Pedacinhos

private struct Notice: View {
    let icon: String
    let color: Color
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.system(size: 12)).textSelection(.enabled)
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
