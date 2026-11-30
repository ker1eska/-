import SwiftUI
import TDLibKit
import UIKit

private enum ChatFilterTab: String, CaseIterable {
    case all = "Все"
    case unread = "Непрочитанные"
}

struct ChatsListView: View {
    @ObservedObject var tg: TelegramService
    @State private var searchText = ""
    @State private var filter: ChatFilterTab = .all

    private var filteredChats: [Chat] {
        tg.sortedChats.filter { chat in
            if filter == .unread && chat.unreadCount == 0 && !chat.isMarkedAsUnread {
                return false
            }
            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                return chat.title.localizedCaseInsensitiveContains(searchText)
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [tg.config.bgTopColor, tg.config.bgBottomColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    filterBar

                    if filteredChats.isEmpty {
                        Spacer()
                        VStack(spacing: 10) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 40))
                                .foregroundColor(tg.config.accentColor.opacity(0.8))
                            Text("Чатов пока нет")
                                .font(.headline)
                            Text("Потяните вниз для обновления")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    } else {
                        List {
                            ForEach(filteredChats) { chat in
                                NavigationLink(value: chat.id) {
                                    ChatRowView(tg: tg, chat: chat)
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(Color.white.opacity(0.08))
                                .swipeActions(edge: .leading) {
                                    Button {
                                        Task { await tg.markChatReadNow(chat.id) }
                                    } label: {
                                        Label("Прочитать", systemImage: "eye")
                                    }
                                    .tint(tg.config.accentColor)
                                }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .refreshable {
                            await tg.reloadChats()
                        }
                    }
                }
            }
            .navigationTitle("Чаты")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Поиск чатов")
            .navigationDestination(for: Int64.self) { chatId in
                ChatRoomView(tg: tg, chatId: chatId)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        var next = tg.config
                        let allOff = next.ghostDontReadMessages && next.ghostHideOnline
                        next.ghostDontReadMessages = !allOff
                        next.ghostDontSendTyping = !allOff
                        next.ghostHideOnline = !allOff
                        next.ghostDontReadStories = !allOff
                        withAnimation(tg.config.springAnimation) {
                            tg.saveConfig(next)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(tg.config.ghostDontReadMessages ? "👻" : "👁")
                            Text(tg.config.ghostDontReadMessages ? "Призрак" : "Видим")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            (tg.config.ghostDontReadMessages ? tg.config.accentColor : Color.gray)
                                .opacity(0.22),
                            in: Capsule()
                        )
                        .foregroundColor(tg.config.ghostDontReadMessages ? tg.config.accentColor : .white)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await tg.reloadChats() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(tg.config.accentColor)
                    }
                }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(ChatFilterTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(tg.config.springAnimation) {
                        filter = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            filter == tab ? tg.config.accentColor : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .foregroundColor(filter == tab ? .black : .white)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

private struct ChatRowView: View {
    @ObservedObject var tg: TelegramService
    let chat: Chat

    var body: some View {
        let avatarSize: CGFloat = tg.config.compactChatList ? 42 : 52
        let corner = avatarSize * CGFloat(tg.config.avatarRadiusRatio)

        HStack(spacing: 12) {
            ChatAvatarView(
                title: chat.title,
                fileId: chat.photo?.small.id,
                filePath: chat.photo.flatMap { tg.filePaths[$0.small.id] },
                accent: tg.config.accentColor,
                size: avatarSize,
                cornerRadius: corner
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(chat.title.isEmpty ? "Чат" : chat.title)
                        .font(.system(size: tg.config.compactChatList ? 15 : 16, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    if let last = chat.lastMessage {
                        Text(formatShortTime(last.date))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                HStack(alignment: .center) {
                    if let last = chat.lastMessage {
                        Text(tg.extractText(last.content))
                            .font(.system(size: tg.config.compactChatList ? 13 : 14))
                            .foregroundColor(.secondary)
                            .lineLimit(tg.config.compactChatList ? 1 : 2)
                    } else {
                        Text("Нет сообщений")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if chat.unreadCount > 0 {
                        Text("\(chat.unreadCount)")
                            .font(.caption2.bold())
                            .foregroundColor(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(tg.config.accentColor, in: Capsule())
                    }
                }
            }
        }
        .padding(.vertical, tg.config.compactChatList ? 2 : 5)
    }

    private func formatShortTime(_ ts: Int) -> String {
        let d = Foundation.Date(timeIntervalSince1970: TimeInterval(ts))
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "dd.MM"
        return f.string(from: d)
    }
}

struct ChatAvatarView: View {
    let title: String
    let fileId: Int?
    let filePath: String?
    let accent: Color
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let filePath, let img = UIImage(contentsOfFile: filePath) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [accent.opacity(0.8), accent.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Text(String(title.prefix(1)).uppercased())
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
