import AppKit
import SwiftUI

extension Font {
    /// A system text style multiplied by the user's text size preference.
    static func scaled(
        _ style: NSFont.TextStyle,
        by scale: Double,
        weight: Font.Weight = .regular
    ) -> Font {
        let base = NSFont.preferredFont(forTextStyle: style).pointSize
        return .system(size: base * scale, weight: weight)
    }
}
