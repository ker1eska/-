import SwiftUI
import UIKit

private enum AppleCalcPalette {
    static let background = Color.black
    static let digitBg = Color(red: 0x33 / 255.0, green: 0x33 / 255.0, blue: 0x33 / 255.0)
    static let digitPressed = Color(red: 0x73 / 255.0, green: 0x73 / 255.0, blue: 0x73 / 255.0)
    static let functionBg = Color(red: 0xA5 / 255.0, green: 0xA5 / 255.0, blue: 0xA5 / 255.0)
    static let functionPressed = Color(red: 0xD9 / 255.0, green: 0xD9 / 255.0, blue: 0xD9 / 255.0)
    static let operatorBg = Color(red: 0xFF / 255.0, green: 0x9F / 255.0, blue: 0x0A / 255.0)
    static let operatorPressed = Color(red: 0xFB / 255.0, green: 0xC7 / 255.0, blue: 0x8D / 255.0)
}

private enum CalcButtonKind {
    case digit(String)
    case function(symbolName: String?, text: String?, key: String)
    case operatorKey(symbolName: String, op: CalcOpModel?, key: String)
}

private struct ApplePadButtonStyle: ButtonStyle {
    let normalBg: Color
    let pressedBg: Color
    let normalFg: Color
    let pressedFg: Color
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        let bg = configuration.isPressed
            ? pressedBg
            : (isSelected ? Color.white : normalBg)
        let fg = configuration.isPressed
            ? pressedFg
            : (isSelected ? AppleCalcPalette.operatorBg : normalFg)

        configuration.label
            .foregroundColor(fg)
            .background(bg)
            .clipShape(Capsule())
            .animation(.easeOut(duration: 0.11), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}

struct CalculatorView: View {
    @Binding var snapshot: CalcSnapshotModel
    let onPressKey: (String) -> Void

    private let haptic = UIImpactFeedbackGenerator(style: .light)

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let spacing = max(12, min(16, width * 0.036))
            let hPad = spacing
            let btnSize = floor((width - hPad * 2 - spacing * 3) / 4)
            let bottomPad = max(geo.safeAreaInsets.bottom + 14, 24)

