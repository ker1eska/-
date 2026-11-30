import Combine
import SwiftUI
import UIKit

private enum RacerCarKind: Int, CaseIterable, Identifiable {
    case blue = 0
    case yellow = 1
    case green = 2
    case red = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .blue: return "Синяя"
        case .yellow: return "Жёлтая"
        case .green: return "Зелёная"
        case .red: return "Красная"
        }
    }

    var bodyColor: Color {
        switch self {
        case .blue: return Color(red: 0.16, green: 0.48, blue: 0.98)
        case .yellow: return Color(red: 0.96, green: 0.76, blue: 0.10)
        case .green: return Color(red: 0.14, green: 0.78, blue: 0.36)
        case .red: return Color(red: 0.94, green: 0.22, blue: 0.22)
        }
    }

    var stripeColor: Color {
        switch self {
        case .blue: return Color(red: 0.72, green: 0.90, blue: 1.0)
        case .yellow: return Color(red: 0.12, green: 0.12, blue: 0.14)
        case .green: return Color(red: 0.80, green: 1.0, blue: 0.86)
        case .red: return Color.white
        }
    }
}

private struct TrafficObstacle: Identifiable {
    let id = UUID()
    let lane: Int
    var y: CGFloat
    let color: Color
    let speedFactor: CGFloat
}

struct PixelRacerGameView: View {
    let onVerifyPin: (String) -> Bool
    let onUnlock: () -> Void

    @State private var selectedCar: RacerCarKind = .blue
    @State private var playerLane: Int = 1
    @State private var obstacles: [TrafficObstacle] = []
    @State private var roadOffset: CGFloat = 0
    @State private var score: Int = 0
    @State private var bestScore: Int = UserDefaults.standard.integer(forKey: "pixel_racer_best_score")
    @State private var speedLevel: Int = 1
    @State private var isPlaying: Bool = true
    @State private var isCrashed: Bool = false

    @State private var showPinPrompt: Bool = false
    @State private var pinInput: String = ""
    @State private var pinError: String?

