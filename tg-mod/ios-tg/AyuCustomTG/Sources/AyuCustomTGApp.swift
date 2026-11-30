import SwiftUI

@main
struct AyuCustomTGApp: App {
    @StateObject private var tg = TelegramService()
    @State private var selectedTab = 0

    var body: some Scene {
        WindowGroup {
            Group {
                if tg.isAuthorized {
                    TabView(selection: $selectedTab) {
                        ChatsListView(tg: tg)
                            .tabItem {
                                Label("Чаты", systemImage: "bubble.left.and.bubble.right.fill")
                            }
                            .tag(0)

                        DeletedArchiveView(tg: tg)
                            .tabItem {
                                Label("Архив", systemImage: "trash.slash.fill")
                            }
                            .tag(1)

                        ProfileAndGiftsView(tg: tg)
                            .tabItem {
                                Label("Профиль", systemImage: "gift.fill")
                            }
                            .tag(2)

                        CustomizationStudioView(tg: tg)
                            .tabItem {
                                Label("Студия", systemImage: "slider.horizontal.3")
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
        }
    }
}
