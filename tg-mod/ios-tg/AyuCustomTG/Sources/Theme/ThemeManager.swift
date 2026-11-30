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
            (r, g, b) = (34, 197, 94)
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
            id: "telegram_blue",
            name: "Telegram Classic",
            accentHex: "#38BDF8",
            bgTopHex: "#0E1621",
            bgBottomHex: "#0A1018",
            outgoingTopHex: "#2B5278",
            outgoingBottomHex: "#1E3A5F",
            outgoingTextHex: "#FFFFFF",
            incomingBgHex: "#182533",
            incomingTextHex: "#F8FAFC"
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

struct GiftTemplate: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let defaultNumber: UInt32
    let totalSupply: UInt32
    let modelName: String
    let backdropName: String
    let rarityPermille: UInt16
    let centerHex: String
    let edgeHex: String
    let accentHex: String

    static let catalog: [GiftTemplate] = [
        GiftTemplate(id: "pepe", title: "Plush Pepe", symbol: "🐸", defaultNumber: 777, totalSupply: 2800, modelName: "Emerald Crown", backdropName: "Cyber Mint", rarityPermille: 15, centerHex: "#16A34A", edgeHex: "#052E16", accentHex: "#4ADE80"),
        GiftTemplate(id: "cap", title: "Durov's Cap", symbol: "🧢", defaultNumber: 1, totalSupply: 4999, modelName: "Obsidian Gold", backdropName: "Royal Night", rarityPermille: 8, centerHex: "#1D4ED8", edgeHex: "#090D1A", accentHex: "#60A5FA"),
        GiftTemplate(id: "locket", title: "Heart Locket", symbol: "💖", defaultNumber: 21, totalSupply: 2000, modelName: "Ruby Velvet", backdropName: "Rose Nebula", rarityPermille: 12, centerHex: "#DB2777", edgeHex: "#500724", accentHex: "#F472B6"),
        GiftTemplate(id: "shard", title: "Astral Shard", symbol: "💠", defaultNumber: 404, totalSupply: 3500, modelName: "Prism Core", backdropName: "Deep Nebula", rarityPermille: 10, centerHex: "#0284C7", edgeHex: "#082F49", accentHex: "#38BDF8"),
        GiftTemplate(id: "gem", title: "Ion Gem", symbol: "💎", defaultNumber: 88, totalSupply: 5000, modelName: "Diamond Frost", backdropName: "Arctic Sky", rarityPermille: 18, centerHex: "#0EA5E9", edgeHex: "#0C4A6E", accentHex: "#7DD3FC"),
        GiftTemplate(id: "cat", title: "Scared Cat", symbol: "🐈‍⬛", defaultNumber: 666, totalSupply: 6000, modelName: "Midnight Onyx", backdropName: "Eclipse", rarityPermille: 22, centerHex: "#7C3AED", edgeHex: "#2E1065", accentHex: "#C084FC"),
        GiftTemplate(id: "bag", title: "Loot Bag", symbol: "💰", defaultNumber: 100, totalSupply: 8000, modelName: "Midas Touch", backdropName: "Amber Vault", rarityPermille: 25, centerHex: "#D97706", edgeHex: "#451A03", accentHex: "#FBBF24"),
        GiftTemplate(id: "rose", title: "Eternal Rose", symbol: "🌹", defaultNumber: 14, totalSupply: 12000, modelName: "Crimson Bloom", backdropName: "Velvet Dusk", rarityPermille: 30, centerHex: "#E11D48", edgeHex: "#4C0519", accentHex: "#FB7185"),
        GiftTemplate(id: "peach", title: "Precious Peach", symbol: "🍑", defaultNumber: 69, totalSupply: 3000, modelName: "Golden Nectar", backdropName: "Sunset Glow", rarityPermille: 14, centerHex: "#EA580C", edgeHex: "#431407", accentHex: "#FB923C"),
        GiftTemplate(id: "cigar", title: "Vintage Cigar", symbol: "🥃", defaultNumber: 55, totalSupply: 4500, modelName: "Havana Oak", backdropName: "Mahogany", rarityPermille: 16, centerHex: "#B45309", edgeHex: "#291404", accentHex: "#F59E0B"),
        GiftTemplate(id: "mushroom", title: "Spy Agaric", symbol: "🍄", defaultNumber: 333, totalSupply: 7500, modelName: "Neon Spore", backdropName: "Mystic Forest", rarityPermille: 20, centerHex: "#DC2626", edgeHex: "#450A0A", accentHex: "#F87171"),
        GiftTemplate(id: "perfume", title: "Perfumed Bottle", symbol: "🧴", defaultNumber: 9, totalSupply: 5500, modelName: "Amethyst Crystal", backdropName: "Lavender Mist", rarityPermille: 11, centerHex: "#9333EA", edgeHex: "#3B0764", accentHex: "#D8B4FE"),
    ]

    func toModel(customNumber: UInt32? = nil) -> VisualNftGiftModel {
        VisualNftGiftModel(
            id: "gift_\(id)_\(UUID().uuidString.prefix(6))",
            title: title,
            symbol: symbol,
            number: customNumber ?? defaultNumber,
            totalSupply: totalSupply,
            modelName: modelName,
            backdropName: backdropName,
            rarityPermille: rarityPermille,
            centerHex: centerHex,
            edgeHex: edgeHex,
            accentHex: accentHex,
            pinned: true
        )
    }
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
        default: // slide_pop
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
