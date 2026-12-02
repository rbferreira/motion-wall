// Gera um vídeo de demonstração (pôr do sol animado, 12 s, 1080p) sem direitos autorais.
// Uso: scripts/demo-video.sh [saida.mp4]
import AppKit
import SwiftUI

struct Ridge: Shape {
    let pts: [(CGFloat, CGFloat)]
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r.minX, y: r.maxY))
        for (x, y) in pts { p.addLine(to: CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath(); return p
    }
}

struct Scene: View {
    let t: Double   // 0…1
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(stops: [
                    .init(color: Color(red: 0.10, green: 0.07, blue: 0.30), location: 0),
                    .init(color: Color(red: 0.36, green: 0.18, blue: 0.62), location: 0.35),
                    .init(color: Color(red: 0.93, green: 0.33, blue: 0.62), location: 0.62),
                    .init(color: Color(red: 1.00, green: 0.62, blue: 0.40), location: 0.80),
                    .init(color: Color(red: 1.00, green: 0.84, blue: 0.52), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                ForEach(0..<60, id: \.self) { i in
                    let x = CGFloat((i * 7919) % 1000) / 1000 * w
                    let y = CGFloat((i * 104729) % 1000) / 1000 * h * 0.42
                    let tw = 0.5 + 0.5 * sin(t * .pi * 2 * 3 + Double(i))
                    Circle().fill(.white.opacity(0.25 + 0.6 * tw))
                        .frame(width: i % 5 == 0 ? 4 : 2.5, height: i % 5 == 0 ? 4 : 2.5)
                        .position(x: x, y: y)
                }
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.97, blue: 0.86), Color(red: 1, green: 0.76, blue: 0.45)],
                                         center: .center, startRadius: 0, endRadius: h * 0.16))
                    .frame(width: h * 0.32, height: h * 0.32)
                    .shadow(color: Color(red: 1, green: 0.65, blue: 0.5), radius: h * 0.09)
                    .position(x: w * 0.5, y: h * (0.70 - 0.05 * t))
                ForEach(0..<4, id: \.self) { i in
                    let speed = 0.35 + Double(i) * 0.12
                    let x = (CGFloat((Double(i) * 0.31 + t * speed).truncatingRemainder(dividingBy: 1.3)) - 0.15) * w
                    Capsule().fill(Color.white.opacity(0.18))
                        .frame(width: w * (0.18 + 0.05 * CGFloat(i)), height: h * 0.018)
                        .blur(radius: 6)
                        .position(x: x, y: h * (0.30 + 0.07 * CGFloat(i)))
                }
                Ridge(pts: [(0, 0.80), (0.12, 0.66), (0.26, 0.74), (0.42, 0.60), (0.58, 0.72), (0.74, 0.62), (0.9, 0.70), (1, 0.66)])
                    .fill(Color(red: 0.45, green: 0.19, blue: 0.47)).offset(x: -w * 0.02 * t)
                Ridge(pts: [(0, 0.86), (0.18, 0.78), (0.34, 0.86), (0.55, 0.76), (0.76, 0.86), (1, 0.80)])
                    .fill(Color(red: 0.28, green: 0.11, blue: 0.34)).offset(x: -w * 0.04 * t)
                Ridge(pts: [(0, 0.93), (0.25, 0.87), (0.5, 0.94), (0.72, 0.88), (1, 0.92)])
                    .fill(Color(red: 0.13, green: 0.05, blue: 0.20)).offset(x: -w * 0.07 * t)
            }
            .frame(width: w * 1.1, height: h)
        }
        .frame(width: 1920, height: 1080)
        .clipped()
    }
}

let dir = CommandLine.arguments[1]
let n = 360
MainActor.assumeIsolated {
    for i in 0..<n {
        let r = ImageRenderer(content: Scene(t: Double(i) / Double(n)))
        r.scale = 1
        guard let cg = r.cgImage else { fatalError() }
        let rep = NSBitmapImageRep(cgImage: cg)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: String(format: "%@/f%04d.png", dir, i)))
    }
    print("ok")
}
