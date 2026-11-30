import SwiftUI

@main
struct AyuCustomTGApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var tg = TelegramService()
    @State private var selectedTab = 0
    @State private var isGameUnlocked = false

    var body: some Scene {
        WindowGroup {
            Group {
                if !isGameUnlocked {
                    PixelRacerGameView(
                        onVerifyPin: { pin in tg.verifyGamePin(pin) },
                        onUnlock: {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isGameUnlocked = true
                            }
                        }
                    )
                } else if tg.isAuthorized {
                    TabView(selection: $selectedTab) {
                        ChatsListView(tg: tg, onLockToGame: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isGameUnlocked = false
                            }
                        })
                        .tabItem {
                            Label("Чаты", systemImage: "message.fill")
                        }
                        .tag(0)

                        DeletedArchiveView(tg: tg)
                            .tabItem {
                                Label("Архив", systemImage: "archivebox.fill")
                            }
                            .tag(1)

                        ProfileAndGiftsView(tg: tg)
                            .tabItem {
                                Label("Профиль", systemImage: "person.crop.circle.fill")
                            }
                            .tag(2)

                        CustomizationStudioView(tg: tg, onLockToGame: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isGameUnlocked = false
                            }
                        })
                        .tabItem {
                            Label("Настройки", systemImage: "gearshape.fill")
                        }
                        .tag(3)
                    }
                    .tint(tg.config.accentColor)
                    .animation(tg.config.tabBounce ? tg.config.springAnimation : nil, value: selectedTab)
                } else {
                    AuthFlowView(tg: tg)
                }
            }
            .preferredColorScheme(.dark)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    isGameUnlocked = false
                }
            }
        }
    }
}