    private let tickTimer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()
    private let lanes = 3

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.08, blue: 0.11).ignoresSafeArea()

            VStack(spacing: 12) {
                headerHUD
                garagePicker
                roadCanvas
                controlsBar
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if showPinPrompt {
                redCarPinOverlay
            }
        }
        .onReceive(tickTimer) { _ in
            guard isPlaying, !isCrashed, !showPinPrompt else { return }
            stepGame()
        }
        .preferredColorScheme(.dark)
    }

    private var headerHUD: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PIXEL RACER")
                    .font(.system(size: 20, weight: .black, design: .monospaced))
                    .foregroundColor(Color(red: 0.36, green: 0.96, blue: 0.48))
                Text("LVL \(speedLevel) • \(selectedCar.title.uppercased())")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
            }

            Spacer()

            statBox(label: "SCORE", value: "\(score)")
            statBox(label: "BEST", value: "\(bestScore)")

            Button {
                if isCrashed {
                    restartGame()
                } else {
                    isPlaying.toggle()
                }
            } label: {
                Image(systemName: isCrashed ? "arrow.counterclockwise" : (isPlaying ? "pause.fill" : "play.fill"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func statBox(label: String, value: String) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundColor(.gray)
            Text(value)
                .font(.system(size: 15, weight: .black, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private var garagePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ГАРАЖ МАШИНОК")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(.gray)

            HStack(spacing: 8) {
                ForEach(RacerCarKind.allCases) { car in
                    let isSelected = selectedCar == car
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        if car == .red {
                            pinInput = ""
                            pinError = nil
                            showPinPrompt = true
                        } else {
                            selectedCar = car
                        }
                    } label: {
                        VStack(spacing: 5) {
                            PixelCarSprite(bodyColor: car.bodyColor, stripeColor: car.stripeColor)
                                .frame(width: 24, height: 34)
                            Text(car.title)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(isSelected ? .white : .gray)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            (isSelected ? car.bodyColor.opacity(0.24) : Color.white.opacity(0.05)),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? car.bodyColor : Color.white.opacity(0.08), lineWidth: isSelected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var roadCanvas: some View {
        GeometryReader { geo in
            let roadW = geo.size.width
            let roadH = geo.size.height
            let laneW = roadW / CGFloat(lanes)

            ZStack {
                // Grass/shoulder
                HStack(spacing: 0) {
                    Color(red: 0.10, green: 0.34, blue: 0.16).frame(width: 14)
                    Color(red: 0.15, green: 0.16, blue: 0.20)
                    Color(red: 0.10, green: 0.34, blue: 0.16).frame(width: 14)
                }

                // Pixel curb blocks
                VStack(spacing: 0) {
                    ForEach(0..<18, id: \.self) { idx in
                        HStack {
                            Rectangle()
                                .fill((idx + Int(roadOffset / 24)) % 2 == 0 ? Color.red : Color.white)
                                .frame(width: 6, height: roadH / 16)
                            Spacer()
                            Rectangle()
                                .fill((idx + Int(roadOffset / 24)) % 2 == 0 ? Color.red : Color.white)
                                .frame(width: 6, height: roadH / 16)
                        }
                        .padding(.horizontal, 10)
                    }
                }

                // Dashed lane dividers
                ForEach(1..<lanes, id: \.self) { divider in
                    let x = laneW * CGFloat(divider)
                    Path { p in
                        var y = (roadOffset.truncatingRemainder(dividingBy: 48)) - 48
                        while y < roadH {
                            p.move(to: CGPoint(x: x, y: y))
                            p.addLine(to: CGPoint(x: x, y: y + 24))
                            y += 48
                        }
                    }
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 4))
                }

                // Enemy traffic pixel cars
                ForEach(obstacles) { obs in
                    PixelCarSprite(bodyColor: obs.color, stripeColor: .black.opacity(0.5))
                        .frame(width: 38, height: 56)
                        .rotationEffect(.degrees(180))
                        .position(
                            x: laneW * (CGFloat(obs.lane) + 0.5),
                            y: obs.y * roadH
                        )
                }

                // Player pixel car
                PixelCarSprite(bodyColor: selectedCar.bodyColor, stripeColor: selectedCar.stripeColor)
                    .frame(width: 42, height: 62)
                    .position(
                        x: laneW * (CGFloat(playerLane) + 0.5),
                        y: roadH - 64
                    )

                if isCrashed {
                    VStack(spacing: 12) {
                        Text("GAME OVER")
                            .font(.system(size: 28, weight: .black, design: .monospaced))
                            .foregroundColor(.red)
                        Text("SCORE: \(score)")
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                        Button {
                            restartGame()
                        } label: {
                            Text("ЗАНОВО")
                                .font(.system(size: 15, weight: .black, design: .monospaced))
                                .foregroundColor(.black)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 10)
                                .background(Color(red: 0.36, green: 0.96, blue: 0.48), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(24)
                    .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.red.opacity(0.6), lineWidth: 2))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.14), lineWidth: 2))
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onEnded { val in
                        if val.translation.width < -18 { moveLeft() }
                        else if val.translation.width > 18 { moveRight() }
                    }
            )
            .onTapGesture { loc in
                if loc.x < geo.size.width / 2 { moveLeft() } else { moveRight() }
            }
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 12) {
            Button {
                moveLeft()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrowtriangle.left.fill")
                    Text("ВЛЕВО")
                }
                .font(.system(size: 14, weight: .black, design: .monospaced))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }

            Button {
                moveRight()
            } label: {
                HStack(spacing: 6) {
                    Text("ВПРАВО")
                    Image(systemName: "arrowtriangle.right.fill")
                }
                .font(.system(size: 14, weight: .black, design: .monospaced))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var redCarPinOverlay: some View {
        ZStack {
            Color.black.opacity(0.82)
                .ignoresSafeArea()
                .onTapGesture { showPinPrompt = false }

            VStack(spacing: 16) {
                HStack {
                    PixelCarSprite(bodyColor: RacerCarKind.red.bodyColor, stripeColor: .white)
                        .frame(width: 24, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("КРАСНАЯ МАШИНКА")
                            .font(.system(size: 15, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                        Text("Введите пароль гаража")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.gray)
                    }
                    Spacer()
                    Button {
                        showPinPrompt = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(.gray)
                    }
                }

                // Masked PIN dots
                HStack(spacing: 10) {
                    let dotCount = max(6, pinInput.count)
                    ForEach(0..<dotCount, id: \.self) { idx in
                        Circle()
                            .fill(idx < pinInput.count ? Color.red : Color.white.opacity(0.16))
                            .frame(width: 13, height: 13)
                    }
                }
                .padding(.vertical, 8)

                if let pinError {
                    Text(pinError)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.red)
                }

                let rows: [[String]] = [
                    ["1", "2", "3"],
                    ["4", "5", "6"],
                    ["7", "8", "9"],
                    ["⌫", "0", "OK"]
                ]
                VStack(spacing: 8) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(row, id: \.self) { key in
                                Button {
                                    handlePinKey(key)
                                } label: {
                                    Text(key)
                                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                                        .foregroundColor(key == "OK" ? .white : .white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 48)
                                        .background(
                                            key == "OK" ? Color.red : Color.white.opacity(0.1),
                                            in: RoundedRectangle(cornerRadius: 10)
                                        )
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
            .background(Color(red: 0.11, green: 0.12, blue: 0.15), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.red.opacity(0.4), lineWidth: 1.5))
            .padding(.horizontal, 26)
        }
    }

    private func handlePinKey(_ key: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pinError = nil
        if key == "⌫" {
            if !pinInput.isEmpty { pinInput.removeLast() }
            return
        }
        if key == "OK" {
            submitPin()
            return
        }
        if pinInput.count < 12 {
            pinInput.append(key)
            if pinInput.count >= 4 && onVerifyPin(pinInput) {
                submitPin()
            }
        }
    }

    private func submitPin() {
        if onVerifyPin(pinInput) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showPinPrompt = false
            pinInput = ""
            onUnlock()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            pinError = "Неверный пароль"
            pinInput = ""
        }
    }

    private func moveLeft() {
        guard !isCrashed, !showPinPrompt else { return }
        if playerLane > 0 {
            withAnimation(.easeOut(duration: 0.1)) { playerLane -= 1 }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func moveRight() {
        guard !isCrashed, !showPinPrompt else { return }
        if playerLane < lanes - 1 {
            withAnimation(.easeOut(duration: 0.1)) { playerLane += 1 }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func restartGame() {
        obstacles = []
        playerLane = 1
        score = 0
        speedLevel = 1
        isCrashed = false
        isPlaying = true
    }

    private func stepGame() {
        let baseSpeed: CGFloat = 0.011 + CGFloat(min(speedLevel, 10)) * 0.0014
        roadOffset += 6 + CGFloat(speedLevel)

        for i in obstacles.indices {
            obstacles[i].y += baseSpeed * obstacles[i].speedFactor
        }

        let passedCount = obstacles.filter { $0.y > 1.08 }.count
        if passedCount > 0 {
            score += passedCount * 10
            if score > bestScore {
                bestScore = score
                UserDefaults.standard.set(bestScore, forKey: "pixel_racer_best_score")
            }
            speedLevel = 1 + score / 100
        }
        obstacles.removeAll { $0.y > 1.08 }

        // Spawn rival pixel cars with guaranteed passable lane
        let minTopY = obstacles.map(\.y).min() ?? 1.0
        if minTopY > 0.30 {
            let spawnLane = Int.random(in: 0..<lanes)
            let colors: [Color] = [
                Color(red: 0.56, green: 0.62, blue: 0.72),
                Color(red: 0.94, green: 0.52, blue: 0.18),
                Color(red: 0.70, green: 0.34, blue: 0.94),
                Color(red: 0.25, green: 0.80, blue: 0.76)
            ]
            obstacles.append(
                TrafficObstacle(
                    lane: spawnLane,
                    y: -0.08,
                    color: colors.randomElement() ?? .gray,
                    speedFactor: CGFloat.random(in: 0.92...1.12)
                )
            )
        }

        // Hitbox check near bottom player position (~0.82 - 0.94)
        for obs in obstacles {
            if obs.lane == playerLane && obs.y > 0.76 && obs.y < 0.94 {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                isCrashed = true
                isPlaying = false
                break
            }
        }
    }
}

private struct PixelCarSprite: View {
    let bodyColor: Color
    let stripeColor: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 8
            let h = geo.size.height / 12
            ZStack(alignment: .topLeading) {
                // Wheels
                Rectangle().fill(Color.black).frame(width: w * 1.4, height: h * 2.5).offset(x: 0, y: h * 1.8)
                Rectangle().fill(Color.black).frame(width: w * 1.4, height: h * 2.5).offset(x: w * 6.6, y: h * 1.8)
                Rectangle().fill(Color.black).frame(width: w * 1.4, height: h * 2.5).offset(x: 0, y: h * 7.8)
                Rectangle().fill(Color.black).frame(width: w * 1.4, height: h * 2.5).offset(x: w * 6.6, y: h * 7.8)

                // Main chassis
                Rectangle().fill(bodyColor).frame(width: w * 5.6, height: h * 11).offset(x: w * 1.2, y: h * 0.5)
                Rectangle().fill(bodyColor).frame(width: w * 4.4, height: h * 12).offset(x: w * 1.8, y: 0)

                // Racing stripe
                Rectangle().fill(stripeColor).frame(width: w * 1.2, height: h * 11.4).offset(x: w * 3.4, y: h * 0.3)

                // Windshield & rear glass
                Rectangle().fill(Color(red: 0.12, green: 0.18, blue: 0.28)).frame(width: w * 4.2, height: h * 2.2).offset(x: w * 1.9, y: h * 3.0)
                Rectangle().fill(Color(red: 0.12, green: 0.18, blue: 0.28)).frame(width: w * 3.8, height: h * 1.6).offset(x: w * 2.1, y: h * 7.4)

                // Headlights
                Rectangle().fill(Color.yellow).frame(width: w * 1.2, height: h * 0.9).offset(x: w * 1.4, y: h * 0.3)
                Rectangle().fill(Color.yellow).frame(width: w * 1.2, height: h * 0.9).offset(x: w * 5.4, y: h * 0.3)
            }
        }
    }
}
