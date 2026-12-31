import AppKit
import SwiftUI

/// Colours for message bubbles and their text.
///
/// Bubbles use opaque fills so white text keeps at least 4.5:1 contrast in light and dark mode.
/// With Increase Contrast on, the fills get darker and keep at least 7:1.
enum BubbleColors {
    struct RGB: Equatable {
        let red: Double
        let green: Double
        let blue: Double

        static let white = RGB(red: 1, green: 1, blue: 1)
        static let black = RGB(red: 0, green: 0, blue: 0)

        var color: Color {
            Color(.sRGB, red: red, green: green, blue: blue)
        }

        /// WCAG relative luminance.
        var luminance: Double {
            func linear(_ channel: Double) -> Double {
                channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        /// WCAG contrast ratio between two colours, from 1 to 21.
        func contrastRatio(with other: RGB) -> Double {
            let lighter = max(luminance, other.luminance)
            let darker = min(luminance, other.luminance)
            return (lighter + 0.05) / (darker + 0.05)
        }

        /// This colour drawn at `alpha` over `background`.
        func composited(alpha: Double, over background: RGB) -> RGB {
            RGB(
                red: red * alpha + background.red * (1 - alpha),
                green: green * alpha + background.green * (1 - alpha),
                blue: blue * alpha + background.blue * (1 - alpha)
            )
        }
    }

    struct Palette {
        let standard: RGB
        let increasedContrast: RGB

        func fill(increasedContrast isIncreased: Bool) -> RGB {
            isIncreased ? increasedContrast : standard
        }
    }

    static let rcs = Palette(
        standard: RGB(red: 0.04, green: 0.41, blue: 0.90),
        increasedContrast: RGB(red: 0.00, green: 0.30, blue: 0.70)
    )
    static let sms = Palette(
        standard: RGB(red: 0.07, green: 0.49, blue: 0.36),
        increasedContrast: RGB(red: 0.02, green: 0.33, blue: 0.24)
    )
    static let failed = Palette(
        standard: RGB(red: 0.78, green: 0.10, blue: 0.10),
        increasedContrast: RGB(red: 0.58, green: 0.00, blue: 0.00)
    )

    /// Footer text for failed messages, on the window background.
    static let failedTextLight = Palette(
        standard: RGB(red: 0.78, green: 0.10, blue: 0.10),
        increasedContrast: RGB(red: 0.58, green: 0.00, blue: 0.00)
    )
    static let failedTextDark = Palette(
        standard: RGB(red: 1.00, green: 0.45, blue: 0.42),
        increasedContrast: RGB(red: 1.00, green: 0.62, blue: 0.60)
    )

    /// The fill for an outgoing bubble.
    static func outgoingFill(usesRCS: Bool, failed isFailed: Bool, increasedContrast: Bool) -> RGB {
        let palette = isFailed ? failed : (usesRCS ? rcs : sms)
        return palette.fill(increasedContrast: increasedContrast)
    }

    /// The fill behind a quote or card inside an outgoing bubble.
    static func outgoingInsetFill(over bubble: RGB) -> RGB {
        RGB.black.composited(alpha: 0.16, over: bubble)
    }

    /// Failed-message text, which adapts to light and dark mode.
    static func failedText(increasedContrast: Bool) -> Color {
        let light = failedTextLight.fill(increasedContrast: increasedContrast)
        let dark = failedTextDark.fill(increasedContrast: increasedContrast)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }
}
