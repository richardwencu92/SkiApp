import SwiftUI
import UIKit

enum PeakTheme {
    static let coverCornerRadius: CGFloat = 5
    static let action = adaptive(light: 0x773C52, dark: 0xF5B9A3)
    static let actionFill = color(0x803C55)
    static let tintedSurface = adaptive(light: 0xF7D7C5, dark: 0x493043)
    static let profileSurface = adaptive(light: 0xFFF4EC, dark: 0x583C50)
    static let accent = adaptive(light: 0x635087, dark: 0xCEBAEF)
    static let pageTop = adaptive(light: 0xFFF3E6, dark: 0x302534)
    static let pageBottom = adaptive(light: 0xFFFBF4, dark: 0x241D2A)
    static let highlight = adaptive(light: 0xF2E9FA, dark: 0x3F314D)
    static let tripSurface = adaptive(light: 0xFFFBF4, dark: 0x302534)
    static let coverSky = adaptive(light: 0xF9C9AB, dark: 0x654151)
    static let coverRidge = adaptive(light: 0xA78ACB, dark: 0xBD9BDD)
    static let coverSun = adaptive(light: 0xFFE695, dark: 0xEFB482)
    static let pine = adaptive(light: 0x345548, dark: 0x9CC6B0)

    static func display(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(uiColor: uiColor(hex))
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            uiColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

extension View {
    func peakTripList() -> some View {
        listStyle(.plain)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .peakPageBackground()
    }

    func peakPageBackground() -> some View {
        scrollContentBackground(.hidden)
            .background {
                LinearGradient(
                    colors: [PeakTheme.pageTop, PeakTheme.pageBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay { GroomedSnowTexture() }
                .ignoresSafeArea()
            }
    }
}

private struct GroomedSnowTexture: View {
    var body: some View {
        Canvas { context, size in
            var tracks = Path()
            for index in 0..<13 {
                let offset = CGFloat(index) * 9
                tracks.move(to: CGPoint(x: size.width * 0.64 + offset, y: -20))
                tracks.addQuadCurve(
                    to: CGPoint(x: -size.width * 0.22 + offset, y: size.height + 20),
                    control: CGPoint(x: size.width * 1.05 + offset, y: size.height * 0.49)
                )
            }
            context.stroke(tracks, with: .linearGradient(
                Gradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: PeakTheme.action.opacity(0.085), location: 0.45),
                    .init(color: .clear, location: 1)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: size.height)
            ), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
