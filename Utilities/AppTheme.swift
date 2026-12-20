import SwiftUI

/// Dark anodized camera-inspired design tokens modeled after the Canon PowerShot G7 X Mark III hardware.
enum AppTheme {
    static let canvas = Color(red: 0.043, green: 0.045, blue: 0.053)          // #0B0B0E deep viewfinder black
    static let surface = Color(red: 0.086, green: 0.090, blue: 0.106)         // #16171B body charcoal
    static let surfaceElevated = Color(red: 0.125, green: 0.131, blue: 0.153) // #202127 control dial dark gray
    static let surfaceStroke = Color.white.opacity(0.09)

    static let canonRed = Color(red: 0.902, green: 0.180, blue: 0.239)        // #E62E3D Canon control-ring crimson
    static let amberDial = Color(red: 0.961, green: 0.620, blue: 0.043)       // #F59E0B exposure/RAW indicator amber
    static let rawCyan = Color(red: 0.220, green: 0.741, blue: 0.973)         // #38BDF8 CR3 RAW & AI accent

    static let textPrimary = Color(red: 0.953, green: 0.957, blue: 0.969)
    static let textSecondary = Color(red: 0.635, green: 0.651, blue: 0.702)
    static let textMuted = Color(red: 0.435, green: 0.451, blue: 0.502)

    static func channelColor(_ channel: HSLColorChannel) -> Color {
        switch channel {
        case .red: Color(red: 0.94, green: 0.27, blue: 0.27)
        case .orange: Color(red: 0.98, green: 0.55, blue: 0.18)
        case .yellow: Color(red: 0.96, green: 0.82, blue: 0.18)
        case .green: Color(red: 0.22, green: 0.80, blue: 0.42)
        case .aqua: Color(red: 0.16, green: 0.82, blue: 0.78)
        case .blue: Color(red: 0.26, green: 0.55, blue: 0.98)
        case .purple: Color(red: 0.64, green: 0.38, blue: 0.96)
        case .magenta: Color(red: 0.93, green: 0.30, blue: 0.72)
        }
    }
}