            VStack(spacing: 0) {
                Spacer(minLength: 12)

                // Apple Calculator numeric display with swipe-to-backspace
                VStack(alignment: .trailing, spacing: 4) {
                    if !snapshot.expression.isEmpty {
                        Text(snapshot.expression)
                            .font(.system(size: max(20, btnSize * 0.30), weight: .regular))
                            .foregroundColor(Color(white: 0.56))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .transition(.opacity)
                    }

                    HStack {
                        Spacer()
                        Text(snapshot.display)
                            .font(.system(size: btnSize * 1.12, weight: .light))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.38)
                            .monospacedDigit()
                    }
                }
                .padding(.horizontal, hPad + 10)
                .padding(.bottom, spacing * 1.15)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 22)
                        .onEnded { value in
                            if abs(value.translation.width) > 22 && abs(value.translation.height) < 40 {
                                haptic.impactOccurred(intensity: 0.65)
                                onPressKey("backspace")
                            }
                        }
                )

                // Exact 5-row Apple iOS Calculator keypad
                VStack(spacing: spacing) {
                    HStack(spacing: spacing) {
                        calcButton(.function(symbolName: nil, text: snapshot.clearLabel, key: "AC"), size: btnSize, wide: false)
                        calcButton(.function(symbolName: "plus.forwardslash.minus", text: nil, key: "+/-"), size: btnSize, wide: false)
                        calcButton(.function(symbolName: "percent", text: nil, key: "%"), size: btnSize, wide: false)
                        calcButton(.operatorKey(symbolName: "divide", op: .div, key: "/"), size: btnSize, wide: false)
                    }
                    HStack(spacing: spacing) {
                        calcButton(.digit("7"), size: btnSize, wide: false)
                        calcButton(.digit("8"), size: btnSize, wide: false)
                        calcButton(.digit("9"), size: btnSize, wide: false)
                        calcButton(.operatorKey(symbolName: "multiply", op: .mul, key: "*"), size: btnSize, wide: false)
                    }
                    HStack(spacing: spacing) {
                        calcButton(.digit("4"), size: btnSize, wide: false)
                        calcButton(.digit("5"), size: btnSize, wide: false)
                        calcButton(.digit("6"), size: btnSize, wide: false)
                        calcButton(.operatorKey(symbolName: "minus", op: .sub, key: "-"), size: btnSize, wide: false)
                    }
                    HStack(spacing: spacing) {
                        calcButton(.digit("1"), size: btnSize, wide: false)
                        calcButton(.digit("2"), size: btnSize, wide: false)
                        calcButton(.digit("3"), size: btnSize, wide: false)
                        calcButton(.operatorKey(symbolName: "plus", op: .add, key: "+"), size: btnSize, wide: false)
                    }
                    HStack(spacing: spacing) {
                        calcButton(.digit("0"), size: btnSize, wide: true, zeroWidth: btnSize * 2 + spacing)
                        calcButton(.digit("."), size: btnSize, wide: false)
                        calcButton(.operatorKey(symbolName: "equal", op: nil, key: "="), size: btnSize, wide: false)
                    }
                }
                .padding(.horizontal, hPad)
                .padding(.bottom, bottomPad)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppleCalcPalette.background)
            .ignoresSafeArea()
        }
        .onAppear {
            haptic.prepare()
        }
    }

    @ViewBuilder
    private func calcButton(
        _ kind: CalcButtonKind,
        size: CGFloat,
        wide: Bool,
        zeroWidth: CGFloat = 0
    ) -> some View {
        switch kind {
        case .digit(let title):
            Button {
                haptic.impactOccurred(intensity: 0.55)
                onPressKey(title)
            } label: {
                Group {
                    if wide {
                        HStack {
                            Text(title)
                                .font(.system(size: size * 0.44, weight: .regular))
                                .padding(.leading, size * 0.36)
                            Spacer()
                        }
                    } else {
                        Text(title)
                            .font(.system(size: size * 0.44, weight: .regular))
                    }
                }
                .frame(width: wide ? zeroWidth : size, height: size)
            }
            .buttonStyle(ApplePadButtonStyle(
                normalBg: AppleCalcPalette.digitBg,
                pressedBg: AppleCalcPalette.digitPressed,
                normalFg: .white,
                pressedFg: .white,
                isSelected: false
            ))

        case .function(let symbolName, let text, let key):
            Button {
                haptic.impactOccurred(intensity: 0.6)
                onPressKey(key)
            } label: {
                Group {
                    if let symbolName {
                        Image(systemName: symbolName)
                            .font(.system(size: size * 0.35, weight: .medium))
                    } else {
                        Text(text ?? "")
                            .font(.system(size: size * 0.38, weight: .medium))
                    }
                }
                .frame(width: size, height: size)
            }
            .buttonStyle(ApplePadButtonStyle(
                normalBg: AppleCalcPalette.functionBg,
                pressedBg: AppleCalcPalette.functionPressed,
                normalFg: .black,
                pressedFg: .black,
                isSelected: false
            ))

        case .operatorKey(let symbolName, let op, let key):
            let isSelected = (op != nil && snapshot.opHighlighted == op)
            Button {
                haptic.impactOccurred(intensity: 0.65)
                onPressKey(key)
            } label: {
                Image(systemName: symbolName)
                    .font(.system(size: size * 0.38, weight: .medium))
                    .frame(width: size, height: size)
            }
            .buttonStyle(ApplePadButtonStyle(
                normalBg: AppleCalcPalette.operatorBg,
                pressedBg: AppleCalcPalette.operatorPressed,
                normalFg: .white,
                pressedFg: .white,
                isSelected: isSelected
            ))
        }
    }
}
