import SwiftUI

enum AvatarInitials {
    static func initials(for title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "?" }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        let letterParts = words.compactMap { word -> String? in
            guard let first = word.first, first.isLetter else { return nil }
            return String(first).uppercased()
        }
        if !letterParts.isEmpty {
            return String(letterParts.prefix(2).joined())
        }
        return "#"
    }

    static func color(fromHex hex: String?) -> Color? {
        guard let hex else { return nil }
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let red = Double((value >> 16) & 0xff) / 255.0
        let green = Double((value >> 8) & 0xff) / 255.0
        let blue = Double(value & 0xff) / 255.0
        return Color(red: red, green: green, blue: blue)
    }

    static func fallbackColor(for seed: String) -> Color {
        let palette: [Color] = [.blue, .indigo, .purple, .teal, .green, .orange, .pink]
        let hash = seed.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }
}

struct AvatarView: View {
    let title: String
    let hexColor: String?
    let isGroup: Bool
    var size: CGFloat = 36
    var imageData: Data?

    var body: some View {
        let background = AvatarInitials.color(fromHex: hexColor)
            ?? AvatarInitials.fallbackColor(for: title)
        ZStack {
            Circle()
                .fill(background.gradient)
            if isGroup {
                Image(systemName: "person.2.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text(AvatarInitials.initials(for: title))
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
