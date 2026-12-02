// Desenha o ícone do app (1024×1024) e salva em PNG.
// Uso: scripts/make-icon.sh (gera Resources/AppIcon.icns)
import AppKit
import SwiftUI

struct Icon: View {
    var body: some View {
        ZStack {
            // Formato padrão de ícone do macOS: 824×824 dentro de 1024, cantos contínuos.
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.20, green: 0.13, blue: 0.48),
                                              Color(red: 0.06, green: 0.05, blue: 0.17)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    RadialGradient(colors: [Color(red: 0.55, green: 0.35, blue: 1.0).opacity(0.55), .clear],
                                   center: .init(x: 0.5, y: 0.42), startRadius: 0, endRadius: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 186, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 186, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.03)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 14)

            Screen()
                .frame(width: 640, height: 430)
                .offset(y: -18)

            // pezinho do monitor
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.25)],
                                                startPoint: .top, endPoint: .bottom))
                    .frame(width: 70, height: 56)
                Capsule().fill(Color.white.opacity(0.5)).frame(width: 220, height: 18)
            }
            .offset(y: 251)
        }
        .frame(width: 1024, height: 1024)
    }
}

/// A "tela de bloqueio": céu de pôr do sol estilo anime, sol, montanhas, relógio e traços de movimento.
struct Screen: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: Color(red: 0.24, green: 0.16, blue: 0.55), location: 0),
                .init(color: Color(red: 0.93, green: 0.33, blue: 0.62), location: 0.48),
                .init(color: Color(red: 1.00, green: 0.62, blue: 0.40), location: 0.75),
                .init(color: Color(red: 1.00, green: 0.82, blue: 0.48), location: 1),
            ], startPoint: .top, endPoint: .bottom)

            // sol
            Circle()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.97, blue: 0.85), Color(red: 1, green: 0.78, blue: 0.45)],
                                     center: .center, startRadius: 0, endRadius: 120))
                .frame(width: 210, height: 210)
                .shadow(color: Color(red: 1, green: 0.7, blue: 0.5).opacity(0.9), radius: 50)
                .offset(y: 90)

            // estrelinhas
            ForEach(0..<14, id: \.self) { i in
                let xs: [CGFloat] = [-270, -210, -150, -90, -30, 40, 110, 170, 240, 285, -240, 200, -120, 60]
                let ys: [CGFloat] = [-170, -120, -185, -140, -195, -160, -190, -130, -175, -110, -80, -70, -95, -105]
                Circle().fill(Color.white.opacity(i % 3 == 0 ? 0.9 : 0.55))
                    .frame(width: i % 3 == 0 ? 7 : 4, height: i % 3 == 0 ? 7 : 4)
                    .offset(x: xs[i], y: ys[i])
            }

            // montanhas
            Mountains(points: [(0, 0.80), (0.16, 0.62), (0.30, 0.74), (0.46, 0.56), (0.62, 0.72), (0.78, 0.58), (1, 0.76)])
                .fill(Color(red: 0.45, green: 0.19, blue: 0.47))
            Mountains(points: [(0, 0.88), (0.2, 0.76), (0.38, 0.86), (0.58, 0.74), (0.8, 0.86), (1, 0.80)])
                .fill(Color(red: 0.16, green: 0.07, blue: 0.24))

            // traços de movimento
            VStack(alignment: .leading, spacing: 26) {
                Capsule().frame(width: 230, height: 7).offset(x: -40)
                Capsule().frame(width: 150, height: 7).offset(x: 60)
                Capsule().frame(width: 190, height: 7).offset(x: -10)
            }
            .foregroundStyle(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.85)],
                                            startPoint: .leading, endPoint: .trailing))
            .offset(x: 130, y: 52)

            // relógio da tela de bloqueio
            VStack(spacing: 4) {
                Image(systemName: "lock.fill").font(.system(size: 30, weight: .bold))
                Text("9:41").font(.system(size: 108, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .offset(y: -88)
        }
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous)
            .strokeBorder(Color.white.opacity(0.9), lineWidth: 14))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
    }
}

struct Mountains: Shape {
    let points: [(CGFloat, CGFloat)]
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        for (x, y) in points { p.addLine(to: CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
MainActor.assumeIsolated {
    let r = ImageRenderer(content: Icon())
    r.scale = 1
    r.isOpaque = false
    guard let cg = r.cgImage else { fatalError("render falhou") }
    let rep = NSBitmapImageRep(cgImage: cg)
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
    print("ok", out.path)
}
