import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r, g, b: UInt64
        switch clean.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (51, 144, 236)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    func toHex() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(
            format: "#%02X%02X%02X",
            Int((r * 255).rounded()),
            Int((g * 255).rounded()),
            Int((b * 255).rounded())
        )
    }
}

struct ThemePreset: Identifiable {
    let id: String
    let name: String
    let accentHex: String
    let bgTopHex: String
    let bgBottomHex: String
    let outgoingTopHex: String
    let outgoingBottomHex: String
    let outgoingTextHex: String
    let incomingBgHex: String
    let incomingTextHex: String

    static let all: [ThemePreset] = [
        ThemePreset(
            id: "telegram_ios",
            name: "Telegram iOS",
            accentHex: "#007AFF",
            bgTopHex: "#000000",
            bgBottomHex: "#000000",
            outgoingTopHex: "#007AFF",
            outgoingBottomHex: "#005EC4",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#1C1C1E",
            incomingTextHex: "#FFFFFF"
        ),
        ThemePreset(
            id: "telegram_blue",
            name: "Telegram Classic",
            accentHex: "#3390EC",
            bgTopHex: "#0E1621",
            bgBottomHex: "#0A1018",
            outgoingTopHex: "#2B5278",
            outgoingBottomHex: "#1E3A5F",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#182533",
            incomingTextHex: "#F8FAFC"
        ),
        ThemePreset(
            id: "ayu_emerald",
            name: "Ayu Emerald",
            accentHex: "#22C55E",
            bgTopHex: "#080C10",
            bgBottomHex: "#020406",
            outgoingTopHex: "#15803D",
            outgoingBottomHex: "#14532D",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#161B22",
            incomingTextHex: "#F3F4F6"
        ),
        ThemePreset(
            id: "obsidian_gold",
            name: "Obsidian Gold",
            accentHex: "#F59E0B",
            bgTopHex: "#110E08",
            bgBottomHex: "#050402",
            outgoingTopHex: "#D97706",
            outgoingBottomHex: "#92400E",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#1C1917",
            incomingTextHex: "#FAFAF9"
        ),
        ThemePreset(
            id: "cyber_violet",
            name: "Cyber Violet",
            accentHex: "#A855F7",
            bgTopHex: "#0F071A",
            bgBottomHex: "#05020A",
            outgoingTopHex: "#7E22CE",
            outgoingBottomHex: "#4C1D95",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#1B132A",
            incomingTextHex: "#F5F3FF"
        ),
        ThemePreset(
            id: "pure_oled",
            name: "Pure OLED",
            accentHex: "#FFFFFF",
            bgTopHex: "#000000",
            bgBottomHex: "#000000",
            outgoingTopHex: "#27272A",
            outgoingBottomHex: "#18181B",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#121214",
            incomingTextHex: "#F4F4F5"
        ),
        ThemePreset(
            id: "crimson_noir",
            name: "Crimson Noir",
            accentHex: "#F43F5E",
            bgTopHex: "#16070B",
            bgBottomHex: "#070204",
            outgoingTopHex: "#BE123C",
            outgoingBottomHex: "#881337",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#1F1217",
            incomingTextHex: "#FFF1F2"
        ),
    ]
}

extension AyuModConfigModel {
    var accentColor: Color { Color(hex: accentHex) }
    var bgTopColor: Color { Color(hex: bgTopHex) }
    var bgBottomColor: Color { Color(hex: bgBottomHex) }
    var outgoingTopColor: Color { Color(hex: outgoingTopHex) }
    var outgoingBottomColor: Color { Color(hex: outgoingBottomHex) }
    var outgoingTextColor: Color { Color(hex: outgoingTextHex) }
    var incomingBgColor: Color { Color(hex: incomingBgHex) }
    var incomingTextColor: Color { Color(hex: incomingTextHex) }

    var springAnimation: Animation {
        let speed = max(0.25, animSpeed)
        return .spring(response: springResponse / speed, dampingFraction: springDamping)
    }

    var timedAnimation: Animation {
        let speed = max(0.25, animSpeed)
        return .easeInOut(duration: 0.28 / speed)
    }

    var messageTransition: AnyTransition {
        switch messageAnim {
        case "none":
            return .identity
        case "scale_fade":
            return .scale(scale: 0.88).combined(with: .opacity)
        case "blur_rise":
            return .move(edge: .bottom).combined(with: .opacity)
        case "snappy":
            return .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .opacity
            )
        default:
            return .move(edge: .bottom).combined(with: .scale(scale: 0.94)).combined(with: .opacity)
        }
    }

    mutating func applyPreset(_ preset: ThemePreset) {
        themePreset = preset.name
        accentHex = preset.accentHex
        bgTopHex = preset.bgTopHex
        bgBottomHex = preset.bgBottomHex
        outgoingTopHex = preset.outgoingTopHex
        outgoingBottomHex = preset.outgoingBottomHex
        outgoingTextHex = preset.outgoingTextHex
        incomingBgHex = preset.incomingBgHex
        incomingTextHex = preset.incomingTextHex
    }
}
