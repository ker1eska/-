import SwiftUI

@main
struct CalcVaultApp: App {
    @Environment(\.scenePhase) private var scenePhase

    private let engine = CalcVaultEngine()
    @State private var snapshot: CalcSnapshotModel = .initial
    @State private var isUnlocked = false
    @State private var privacyCoverActive = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                CalculatorView(snapshot: $snapshot) { key in
                    Task {
                        let next = await engine.pressKey(key)
                        await MainActor.run {
                            snapshot = next
                            if next.unlocked && !isUnlocked {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    isUnlocked = true
                                }
                            }
                        }
                    }
                }

                if isUnlocked && !privacyCoverActive {
                    VaultView(engine: engine) {
                        engine.lock()
                        ThumbnailMemoryCache.shared.clear()
                        snapshot = engine.snapshot()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            isUnlocked = false
                        }
                    }
                    .transition(.opacity)
                }
            }
            .preferredColorScheme(.dark)
            .statusBarHidden(false)
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    privacyCoverActive = false
                case .inactive:
                    // Visually disguise as Calculator in App Switcher / Control Center without breaking system alerts
                    if isUnlocked {
                        privacyCoverActive = true
                    }
                case .background:
                    if isUnlocked {
                        engine.lock()
                        ThumbnailMemoryCache.shared.clear()
                        snapshot = engine.snapshot()
                        isUnlocked = false
                    }
                    privacyCoverActive = false
                @unknown default:
                    break
                }
            }
        }
    }
}
