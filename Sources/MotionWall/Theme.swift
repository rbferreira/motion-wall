import SwiftUI

/// Cores e estilos do app. Visual escuro, no estilo dos editores de vídeo da Apple.
enum Theme {
    static let background = Color(red: 0.086, green: 0.086, blue: 0.098)
    static let footer = Color(red: 0.067, green: 0.067, blue: 0.075)
    static let panel = Color.white.opacity(0.045)
    static let panelBorder = Color.white.opacity(0.08)
    static let field = Color.white.opacity(0.07)
    static let trim = Color(red: 1.0, green: 0.80, blue: 0.0)        // amarelo do recorte (como no Fotos)
    static let wallpaper = Color.white
    static let accent = Color(red: 0.36, green: 0.42, blue: 1.0)
    static let accent2 = Color(red: 0.62, green: 0.36, blue: 1.0)
    static let success = Color(red: 0.30, green: 0.85, blue: 0.50)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.42)
    static let secondaryText = Color.white.opacity(0.55)
    static let tertiaryText = Color.white.opacity(0.35)
}

/// Botão principal: gradiente, texto branco. Fica legível mesmo com a janela inativa.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white.opacity(enabled ? 1 : 0.45))
            .padding(.horizontal, 16).frame(height: 34)
            .background(
                LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing)
                    .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.3),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: Theme.accent.opacity(enabled ? 0.35 : 0), radius: 10, y: 3)
            .contentShape(Rectangle())
    }
}

/// Botão secundário: vidro translúcido.
struct GlassButtonStyle: ButtonStyle {
    var height: CGFloat = 30
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.35))
            .padding(.horizontal, 12).frame(height: height)
            .background(Color.white.opacity(configuration.isPressed ? 0.16 : 0.09),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
            .contentShape(Rectangle())
    }
}

/// Botão em cápsula escura por cima do vídeo (legível em qualquer imagem).
struct OverlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16).frame(height: 34)
            .background(Color.black.opacity(configuration.isPressed ? 0.75 : 0.6), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18)))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            .contentShape(Capsule())
    }
}

/// Botãozinho quadrado de ícone (setas de quadro a quadro etc.).
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white.opacity(0.85))
            .frame(width: 22, height: 20)
            .background(Color.white.opacity(configuration.isPressed ? 0.2 : 0.08),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Etiqueta escura por cima do vídeo.
struct Chip<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 6) { content }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).frame(height: 24)
            .background(Color.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
    }
}
