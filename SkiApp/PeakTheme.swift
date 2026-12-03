import SwiftUI
import UIKit

enum PeakTheme {
    static let accent = adaptive(
        light: UIColor(red: 0.06, green: 0.33, blue: 0.65, alpha: 1),
        dark: UIColor(red: 0.34, green: 0.81, blue: 0.96, alpha: 1)
    )
    static let pageTop = adaptive(
        light: UIColor(red: 0.89, green: 0.95, blue: 0.99, alpha: 1),
        dark: UIColor(red: 0.07, green: 0.16, blue: 0.28, alpha: 1)
    )
    static let pageBottom = adaptive(
        light: UIColor(red: 0.96, green: 0.99, blue: 0.99, alpha: 1),
        dark: UIColor(red: 0.05, green: 0.09, blue: 0.16, alpha: 1)
    )
    static let highlight = adaptive(
        light: UIColor(red: 0.93, green: 0.98, blue: 1, alpha: 1),
        dark: UIColor(red: 0.11, green: 0.23, blue: 0.36, alpha: 1)
    )

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

extension View {
    func peakPageBackground() -> some View {
        scrollContentBackground(.hidden)
            .background {
                LinearGradient(
                    colors: [PeakTheme.pageTop, PeakTheme.pageBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            }
    }
}
