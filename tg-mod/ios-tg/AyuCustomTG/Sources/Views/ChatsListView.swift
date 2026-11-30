import SwiftUI
import TDLibKit
import UIKit

private enum ChatFilterSelection: Hashable {
    case all
    case unread
    case folder(Int)
}

struct ChatsListView: View {
    @ObservedObject var tg: TelegramService
    @State private var searchText = ""
    @State private var selection: ChatFilterSelection = .all
    @Namespace private var folderAnim

    private var baseList: ChatList {
        if case .folder(let fid) = selection {
            return .chatListFolder(ChatListFolder(chatFolderId: fid))
        }
        return .chatListMain
    }

    private var filteredChats: [Chat] {
        tg.sortedChats(in: baseList).filter { chat in
            if selection == .unread && chat.unreadCount == 0 && !chat.isMarkedAsUnread {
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
                    folderTabsBar

                    if filteredChats.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 42, weight: .light))
                                .foregroundColor(tg.config.accentColor.opacity(0.85))
                            Text("Нет чатов")
                                .font(.headline)
                            Text("Потяните вниз для синхронизации")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    } else {
                        List {
                            ForEach(filteredChats) { chat in
                                NavigationLink(value: chat.id) {
                                    TelegramChatRow(tg: tg, chat: chat, list: baseList)
                                }
                                .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(Color.white.opacity(0.07))
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        Task { await tg.markChatReadNow(chat.id) }
                                    } label: {
                                        Label("Прочитать", systemImage: "checkmark.message")
                                    }
                                    .tint(tg.config.accentColor)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button {
                                        Task { await tg.toggleChatMute(chat.id) }
                                    } label: {
                                        Label(
                                            tg.isChatMuted(chat) ? "Вкл. звук" : "Без звука",
                                            systemImage: tg.isChatMuted(chat) ? "bell.fill" : "bell.slash.fill"
                                        )
                                    }
                                    .tint(.orange)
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
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск")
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

    private var folderTabsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                folderChip("Все", sel: .all)
                ForEach(tg.chatFolders) { folder in
                    folderChip(folder.name.text.text, sel: .folder(folder.id))
                }
                folderChip("Непрочитанные", sel: .unread)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func folderChip(_ title: String, sel: ChatFilterSelection) -> some View {
        let active = selection == sel
        return Button {
            withAnimation(tg.config.springAnimation) {
                selection = sel
            }
        } label: {
            VStack(spacing: 7) {
                Text(title)
                    .font(.subheadline.weight(active ? .semibold : .regular))
                    .foregroundColor(active ? tg.config.accentColor : .secondary)

                ZStack {
                    Color.clear.frame(height: 2.5)
                    if active {
                        Capsule()
                            .fill(tg.config.accentColor)
                            .frame(height: 2.5)
                            .matchedGeometryEffect(id: "folder_underline", in: folderAnim)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct TelegramChatRow: View {
    @ObservedObject var tg: TelegramService
    let chat: Chat
    let list: ChatList

    private var isChannel: Bool {
        if case .chatTypeSupergroup(let s) = chat.type { return s.isChannel }
        return false
    }

    private var isGroup: Bool {
        switch chat.type {
        case .chatTypeBasicGroup: return true
        case .chatTypeSupergroup(let s): return !s.isChannel
        default: return false
        }
    }

    var body: some View {
        let avatarSize: CGFloat = tg.config.compactChatList ? 46 : 56
        let corner = avatarSize * CGFloat(tg.config.avatarRadiusRatio)
        let muted = tg.isChatMuted(chat)
        let online = tg.isChatOnline(chat)
        let pinned = tg.isChatPinned(chat, list: list)

        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                ChatAvatarView(
                    title: chat.title,
                    fileId: chat.photo?.small.id,
                    filePath: chat.photo.flatMap { tg.filePaths[$0.small.id] },
                    accent: tg.config.accentColor,
                    size: avatarSize,
                    cornerRadius: corner
                )
                if online {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().stroke(tg.config.bgTopColor, lineWidth: 2))
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if isChannel {
                        Image(systemName: "megaphone.fill")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    } else if isGroup {
                        Image(systemName: "person.2.fill")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    Text(chat.title.isEmpty ? "Чат" : chat.title)
                        .font(.system(size: tg.config.compactChatList ? 15.5 : 16.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)

                    if muted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if let last = chat.lastMessage {
                        if last.isOutgoing {
                            let isRead = chat.lastReadOutboxMessageId >= last.id
                            Image(systemName: isRead ? "checkmark.circle.fill" : "checkmark")
                                .font(.caption2)
                                .foregroundColor(tg.config.accentColor)
                        }
                        Text(formatShortTime(last.date))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                HStack(alignment: .center, spacing: 8) {
                    if let last = chat.lastMessage {
                        let prefix: String = isGroup && !last.isOutgoing
                            ? "\(tg.resolveSenderName(last.senderId)): "
                            : (last.isOutgoing ? "Вы: " : "")
                        Text(prefix + tg.extractChatListPreview(last.content))
                            .font(.system(size: tg.config.compactChatList ? 13.5 : 14.5))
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
                            .font(.caption.bold())
                            .foregroundColor(muted ? .white : .black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                muted ? Color.gray.opacity(0.45) : tg.config.accentColor,
                                in: Capsule()
                            )
                    } else if pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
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
                        colors: [accent.opacity(0.85), accent.opacity(0.4)],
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
