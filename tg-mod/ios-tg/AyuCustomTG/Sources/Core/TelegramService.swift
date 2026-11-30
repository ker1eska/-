import AVFoundation
import Foundation
import SwiftUI
import TDLibKit
import UIKit

enum ChatWriteState: Equatable {
    case canWrite
    case channelReadOnly(isMuted: Bool, needsJoin: Bool)
    case restricted(reason: String, canJoin: Bool)
}

struct DisplayReaction: Identifiable, Hashable {
    var id: String { emoji }
    let emoji: String
    let count: Int
    let isChosen: Bool
}

struct DisplayMessage: Identifiable, Hashable {
    let id: Int64
    let chatId: Int64
    let senderName: String
    let isOutgoing: Bool
    let isChannelPost: Bool
    let date: Int
    let editDate: Int
    let text: String
    let mediaKind: String
    let stickerFormat: String
    let stickerEmoji: String
    let fileId: Int?
    let localPath: String?
    let thumbPath: String?
    let rescuedPath: String?
    let mediaDuration: Int
    let fileName: String
    let viewCount: Int
    let replyToSender: String?
    let replyToText: String?
    let reactions: [DisplayReaction]
    let isDeleted: Bool
    let wasTtl: Bool
    let edits: [EditSnapshotModel]
}

@MainActor
final class TelegramService: ObservableObject {
    @Published var config: AyuModConfigModel
    @Published var apiIdText: String
    @Published var apiHashText: String
    @Published var needsApiSetup: Bool

    @Published var authState: AuthorizationState?
    @Published var isAuthorized = false
    @Published var authError: String?
    @Published var authLoading = false

    @Published var me: User?
    @Published var userFullInfos: [Int64: UserFullInfo] = [:]
    @Published var chats: [Int64: Chat] = [:]
    @Published var users: [Int64: User] = [:]
    @Published var supergroups: [Int64: Supergroup] = [:]
    @Published var basicGroups: [Int64: BasicGroup] = [:]
    @Published var chatFolders: [ChatFolderInfo] = []
    @Published var chatMessages: [Int64: [Int64: Message]] = [:]
    @Published var filePaths: [Int: String] = [:]

    @Published var realGifts: [ReceivedGift] = []
    @Published var availableGifts: [AvailableGift] = []
    @Published var resaleGifts: [GiftForResale] = []
    @Published var isLoadingMarket = false
    @Published var marketError: String?

    @Published var rescuedArchive: [ArchivedMessageModel] = []
    @Published var activeChatId: Int64?

    let archiveEngine = TgArchiveEngine()
    private let manager = TDLibClientManager()
    private var client: TDLibClient?

    private var fileIdToMessage: [Int: (Int64, Int64)] = [:]
    private var requestedDownloads: Set<Int> = []
    private var requestedUsers: Set<Int64> = []
    private var requestedSupergroups: Set<Int64> = []
    private var requestedBasicGroups: Set<Int64> = []
    private var lastTypingSent: [Int64: Foundation.Date] = [:]

    private enum Keys {
        static let apiId = "ayutg_api_id"
        static let apiHash = "ayutg_api_hash"
    }

    init() {
        var loaded = archiveEngine.loadConfig()
        if !UserDefaults.standard.bool(forKey: "tg_ios_std_theme_v1") {
            loaded.applyPreset(ThemePreset.all[0])
            loaded.bubbleRadius = 17.0
            loaded.avatarRadiusRatio = 0.5
            loaded.bubbleGlassOpacity = 1.0
            loaded.compactChatList = false
            loaded.tabBounce = false
            UserDefaults.standard.set(true, forKey: "tg_ios_std_theme_v1")
            archiveEngine.saveConfig(loaded)
        }
        self.config = loaded
        let savedId = UserDefaults.standard.integer(forKey: Keys.apiId)
        let savedHash = UserDefaults.standard.string(forKey: Keys.apiHash) ?? ""
        self.apiIdText = savedId > 0 ? String(savedId) : ""
        self.apiHashText = savedHash
        self.needsApiSetup = !(savedId > 0 && !savedHash.isEmpty)
        self.rescuedArchive = archiveEngine.allRescued()

        if !needsApiSetup {
            startClient()
        }
    }

    func saveConfig(_ next: AyuModConfigModel) {
        let prevHideOnline = config.ghostHideOnline
        config = next
        archiveEngine.saveConfig(next)
        if prevHideOnline != next.ghostHideOnline, isAuthorized {
            syncOnlineOption()
        }
    }

    func verifyGamePin(_ pin: String) -> Bool {
        archiveEngine.verifyGamePin(pin)
    }

    func updateGamePin(_ newPin: String) -> Bool {
        let ok = archiveEngine.setGamePin(newPin)
        if ok {
            config.gamePin = newPin.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ok
    }

    func saveApiCredentials(apiIdStr: String, apiHash: String) {
        let trimmedHash = apiHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsedId = Int(apiIdStr.trimmingCharacters(in: .whitespacesAndNewlines)),
              parsedId > 0,
              trimmedHash.count >= 16 else {
            authError = "Введите корректный api_id (число) и api_hash с my.telegram.org"
            return
        }
        UserDefaults.standard.set(parsedId, forKey: Keys.apiId)
        UserDefaults.standard.set(trimmedHash, forKey: Keys.apiHash)
        self.apiIdText = String(parsedId)
        self.apiHashText = trimmedHash
        self.needsApiSetup = false
        self.authError = nil
        startClient()
    }

    func resetApiCredentials() {
        UserDefaults.standard.removeObject(forKey: Keys.apiId)
        UserDefaults.standard.removeObject(forKey: Keys.apiHash)
        needsApiSetup = true
        isAuthorized = false
        authState = nil
    }

    private func startClient() {
        guard client == nil else { return }
        let created = manager.createClient { [weak self] data, client in
            guard let self else { return }
            guard let update = try? client.decoder.decode(Update.self, from: data) else { return }
            Task { @MainActor [weak self] in
                self?.handleUpdate(update)
            }
        }
        self.client = created
    }

    private func handleUpdate(_ update: Update) {
        switch update {
        case .updateAuthorizationState(let u):
            authState = u.authorizationState
            authLoading = false
            switch u.authorizationState {
            case .authorizationStateWaitTdlibParameters:
                Task { await sendTdlibParameters() }
            case .authorizationStateReady:
                isAuthorized = true
                authError = nil
                syncOnlineOption()
                Task { await loadInitialData() }
            case .authorizationStateClosed:
                isAuthorized = false
                client = nil
            case .authorizationStateLoggingOut:
                isAuthorized = false
            default:
                break
            }

        case .updateChatFolders(let u):
            chatFolders = u.chatFolders

        case .updateNewChat(let u):
            chats[u.chat.id] = u.chat
            prefetchChatEntities(u.chat)

        case .updateChatTitle(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, title: u.title)
            }

        case .updateChatPhoto(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, photo: u.photo)
                if let chat = chats[u.chatId] { prefetchChatEntities(chat) }
            }

        case .updateChatPermissions(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, permissions: u.permissions)
            }

