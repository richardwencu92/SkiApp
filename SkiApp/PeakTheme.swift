import SwiftUI
import UIKit

enum PeakTheme {
    static let action = adaptive(light: 0x773C52, dark: 0xF5B9A3)
    static let actionFill = color(0x803C55)
    static let tintedSurface = adaptive(light: 0xF7D7C5, dark: 0x493043)
    static let profileSurface = adaptive(light: 0xFFF4EC, dark: 0x583C50)
    static let inputSurface = adaptive(light: 0xFFF6ED, dark: 0x3C2D3C)
    static let inputBorder = adaptive(light: 0xA87A79, dark: 0xA7879C)
    static let accent = adaptive(light: 0x635087, dark: 0xCEBAEF)
    static let pageSurface = adaptive(light: 0xFFFBF4, dark: 0x241D2A)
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

struct PeakPanelButtonStyle: ButtonStyle {
    var isProminent = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .foregroundStyle(isProminent ? Color.white : PeakTheme.action)
            .background(isProminent ? PeakTheme.actionFill : PeakTheme.inputSurface)
            .overlay {
                Rectangle()
                    .strokeBorder(isProminent ? .clear : PeakTheme.inputBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.5)
    }
}

extension View {
    func peakInputBox() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(PeakTheme.inputSurface, in: Rectangle())
            .overlay {
                Rectangle()
                    .strokeBorder(PeakTheme.inputBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
    }

    func peakSelectionBox() -> some View {
        HStack(spacing: 10) {
            self.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(PeakTheme.action)
                .accessibilityHidden(true)
        }
        .peakInputBox()
    }

    func peakTripList() -> some View {
        listStyle(.plain)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .peakPageBackground()
    }

    func peakPanelRow(fill: Color = .clear, topRule: Bool = false) -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(
                fill
                    .overlay(alignment: .top) {
                        if topRule { peakPanelRule }
                    }
                    .overlay(alignment: .bottom) { peakPanelRule }
                    .allowsHitTesting(false)
            )
    }

    private var peakPanelRule: some View {
        Rectangle()
            .fill(PeakTheme.inputBorder.opacity(0.36))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    func peakPageBackground() -> some View {
        scrollContentBackground(.hidden)
            .background {
                PeakTheme.pageSurface.ignoresSafeArea()
            }
    }
}
