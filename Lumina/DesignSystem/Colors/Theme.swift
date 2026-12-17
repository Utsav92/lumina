import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let luminaPrimary = Color(hex: 0x6957F5)
    static let luminaSecondary = Color(hex: 0x3984FF)
    static let luminaSuccess = Color(hex: 0x30D158)
    static let luminaWarning = Color(hex: 0xFF9F0A)
    static let luminaDestructive = Color(hex: 0xFF453A)
}

enum Theme {
    static let corner: CGFloat = 20
    static let spacing: CGFloat = 16
    static let gradient = LinearGradient(colors: [.luminaSecondary, .luminaPrimary], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Font {
    static let luminaSection = Font.system(.title2, design: .rounded, weight: .bold)
    static let luminaNumber = Font.system(.title, design: .rounded, weight: .semibold)
}

extension Int64 {
    var byteString: String { formatted(.byteCount(style: .file)) }
}