        case .updateChatNotificationSettings(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, notificationSettings: u.notificationSettings)
            }

        case .updateChatLastMessage(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, lastMessage: u.lastMessage, positions: u.positions)
            }
            if let msg = u.lastMessage {
                ingestMessage(msg)
            }

        case .updateChatPosition(let u):
            if let old = chats[u.chatId] {
                var pos = old.positions.filter { $0.list != u.position.list }
                if u.position.order.rawValue != 0 {
                    pos.append(u.position)
                }
                chats[u.chatId] = rebuildChat(old, positions: pos)
            }

        case .updateChatReadInbox(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(
                    old,
                    lastReadInboxMessageId: u.lastReadInboxMessageId,
                    unreadCount: u.unreadCount
                )
            }

        case .updateUser(let u):
            users[u.user.id] = u.user
            if u.user.id == me?.id { me = u.user }

        case .updateUserFullInfo(let u):
            userFullInfos[u.userId] = u.userFullInfo

        case .updateUserStatus(let u):
            if let old = users[u.userId] {
                users[u.userId] = rebuildUser(old, status: u.status)
            }

        case .updateSupergroup(let u):
            supergroups[u.supergroup.id] = u.supergroup

        case .updateBasicGroup(let u):
            basicGroups[u.basicGroup.id] = u.basicGroup

        case .updateNewMessage(let u):
            ingestMessage(u.message)

        case .updateMessageContent(let u):
            let newText = extractText(u.newContent)
            archiveEngine.recordEdit(
                chatId: u.chatId,
                messageId: u.messageId,
                editDate: Int64(Foundation.Date().timeIntervalSince1970),
                newText: newText
            )
            if var map = chatMessages[u.chatId], let old = map[u.messageId] {
                map[u.messageId] = rebuildMessage(old, content: u.newContent)
                chatMessages[u.chatId] = map
            }
            refreshRescuedArchive()

        case .updateMessageEdited(let u):
            if var map = chatMessages[u.chatId], let old = map[u.messageId] {
                map[u.messageId] = rebuildMessage(old, editDate: u.editDate)
                chatMessages[u.chatId] = map
            }

        case .updateDeleteMessages(let u):
            if !u.fromCache {
                archiveEngine.markDeleted(
                    chatId: u.chatId,
                    messageIds: u.messageIds,
                    deletedAt: Int64(Foundation.Date().timeIntervalSince1970)
                )
                if !config.antiDelete {
                    var map = chatMessages[u.chatId] ?? [:]
                    for id in u.messageIds { map.removeValue(forKey: id) }
                    chatMessages[u.chatId] = map
                }
                refreshRescuedArchive()
            }

        case .updateFile(let u):
            let f = u.file
            if f.local.isDownloadingCompleted && !f.local.path.isEmpty {
                filePaths[f.id] = f.local.path
                if let (cid, mid) = fileIdToMessage[f.id], config.saveTtlMedia {
                    _ = archiveEngine.rescueMediaFile(chatId: cid, messageId: mid, srcPath: f.local.path)
                    refreshRescuedArchive()
                }
                syncEquippedGiftFileIfNeeded(fileId: f.id, localPath: f.local.path)
            }

        default:
            break
        }
    }

    private func sendTdlibParameters() async {
        guard let client else { return }
        guard let apiId = Int(apiIdText), !apiHashText.isEmpty else { return }
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dbDir = appSup.appendingPathComponent("TDLib/db", isDirectory: true)
        let filesDir = appSup.appendingPathComponent("TDLib/files", isDirectory: true)
        try? FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)

        do {
            _ = try await client.setTdlibParameters(
                apiHash: apiHashText,
                apiId: apiId,
                applicationVersion: "1.0",
                databaseDirectory: dbDir.path,
                databaseEncryptionKey: nil,
                deviceModel: UIDevice.current.model,
                filesDirectory: filesDir.path,
                systemLanguageCode: Locale.current.language.languageCode?.identifier ?? "en",
                systemVersion: UIDevice.current.systemVersion,
                useChatInfoDatabase: true,
                useFileDatabase: true,
                useMessageDatabase: true,
                useSecretChats: true,
                useTestDc: false
            )
        } catch {
            authError = tdErrorMessage(error)
        }
    }

    // MARK: - Auth

    func submitPhone(_ phone: String) async {
        guard let client else { return }
        authLoading = true
        authError = nil
        do {
            _ = try await client.setAuthenticationPhoneNumber(phoneNumber: phone, settings: nil)
        } catch {
            authError = tdErrorMessage(error)
            authLoading = false
        }
    }

    func requestQrLogin() async {
        guard let client else { return }
        authLoading = true
        authError = nil
        do {
            _ = try await client.requestQrCodeAuthentication(otherUserIds: nil)
        } catch {
            authError = tdErrorMessage(error)
            authLoading = false
        }
    }

    func submitCode(_ code: String) async {
        guard let client else { return }
        authLoading = true
        authError = nil
        do {
            _ = try await client.checkAuthenticationCode(code: code)
        } catch {
            authError = tdErrorMessage(error)
            authLoading = false
        }
    }

    func submitPassword(_ password: String) async {
        guard let client else { return }
        authLoading = true
        authError = nil
        do {
            _ = try await client.checkAuthenticationPassword(password: password)
        } catch {
            authError = tdErrorMessage(error)
            authLoading = false
        }
    }

    func registerAccount(firstName: String, lastName: String) async {
        guard let client else { return }
        authLoading = true
        authError = nil
        do {
            _ = try await client.registerUser(disableNotification: false, firstName: firstName, lastName: lastName)
        } catch {
            authError = tdErrorMessage(error)
            authLoading = false
        }
    }

    func logOut() async {
        guard let client else { return }
        _ = try? await client.logOut()
        chats.removeAll()
        chatMessages.removeAll()
        me = nil
    }

    // MARK: - Data & Chats

    func syncOnlineOption() {
        guard let client else { return }
        let online = !config.ghostHideOnline
        Task {
            _ = try? await client.setOption(
                name: "online",
                value: .optionValueBoolean(OptionValueBoolean(value: online))
            )
        }
    }

    func loadInitialData() async {
        guard let client else { return }
        if let user = try? await client.getMe() {
            self.me = user
            self.users[user.id] = user
            if let small = user.profilePhoto?.small {
                ensureFileDownloaded(small)
            }
            if let full = try? await client.getUserFullInfo(userId: user.id) {
                self.userFullInfos[user.id] = full
            }
            await loadMyGifts(userId: user.id)
        }
        await reloadChats()
        await ensureEquippedGiftStickersCached()
    }

    func reloadChats() async {
        guard let client else { return }
        // TDLib requires loadChats to actually populate chats from server/DB
        _ = try? await client.loadChats(chatList: .chatListMain, limit: 100)
        if let res = try? await client.getChats(chatList: .chatListMain, limit: 100) {
            for cid in res.chatIds {
                if chats[cid] == nil, let chat = try? await client.getChat(chatId: cid) {
                    chats[cid] = chat
                    prefetchChatEntities(chat)
                }
            }
        }
    }

    func sortedChats(in list: ChatList = .chatListMain) -> [Chat] {
        chats.values
            .filter { chat in
                chat.positions.contains { $0.list == list && $0.order.rawValue > 0 }
            }
            .sorted { lhs, rhs in
                let lo = lhs.positions.first(where: { $0.list == list })?.order.rawValue ?? 0
                let ro = rhs.positions.first(where: { $0.list == list })?.order.rawValue ?? 0
                if lo != ro { return lo > ro }
                return lhs.id > rhs.id
            }
    }

    func isChatMuted(_ chat: Chat) -> Bool {
        chat.notificationSettings.muteFor > 0
    }

    func isChatPinned(_ chat: Chat, list: ChatList = .chatListMain) -> Bool {
        chat.positions.first(where: { $0.list == list })?.isPinned ?? false
    }

    func isChatOnline(_ chat: Chat) -> Bool {
        if case .chatTypePrivate(let p) = chat.type, let u = users[p.userId] {
            if case .userStatusOnline = u.status { return true }
        }
        return false
    }

    func chatSubtitle(_ chat: Chat) -> String {
        switch chat.type {
        case .chatTypePrivate(let p):
            if let u = users[p.userId] {
                if case .userTypeBot = u.type { return "бот" }
                switch u.status {
                case .userStatusOnline: return "в сети"
                case .userStatusOffline(let off):
                    let d = Foundation.Date(timeIntervalSince1970: TimeInterval(off.wasOnline))
                    let f = DateFormatter()
                    f.dateFormat = Calendar.current.isDateInToday(d) ? "'был(а) в' HH:mm" : "'был(а)' dd.MM"
                    return f.string(from: d)
                case .userStatusRecently: return "был(а) недавно"
                case .userStatusLastWeek: return "был(а) на этой неделе"
                case .userStatusLastMonth: return "был(а) в этом месяце"
                default: return "был(а) давно"
                }
            }
            return "Telegram"
        case .chatTypeBasicGroup(let b):
            if let bg = basicGroups[b.basicGroupId] {
                return "\(bg.memberCount) участников"
            }
            return "группа"
        case .chatTypeSupergroup(let s):
            if let sg = supergroups[s.supergroupId] {
                return sg.isChannel ? "\(sg.memberCount) подписчиков" : "\(sg.memberCount) участников"
            }
            return s.isChannel ? "канал" : "группа"
        case .chatTypeSecret:
            return "секретный чат"
        }
    }

    func chatWriteState(for chatId: Int64) -> ChatWriteState {
        guard let chat = chats[chatId] else { return .canWrite }
        let muted = isChatMuted(chat)

        switch chat.type {
        case .chatTypePrivate, .chatTypeSecret:
            return .canWrite

        case .chatTypeBasicGroup(let b):
            if let bg = basicGroups[b.basicGroupId] {
                switch bg.status {
                case .chatMemberStatusCreator, .chatMemberStatusAdministrator:
                    return .canWrite
                case .chatMemberStatusLeft:
                    return .restricted(reason: "Вы вышли из группы", canJoin: true)
                case .chatMemberStatusBanned:
                    return .restricted(reason: "Вы заблокированы в группе", canJoin: false)
                case .chatMemberStatusRestricted(let r):
                    if !r.permissions.canSendBasicMessages {
                        return .restricted(reason: "Отправка сообщений ограничена", canJoin: false)
                    }
                    return .canWrite
                case .chatMemberStatusMember:
                    return chat.permissions.canSendBasicMessages
                        ? .canWrite
                        : .restricted(reason: "Отправка сообщений отключена", canJoin: false)
                }
            }
            return chat.permissions.canSendBasicMessages
                ? .canWrite
                : .restricted(reason: "Отправка сообщений отключена", canJoin: false)

        case .chatTypeSupergroup(let s):
            if let sg = supergroups[s.supergroupId] {
                if sg.isChannel {
                    switch sg.status {
                    case .chatMemberStatusCreator:
                        return .canWrite
                    case .chatMemberStatusAdministrator(let adm):
                        return adm.rights.canPostMessages
                            ? .canWrite
                            : .channelReadOnly(isMuted: muted, needsJoin: false)
                    case .chatMemberStatusLeft:
                        return .channelReadOnly(isMuted: muted, needsJoin: true)
                    default:
                        return .channelReadOnly(isMuted: muted, needsJoin: false)
                    }
                } else {
                    switch sg.status {
                    case .chatMemberStatusCreator, .chatMemberStatusAdministrator:
                        return .canWrite
                    case .chatMemberStatusLeft:
                        return .restricted(reason: "Вы не участник группы", canJoin: true)
                    case .chatMemberStatusBanned:
                        return .restricted(reason: "Вы заблокированы", canJoin: false)
                    case .chatMemberStatusRestricted(let r):
                        return r.permissions.canSendBasicMessages
                            ? .canWrite
                            : .restricted(reason: "Вы ограничены в отправке сообщений", canJoin: false)
                    case .chatMemberStatusMember:
                        return chat.permissions.canSendBasicMessages
                            ? .canWrite
                            : .restricted(reason: "Отправка сообщений отключена администратором", canJoin: false)
                    }
                }
            } else if s.isChannel {
                return .channelReadOnly(isMuted: muted, needsJoin: false)
            }
            return chat.permissions.canSendBasicMessages
                ? .canWrite
                : .restricted(reason: "Отправка сообщений отключена", canJoin: false)
        }
    }

    func toggleChatMute(_ chatId: Int64) async {
        guard let client, let chat = chats[chatId] else { return }
        let cur = chat.notificationSettings
        let nextMute = cur.muteFor > 0 ? 0 : 2_000_000_000
        let updated = ChatNotificationSettings(
            disableMentionNotifications: cur.disableMentionNotifications,
            disablePinnedMessageNotifications: cur.disablePinnedMessageNotifications,
            muteFor: nextMute,
            muteStories: cur.muteStories,
            showPreview: cur.showPreview,
            showStoryPoster: cur.showStoryPoster,
            soundId: cur.soundId,
            storySoundId: cur.storySoundId,
            useDefaultDisableMentionNotifications: cur.useDefaultDisableMentionNotifications,
            useDefaultDisablePinnedMessageNotifications: cur.useDefaultDisablePinnedMessageNotifications,
            useDefaultMuteFor: false,
            useDefaultMuteStories: cur.useDefaultMuteStories,
            useDefaultShowPreview: cur.useDefaultShowPreview,
            useDefaultShowStoryPoster: cur.useDefaultShowStoryPoster,
            useDefaultSound: cur.useDefaultSound,
            useDefaultStorySound: cur.useDefaultStorySound
        )
        _ = try? await client.setChatNotificationSettings(chatId: chatId, notificationSettings: updated)
    }

    func joinChat(_ chatId: Int64) async {
        guard let client else { return }
        _ = try? await client.joinChat(chatId: chatId)
        if let chat = chats[chatId] {
            prefetchChatEntities(chat)
        }
    }

    func openChatRoom(_ chatId: Int64) async {
        guard let client else { return }
        activeChatId = chatId
        if let chat = chats[chatId] {
            prefetchChatEntities(chat)
        } else if let fetched = try? await client.getChat(chatId: chatId) {
            chats[chatId] = fetched
            prefetchChatEntities(fetched)
        }

        _ = try? await client.openChat(chatId: chatId)

        if let history = try? await client.getChatHistory(
            chatId: chatId,
            fromMessageId: 0,
            limit: 50,
            offset: 0,
            onlyLocal: false
        ) {
            let msgs: [Message] = history.messages ?? []
            for msg in msgs {
                ingestMessage(msg)
            }
            if !config.ghostDontReadMessages {
                let ids: [Int64] = msgs.map { $0.id }
                if !ids.isEmpty {
                    _ = try? await client.viewMessages(chatId: chatId, forceRead: true, messageIds: ids, source: nil)
                }
            }
        }
    }

    func loadOlderHistory(_ chatId: Int64) async {
        guard let client else { return }
        let oldest = chatMessages[chatId]?.values.min(by: { $0.id < $1.id })?.id ?? 0
        guard oldest > 0 else { return }
        if let history = try? await client.getChatHistory(
            chatId: chatId,
            fromMessageId: oldest,
            limit: 40,
            offset: 0,
            onlyLocal: false
        ) {
            let msgs: [Message] = history.messages ?? []
            for msg in msgs {
                ingestMessage(msg)
            }
        }
    }

    func closeChatRoom(_ chatId: Int64) {
        if activeChatId == chatId { activeChatId = nil }
        guard let client else { return }
        Task {
            _ = try? await client.closeChat(chatId: chatId)
        }
    }

    func markChatReadNow(_ chatId: Int64) async {
        guard let client else { return }
        let ids = (chatMessages[chatId]?.values.map(\.id)) ?? []
        guard !ids.isEmpty else { return }
        _ = try? await client.viewMessages(chatId: chatId, forceRead: true, messageIds: ids, source: nil)
    }

    func notifyTypingIfAllowed(_ chatId: Int64) {
        guard !config.ghostDontSendTyping, let client else { return }
        guard case .canWrite = chatWriteState(for: chatId) else { return }
        let now = Foundation.Date()
        if let prev = lastTypingSent[chatId], now.timeIntervalSince(prev) < 4.0 { return }
        lastTypingSent[chatId] = now
        Task {
            _ = try? await client.sendChatAction(
                action: .chatActionTyping,
                businessConnectionId: nil,
                chatId: chatId,
                topicId: nil
            )
        }
    }

    func sendTextMessage(chatId: Int64, text: String, replyToId: Int64? = nil) async {
        guard let client else { return }
        guard case .canWrite = chatWriteState(for: chatId) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if config.ghostReadOnReply {
            await markChatReadNow(chatId)
        }

        let reply: InputMessageReplyTo? = replyToId.map {
            .inputMessageReplyToMessage(
                InputMessageReplyToMessage(checklistTaskId: 0, messageId: $0, pollOptionId: "", quote: nil)
            )
        }
        let content = InputMessageContent.inputMessageText(
            InputMessageText(
                clearDraft: true,
                linkPreviewOptions: nil,
                text: FormattedText(entities: [], text: trimmed)
            )
        )
        if let sent = try? await client.sendMessage(
            chatId: chatId,
            inputMessageContent: content,
            options: nil,
            replyMarkup: nil,
            replyTo: reply,
            topicId: nil
        ) {
            ingestMessage(sent)
        }
    }

    func editMessage(chatId: Int64, messageId: Int64, newText: String) async {
        guard let client else { return }
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let content = InputMessageContent.inputMessageText(
            InputMessageText(
                clearDraft: false,
                linkPreviewOptions: nil,
                text: FormattedText(entities: [], text: trimmed)
            )
        )
        _ = try? await client.editMessageText(
            chatId: chatId,
            inputMessageContent: content,
            messageId: messageId,
            replyMarkup: nil
        )
    }

    func toggleReaction(chatId: Int64, messageId: Int64, emoji: String, alreadyChosen: Bool) async {
        guard let client else { return }
        let rt = ReactionType.reactionTypeEmoji(ReactionTypeEmoji(emoji: emoji))
        if alreadyChosen {
            _ = try? await client.removeMessageReaction(chatId: chatId, messageId: messageId, reactionType: rt)
        } else {
            _ = try? await client.addMessageReaction(
                chatId: chatId,
                isBig: false,
                messageId: messageId,
                reactionType: rt,
                updateRecentReactions: true
            )
        }
    }

    func sendPhotoFile(chatId: Int64, path: String, width: Int, height: Int, caption: String = "") async {
        guard let client else { return }
        guard case .canWrite = chatWriteState(for: chatId) else { return }
        let cap = caption.isEmpty ? nil : FormattedText(entities: [], text: caption)
        let inputPhoto = InputPhoto(
            addedStickerFileIds: [],
            height: height,
            photo: .inputFileLocal(InputFileLocal(path: path)),
            thumbnail: nil,
            video: nil,
            width: width
        )
        let content = InputMessageContent.inputMessagePhoto(
            InputMessagePhoto(
                caption: cap,
                hasSpoiler: false,
                photo: inputPhoto,
                selfDestructType: nil,
                showCaptionAboveMedia: false
            )
        )
        if let sent = try? await client.sendMessage(
            chatId: chatId,
            inputMessageContent: content,
            options: nil,
            replyMarkup: nil,
            replyTo: nil,
            topicId: nil
        ) {
            ingestMessage(sent)
        }
    }

    func sendVideoFile(chatId: Int64, path: String, width: Int, height: Int, duration: Int, caption: String = "") async {
        guard let client else { return }
        guard case .canWrite = chatWriteState(for: chatId) else { return }
        let cap = caption.isEmpty ? nil : FormattedText(entities: [], text: caption)
        let inputVideo = InputVideo(
            addedStickerFileIds: [],
            cover: nil,
            duration: duration,
            height: height,
            startTimestamp: 0,
            supportsStreaming: true,
            thumbnail: nil,
            video: .inputFileLocal(InputFileLocal(path: path)),
            width: width
        )
        let content = InputMessageContent.inputMessageVideo(
            InputMessageVideo(
                caption: cap,
                hasSpoiler: false,
                selfDestructType: nil,
                showCaptionAboveMedia: false,
                video: inputVideo
            )
        )
        if let sent = try? await client.sendMessage(
            chatId: chatId,
            inputMessageContent: content,
            options: nil,
            replyMarkup: nil,
            replyTo: nil,
            topicId: nil
        ) {
            ingestMessage(sent)
        }
    }

    func deleteMessage(chatId: Int64, messageId: Int64, forAll: Bool) async {
        guard let client else { return }
        _ = try? await client.deleteMessages(chatId: chatId, messageIds: [messageId], revoke: forAll)
    }

    func ensureFileDownloaded(_ file: File, messageContext: (Int64, Int64)? = nil) {
        if let ctx = messageContext {
            fileIdToMessage[file.id] = ctx
        }
        if file.local.isDownloadingCompleted && !file.local.path.isEmpty {
            filePaths[file.id] = file.local.path
            if let (cid, mid) = messageContext, config.saveTtlMedia {
                _ = archiveEngine.rescueMediaFile(chatId: cid, messageId: mid, srcPath: file.local.path)
            }
            syncEquippedGiftFileIfNeeded(fileId: file.id, localPath: file.local.path)
            return
        }
        guard !requestedDownloads.contains(file.id), let client else { return }
        requestedDownloads.insert(file.id)
        Task {
            if let updated = try? await client.downloadFile(
                fileId: file.id,
                limit: 0,
                offset: 0,
                priority: 16,
                synchronous: false
            ), updated.local.isDownloadingCompleted, !updated.local.path.isEmpty {
                filePaths[updated.id] = updated.local.path
                syncEquippedGiftFileIfNeeded(fileId: updated.id, localPath: updated.local.path)
            }
        }
    }

    // MARK: - Real Telegram NFT Gifts & StarGifts

    func loadMyGifts(userId: Int64) async {
        guard let client else { return }
        if let gifts = try? await client.getReceivedGifts(
            businessConnectionId: nil,
            collectionId: nil,
            excludeHosted: false,
            excludeNonUpgradable: false,
            excludeSaved: false,
            excludeUnlimited: false,
            excludeUnsaved: false,
            excludeUpgradable: false,
            excludeUpgraded: false,
            excludeWithoutColors: false,
            limit: 40,
            offset: "",
            ownerId: .messageSenderUser(MessageSenderUser(userId: userId)),
            sortByPrice: false
        ) {
            self.realGifts = gifts.gifts
            for rg in gifts.gifts {
                switch rg.gift {
                case .sentGiftRegular(let reg):
                    ensureFileDownloaded(reg.gift.sticker.sticker)
                    if let thumb = reg.gift.sticker.thumbnail { ensureFileDownloaded(thumb.file) }
                case .sentGiftUpgraded(let upg):
                    ensureFileDownloaded(upg.gift.model.sticker.sticker)
                    ensureFileDownloaded(upg.gift.symbol.sticker.sticker)
                }
            }
        }
    }

    func loadLiveNftMarket() async {
        guard let client else { return }
        isLoadingMarket = true
        marketError = nil
        defer { isLoadingMarket = false }

        do {
            let avail = try await client.getAvailableGifts()
            self.availableGifts = avail.gifts
            for ag in avail.gifts {
                ensureFileDownloaded(ag.gift.sticker.sticker)
                if let th = ag.gift.sticker.thumbnail { ensureFileDownloaded(th.file) }
            }

            // Fetch real NFT UpgradedGifts from Telegram resale market across top collectible collections
            var collected: [GiftForResale] = []
            let upgradeable = avail.gifts.filter { $0.resaleCount > 0 }.prefix(6)
            for ag in upgradeable {
                if let res = try? await client.searchGiftsForResale(
                    attributes: nil,
                    forCrafting: false,
                    forFragment: false,
                    forGrams: false,
                    forStars: false,
                    giftId: ag.gift.id,
                    limit: 10,
                    offset: "",
                    order: nil
                ) {
                    collected.append(contentsOf: res.gifts)
                }
            }
            self.resaleGifts = collected
            for item in collected {
                ensureFileDownloaded(item.gift.model.sticker.sticker)
                if let th = item.gift.model.sticker.thumbnail { ensureFileDownloaded(th.file) }
                ensureFileDownloaded(item.gift.symbol.sticker.sticker)
            }
        } catch {
            marketError = tdErrorMessage(error)
        }
    }

    func lookupAndEquipNft(slugOrUrl: String) async -> String? {
        guard let client else { return "TDLib не подключён" }
        var slug = slugOrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = slug.range(of: "t.me/nft/", options: .caseInsensitive) {
            slug = String(slug[range.upperBound...])
        }
        if let qIdx = slug.firstIndex(of: "?") {
            slug = String(slug[..<qIdx])
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !slug.isEmpty else { return "Введите имя NFT (например PlushPepe-1)" }

        do {
            let upg = try await client.getUpgradedGift(name: slug)
            await equipUpgradedGift(upg)
            return nil
        } catch {
            return tdErrorMessage(error)
        }
    }

    func equipUpgradedGift(_ upg: UpgradedGift) async {
        let modelSticker = upg.model.sticker
        let symSticker = upg.symbol.sticker
        ensureFileDownloaded(modelSticker.sticker)
        ensureFileDownloaded(symSticker.sticker)

        let modelPath = await resolveAndCopyGiftSticker(modelSticker, key: "nft_\(upg.name)_model")
        let symPath = await resolveAndCopyGiftSticker(symSticker, key: "nft_\(upg.name)_sym")

        let item = VisualNftGiftModel(
            id: "nft_\(upg.name)_\(UUID().uuidString.prefix(5))",
            slug: upg.name,
            title: upg.title,
            symbol: symSticker.emoji.isEmpty ? "🎁" : symSticker.emoji,
            number: UInt32(max(1, upg.number)),
            totalSupply: UInt32(max(1, upg.totalUpgradedCount)),
            modelName: upg.model.name,
            backdropName: upg.backdrop.name,
            symbolName: upg.symbol.name,
            rarityPermille: 10,
            centerHex: String(format: "#%06X", upg.backdrop.colors.centerColor & 0xFFFFFF),
            edgeHex: String(format: "#%06X", upg.backdrop.colors.edgeColor & 0xFFFFFF),
            accentHex: String(format: "#%06X", upg.backdrop.colors.symbolColor & 0xFFFFFF),
            textHex: String(format: "#%06X", upg.backdrop.colors.textColor & 0xFFFFFF),
            stickerFileId: Int32(modelSticker.sticker.id),
            stickerRemoteId: modelSticker.sticker.remote.id,
            stickerLocalPath: modelPath,
            stickerFormat: stickerFormatName(modelSticker.format),
            symbolFileId: Int32(symSticker.sticker.id),
            symbolLocalPath: symPath,
            pinned: true
        )

        var next = config
        next.visualGifts.insert(item, at: 0)
        saveConfig(next)
    }

    func equipRegularGift(_ gift: Gift, title: String) async {
        let st = gift.sticker
        ensureFileDownloaded(st.sticker)
        let localPath = await resolveAndCopyGiftSticker(st, key: "reg_\(gift.id.rawValue)")

        let center = gift.background?.centerColor ?? 0x1D4ED8
        let edge = gift.background?.edgeColor ?? 0x090D1A
        let text = gift.background?.textColor ?? 0xFFFFFF

        let item = VisualNftGiftModel(
            id: "gift_\(gift.id.rawValue)_\(UUID().uuidString.prefix(5))",
            slug: "",
            title: title.isEmpty ? "Telegram Gift" : title,
            symbol: st.emoji.isEmpty ? "🎁" : st.emoji,
            number: UInt32.random(in: 1...999),
            totalSupply: 10000,
            modelName: "Telegram StarGift",
            backdropName: "Official",
            symbolName: st.emoji,
            rarityPermille: 50,
            centerHex: String(format: "#%06X", center & 0xFFFFFF),
            edgeHex: String(format: "#%06X", edge & 0xFFFFFF),
            accentHex: String(format: "#%06X", text & 0xFFFFFF),
            textHex: String(format: "#%06X", text & 0xFFFFFF),
            stickerFileId: Int32(st.sticker.id),
            stickerRemoteId: st.sticker.remote.id,
            stickerLocalPath: localPath,
            stickerFormat: stickerFormatName(st.format),
            symbolFileId: 0,
            symbolLocalPath: "",
            pinned: true
        )

        var next = config
        next.visualGifts.insert(item, at: 0)
        saveConfig(next)
    }

    private func resolveAndCopyGiftSticker(_ sticker: Sticker, key: String) async -> String {
        let fmt = stickerFormatName(sticker.format)
        var srcPath = filePaths[sticker.sticker.id]
            ?? (sticker.sticker.local.isDownloadingCompleted ? sticker.sticker.local.path : nil)

        if srcPath == nil, let client {
            if let downloaded = try? await client.downloadFile(
                fileId: sticker.sticker.id,
                limit: 0,
                offset: 0,
                priority: 32,
                synchronous: true
            ), !downloaded.local.path.isEmpty {
                srcPath = downloaded.local.path
                filePaths[downloaded.id] = downloaded.local.path
            }
        }

        guard let srcPath, FileManager.default.fileExists(atPath: srcPath) else {
            return ""
        }
        return copyStickerToAppSupport(srcPath: srcPath, key: key, ext: fmt) ?? srcPath
    }

    private func copyStickerToAppSupport(srcPath: String, key: String, ext: String) -> String? {
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSup.appendingPathComponent("AyuModData/nft_stickers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeKey = key.replacingOccurrences(of: "/", with: "_")
        let dest = dir.appendingPathComponent("\(safeKey).\(ext)")
        if FileManager.default.fileExists(atPath: dest.path) {
            return dest.path
        }
        try? FileManager.default.copyItem(at: URL(fileURLWithPath: srcPath), to: dest)
        return FileManager.default.fileExists(atPath: dest.path) ? dest.path : nil
    }

    private func ensureEquippedGiftStickersCached() async {
        guard let client else { return }
        for gift in config.visualGifts {
            if !gift.stickerLocalPath.isEmpty && FileManager.default.fileExists(atPath: gift.stickerLocalPath) {
                continue
            }
            if !gift.stickerRemoteId.isEmpty,
               let file = try? await client.getRemoteFile(fileType: nil, remoteFileId: gift.stickerRemoteId) {
                ensureFileDownloaded(file)
            }
        }
    }

    private func syncEquippedGiftFileIfNeeded(fileId: Int, localPath: String) {
        var changed = false
        var next = config
        for i in next.visualGifts.indices {
            if next.visualGifts[i].stickerFileId == Int32(fileId) && next.visualGifts[i].stickerLocalPath != localPath {
                if let cached = copyStickerToAppSupport(
                    srcPath: localPath,
                    key: next.visualGifts[i].id,
                    ext: next.visualGifts[i].stickerFormat.isEmpty ? "tgs" : next.visualGifts[i].stickerFormat
                ) {
                    next.visualGifts[i].stickerLocalPath = cached
                    changed = true
                }
            }
            if next.visualGifts[i].symbolFileId == Int32(fileId) && next.visualGifts[i].symbolLocalPath != localPath {
                if let cached = copyStickerToAppSupport(
                    srcPath: localPath,
                    key: "\(next.visualGifts[i].id)_sym",
                    ext: "tgs"
                ) {
                    next.visualGifts[i].symbolLocalPath = cached
                    changed = true
                }
            }
        }
        if changed {
            saveConfig(next)
        }
    }

    // MARK: - Display Merging

    func displayMessages(for chatId: Int64) -> [DisplayMessage] {
        let liveMap = chatMessages[chatId] ?? [:]
        let archived = archiveEngine.chatArchive(chatId: chatId)
        var archivedMap: [Int64: ArchivedMessageModel] = [:]
        for a in archived { archivedMap[a.messageId] = a }

        var allIds = Set(liveMap.keys)
        if config.antiDelete {
            for a in archived where a.isDeleted {
                allIds.insert(a.messageId)
            }
        }

        var result: [DisplayMessage] = []
        result.reserveCapacity(allIds.count)

        for mid in allIds {
            let arch = archivedMap[mid]
            if let msg = liveMap[mid] {
                let sender = resolveSenderName(msg.senderId)
                let info = extractMediaFull(msg.content)
                if let file = info.file {
                    ensureFileDownloaded(file, messageContext: (chatId, msg.id))
                }
                if let thumb = info.thumbFile {
                    ensureFileDownloaded(thumb)
                }
                let localPath = info.file.flatMap { filePaths[$0.id] ?? ($0.local.isDownloadingCompleted ? $0.local.path : nil) }
                let thumbPath = info.thumbFile.flatMap { filePaths[$0.id] ?? ($0.local.isDownloadingCompleted ? $0.local.path : nil) }
                let wasTtl = msg.selfDestructType != nil || !msg.canBeSaved || (arch?.wasTtl ?? false)

                let (replySender, replyText) = resolveReplyPreview(msg.replyTo, in: chatId)
                let reactions = extractReactions(msg.interactionInfo)

                result.append(DisplayMessage(
                    id: msg.id,
                    chatId: chatId,
                    senderName: sender,
                    isOutgoing: msg.isOutgoing,
                    isChannelPost: msg.isChannelPost,
                    date: msg.date,
                    editDate: msg.editDate,
                    text: extractText(msg.content),
                    mediaKind: info.kind,
                    stickerFormat: info.stickerFormat,
                    stickerEmoji: info.stickerEmoji,
                    fileId: info.file?.id,
                    localPath: localPath,
                    thumbPath: thumbPath,
                    rescuedPath: arch?.savedMediaPath,
                    mediaDuration: info.duration,
                    fileName: info.fileName,
                    viewCount: msg.interactionInfo?.viewCount ?? 0,
                    replyToSender: replySender,
                    replyToText: replyText,
                    reactions: reactions,
                    isDeleted: arch?.isDeleted ?? false,
                    wasTtl: wasTtl,
                    edits: arch?.edits ?? []
                ))
            } else if let arch, arch.isDeleted {
                result.append(DisplayMessage(
                    id: arch.messageId,
                    chatId: arch.chatId,
                    senderName: arch.senderName,
                    isOutgoing: arch.isOutgoing,
                    isChannelPost: false,
                    date: Int(arch.timestamp),
                    editDate: 0,
                    text: arch.text,
                    mediaKind: arch.mediaKind,
                    stickerFormat: "tgs",
                    stickerEmoji: "",
                    fileId: nil,
                    localPath: arch.savedMediaPath,
                    thumbPath: nil,
                    rescuedPath: arch.savedMediaPath,
                    mediaDuration: 0,
                    fileName: "",
                    viewCount: 0,
                    replyToSender: nil,
                    replyToText: nil,
                    reactions: [],
                    isDeleted: true,
                    wasTtl: arch.wasTtl,
                    edits: arch.edits
                ))
            }
        }

        result.sort { $0.date != $1.date ? $0.date < $1.date : $0.id < $1.id }
        return result
    }

    func refreshRescuedArchive() {
        rescuedArchive = archiveEngine.allRescued()
    }

    // MARK: - Entity Prefetch & Parsing

    private func prefetchChatEntities(_ chat: Chat) {
        if let small = chat.photo?.small {
            ensureFileDownloaded(small)
        }
        switch chat.type {
        case .chatTypePrivate(let p):
            fetchUserIfNeeded(p.userId)
        case .chatTypeSecret(let s):
            fetchUserIfNeeded(s.userId)
        case .chatTypeSupergroup(let s):
            if supergroups[s.supergroupId] == nil && !requestedSupergroups.contains(s.supergroupId), let client {
                requestedSupergroups.insert(s.supergroupId)
                Task {
                    if let sg = try? await client.getSupergroup(supergroupId: s.supergroupId) {
                        self.supergroups[sg.id] = sg
                    }
                }
            }
        case .chatTypeBasicGroup(let b):
            if basicGroups[b.basicGroupId] == nil && !requestedBasicGroups.contains(b.basicGroupId), let client {
                requestedBasicGroups.insert(b.basicGroupId)
                Task {
                    if let bg = try? await client.getBasicGroup(basicGroupId: b.basicGroupId) {
                        self.basicGroups[bg.id] = bg
                    }
                }
            }
        }
    }

    private func fetchUserIfNeeded(_ userId: Int64) {
        guard users[userId] == nil && !requestedUsers.contains(userId), let client else { return }
        requestedUsers.insert(userId)
        Task {
            if let user = try? await client.getUser(userId: userId) {
                self.users[user.id] = user
            }
        }
    }

    private func ingestMessage(_ msg: Message) {
        var map = chatMessages[msg.chatId] ?? [:]
        map[msg.id] = msg
        chatMessages[msg.chatId] = map

        if case .messageSenderUser(let u) = msg.senderId {
            fetchUserIfNeeded(u.userId)
        }

        let text = extractText(msg.content)
        let info = extractMediaFull(msg.content)
        let wasTtl = msg.selfDestructType != nil || !msg.canBeSaved
        let sender = resolveSenderName(msg.senderId)

        archiveEngine.recordMessage(
            chatId: msg.chatId,
            messageId: msg.id,
            senderName: sender,
            isOutgoing: msg.isOutgoing,
            timestamp: Int64(msg.date),
            text: text,
            mediaKind: info.kind,
            wasTtl: wasTtl
        )

        if let file = info.file {
            if wasTtl && config.saveTtlMedia {
                ensureFileDownloaded(file, messageContext: (msg.chatId, msg.id))
            } else if file.local.isDownloadingCompleted && !file.local.path.isEmpty {
                filePaths[file.id] = file.local.path
            }
        }
    }

    func resolveSenderName(_ sender: MessageSender) -> String {
        switch sender {
        case .messageSenderUser(let u):
            if let user = users[u.userId] {
                let full = "\(user.firstName) \(user.lastName)".trimmingCharacters(in: .whitespaces)
                return full.isEmpty ? "Telegram" : full
            }
            fetchUserIfNeeded(u.userId)
            return "..."
        case .messageSenderChat(let c):
            return chats[c.chatId]?.title ?? "Канал"
        }
    }

    private func resolveReplyPreview(_ replyTo: MessageReplyTo?, in chatId: Int64) -> (String?, String?) {
        guard case .messageReplyToMessage(let r) = replyTo else { return (nil, nil) }
        let targetChat = r.chatId != 0 ? r.chatId : chatId
        if let orig = chatMessages[targetChat]?[r.messageId] {
            return (resolveSenderName(orig.senderId), extractText(orig.content))
        }
        return ("Ответ", "Сообщение #\(r.messageId)")
    }

    private func extractReactions(_ info: MessageInteractionInfo?) -> [DisplayReaction] {
        guard let list = info?.reactions?.reactions else { return [] }
        return list.compactMap { mr in
            switch mr.type {
            case .reactionTypeEmoji(let e):
                return DisplayReaction(emoji: e.emoji, count: mr.totalCount, isChosen: mr.isChosen)
            default:
                return nil
            }
        }
    }

    func extractText(_ content: MessageContent) -> String {
        switch content {
        case .messageText(let t): return t.text.text
        case .messagePhoto(let p): return p.caption.text
        case .messageVideo(let v): return v.caption.text
        case .messageVoiceNote(let v): return v.caption.text
        case .messageVideoNote: return ""
        case .messageAnimation(let a): return a.caption.text
        case .messageSticker: return ""
        case .messageDocument(let d): return d.caption.text
        case .messageAudio(let a): return a.caption.text.isEmpty ? "\(a.audio.performer) — \(a.audio.title)" : a.caption.text
        default: return "Системное сообщение"
        }
    }

    func extractChatListPreview(_ content: MessageContent) -> String {
        switch content {
        case .messageText(let t): return t.text.text
        case .messagePhoto(let p): return p.caption.text.isEmpty ? "📷 Фото" : "📷 \(p.caption.text)"
        case .messageVideo(let v): return v.caption.text.isEmpty ? "🎬 Видео" : "🎬 \(v.caption.text)"
        case .messageVoiceNote(let v): return "🎤 Голосовое (\(v.voiceNote.duration)с)"
        case .messageVideoNote(let v): return "⭕️ Видеосообщение (\(v.videoNote.duration)с)"
        case .messageAnimation: return "🎞 GIF"
        case .messageSticker(let s): return "\(s.sticker.emoji) Стикер"
        case .messageDocument(let d): return "📎 \(d.document.fileName)"
        case .messageAudio(let a): return "🎵 \(a.audio.title.isEmpty ? a.audio.fileName : a.audio.title)"
        default: return "Системное сообщение"
        }
    }

    private struct ExtractedMedia {
        let kind: String
        let file: File?
        let thumbFile: File?
        let stickerFormat: String
        let stickerEmoji: String
        let duration: Int
        let fileName: String
    }

    private func extractMediaFull(_ content: MessageContent) -> ExtractedMedia {
        switch content {
        case .messagePhoto(let p):
            return ExtractedMedia(kind: "photo", file: p.photo.sizes.last?.photo, thumbFile: p.photo.sizes.first?.photo, stickerFormat: "", stickerEmoji: "", duration: 0, fileName: "")
        case .messageVideo(let v):
            return ExtractedMedia(kind: "video", file: v.video.video, thumbFile: v.video.thumbnail?.file, stickerFormat: "", stickerEmoji: "", duration: v.video.duration, fileName: v.video.fileName)
        case .messageVoiceNote(let v):
            return ExtractedMedia(kind: "voice", file: v.voiceNote.voice, thumbFile: nil, stickerFormat: "", stickerEmoji: "", duration: v.voiceNote.duration, fileName: "voice.ogg")
        case .messageVideoNote(let v):
            return ExtractedMedia(kind: "video_note", file: v.videoNote.video, thumbFile: v.videoNote.thumbnail?.file, stickerFormat: "", stickerEmoji: "", duration: v.videoNote.duration, fileName: "")
        case .messageSticker(let s):
            let fmt = stickerFormatName(s.sticker.format)
            return ExtractedMedia(kind: "sticker", file: s.sticker.sticker, thumbFile: s.sticker.thumbnail?.file, stickerFormat: fmt, stickerEmoji: s.sticker.emoji, duration: 0, fileName: "")
        case .messageDocument(let d):
            return ExtractedMedia(kind: "document", file: d.document.document, thumbFile: d.document.thumbnail?.file, stickerFormat: "", stickerEmoji: "", duration: 0, fileName: d.document.fileName)
        case .messageAnimation(let a):
            return ExtractedMedia(kind: "animation", file: a.animation.animation, thumbFile: a.animation.thumbnail?.file, stickerFormat: "", stickerEmoji: "", duration: a.animation.duration, fileName: a.animation.fileName)
        case .messageAudio(let a):
            return ExtractedMedia(kind: "audio", file: a.audio.audio, thumbFile: nil, stickerFormat: "", stickerEmoji: "", duration: a.audio.duration, fileName: a.audio.fileName)
        default:
            return ExtractedMedia(kind: "none", file: nil, thumbFile: nil, stickerFormat: "", stickerEmoji: "", duration: 0, fileName: "")
        }
    }

    func stickerFormatName(_ fmt: StickerFormat) -> String {
        switch fmt {
        case .stickerFormatTgs: return "tgs"
        case .stickerFormatWebp: return "webp"
        case .stickerFormatWebm: return "webm"
        }
    }

    private func tdErrorMessage(_ err: Swift.Error) -> String {
        if let tdErr = err as? TDLibKit.Error {
            return "TDLib [\(tdErr.code)]: \(tdErr.message)"
        }
        return err.localizedDescription
    }

    // MARK: - Immutable Struct Rebuilders

    private func rebuildChat(
        _ old: Chat,
        title: String? = nil,
        photo: ChatPhotoInfo?? = nil,
        lastMessage: Message?? = nil,
        positions: [ChatPosition]? = nil,
        lastReadInboxMessageId: Int64? = nil,
        unreadCount: Int? = nil,
        permissions: ChatPermissions? = nil,
        notificationSettings: ChatNotificationSettings? = nil
    ) -> Chat {
        Chat(
            accentColorId: old.accentColorId,
            actionBar: old.actionBar,
            availableReactions: old.availableReactions,
            background: old.background,
            backgroundCustomEmojiId: old.backgroundCustomEmojiId,
            blockList: old.blockList,
            businessBotManageBar: old.businessBotManageBar,
            canBeDeletedForAllUsers: old.canBeDeletedForAllUsers,
            canBeDeletedOnlyForSelf: old.canBeDeletedOnlyForSelf,
            canBeReported: old.canBeReported,
            chatLists: old.chatLists,
            clientData: old.clientData,
            defaultDisableNotification: old.defaultDisableNotification,
            draftMessage: old.draftMessage,
            emojiStatus: old.emojiStatus,
            hasProtectedContent: old.hasProtectedContent,
            hasScheduledMessages: old.hasScheduledMessages,
            hasWelcomeMessages: old.hasWelcomeMessages,
            id: old.id,
            isMarkedAsUnread: old.isMarkedAsUnread,
            isTranslatable: old.isTranslatable,
            lastMessage: lastMessage ?? old.lastMessage,
            lastReadInboxMessageId: lastReadInboxMessageId ?? old.lastReadInboxMessageId,
            lastReadOutboxMessageId: old.lastReadOutboxMessageId,
            messageAutoDeleteTime: old.messageAutoDeleteTime,
            messageSenderId: old.messageSenderId,
            notificationSettings: notificationSettings ?? old.notificationSettings,
            pendingJoinRequests: old.pendingJoinRequests,
            permissions: permissions ?? old.permissions,
            photo: photo ?? old.photo,
            positions: positions ?? old.positions,
            profileAccentColorId: old.profileAccentColorId,
            profileBackgroundCustomEmojiId: old.profileBackgroundCustomEmojiId,
            replyMarkupMessageId: old.replyMarkupMessageId,
            textCompositionParameters: old.textCompositionParameters,
            theme: old.theme,
            title: title ?? old.title,
            type: old.type,
            unreadCount: unreadCount ?? old.unreadCount,
            unreadMentionCount: old.unreadMentionCount,
            unreadPollVoteCount: old.unreadPollVoteCount,
            unreadReactionCount: old.unreadReactionCount,
            upgradedGiftColors: old.upgradedGiftColors,
            videoChat: old.videoChat,
            viewAsTopics: old.viewAsTopics
        )
    }

    private func rebuildMessage(_ old: Message, content: MessageContent? = nil, editDate: Int? = nil) -> Message {
        Message(
            authorSignature: old.authorSignature,
            autoDeleteIn: old.autoDeleteIn,
            canBeSaved: old.canBeSaved,
            chatId: old.chatId,
            chatInstance: old.chatInstance,
            containsUnreadMention: old.containsUnreadMention,
            containsUnreadPollVotes: old.containsUnreadPollVotes,
            content: content ?? old.content,
            date: old.date,
            editDate: editDate ?? old.editDate,
            effectId: old.effectId,
            ephemeralContent: old.ephemeralContent,
            ephemeralMessageId: old.ephemeralMessageId,
            factCheck: old.factCheck,
            forwardInfo: old.forwardInfo,
            guestBotCallerId: old.guestBotCallerId,
            hasTimestampedMedia: old.hasTimestampedMedia,
            id: old.id,
            importInfo: old.importInfo,
            interactionInfo: old.interactionInfo,
            isChannelPost: old.isChannelPost,
            isFromOffline: old.isFromOffline,
            isOutgoing: old.isOutgoing,
            isPaidGramSuggestedPost: old.isPaidGramSuggestedPost,
            isPaidStarSuggestedPost: old.isPaidStarSuggestedPost,
            isPinned: old.isPinned,
            mediaAlbumId: old.mediaAlbumId,
            paidMessageStarCount: old.paidMessageStarCount,
            receiverId: old.receiverId,
            replyMarkup: old.replyMarkup,
            replyTo: old.replyTo,
            restrictionInfo: old.restrictionInfo,
            schedulingState: old.schedulingState,
            selfDestructIn: old.selfDestructIn,
            selfDestructType: old.selfDestructType,
            senderBoostCount: old.senderBoostCount,
            senderBusinessBotUserId: old.senderBusinessBotUserId,
            senderId: old.senderId,
            senderTag: old.senderTag,
            sendingState: old.sendingState,
            suggestedPostInfo: old.suggestedPostInfo,
            summaryLanguageCode: old.summaryLanguageCode,
            topicId: old.topicId,
            unreadReactions: old.unreadReactions,
            viaBotUserId: old.viaBotUserId
        )
    }

    private func rebuildUser(_ old: User, status: UserStatus) -> User {
        User(
            accentColorId: old.accentColorId,
            activeStoryState: old.activeStoryState,
            addedToAttachmentMenu: old.addedToAttachmentMenu,
            backgroundCustomEmojiId: old.backgroundCustomEmojiId,
            emojiStatus: old.emojiStatus,
            firstName: old.firstName,
            haveAccess: old.haveAccess,
            id: old.id,
            isCloseFriend: old.isCloseFriend,
            isContact: old.isContact,
            isMutualContact: old.isMutualContact,
            isPremium: old.isPremium,
            isSupport: old.isSupport,
            languageCode: old.languageCode,
            lastName: old.lastName,
            paidMessageStarCount: old.paidMessageStarCount,
            phoneNumber: old.phoneNumber,
            profileAccentColorId: old.profileAccentColorId,
            profileBackgroundCustomEmojiId: old.profileBackgroundCustomEmojiId,
            profilePhoto: old.profilePhoto,
            restrictionInfo: old.restrictionInfo,
            restrictsNewChats: old.restrictsNewChats,
            status: status,
            type: old.type,
            upgradedGiftColors: old.upgradedGiftColors,
            usernames: old.usernames,
            verificationStatus: old.verificationStatus
        )
    }
}
