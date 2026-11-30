import AVFoundation
import Foundation
import SwiftUI
import TDLibKit
import UIKit

struct DisplayMessage: Identifiable, Hashable {
    let id: Int64
    let chatId: Int64
    let senderName: String
    let isOutgoing: Bool
    let date: Int
    let editDate: Int
    let text: String
    let mediaKind: String
    let fileId: Int?
    let localPath: String?
    let rescuedPath: String?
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
    @Published var chats: [Int64: Chat] = [:]
    @Published var users: [Int64: User] = [:]
    @Published var chatMessages: [Int64: [Int64: Message]] = [:]
    @Published var filePaths: [Int: String] = [:]
    @Published var realGifts: [ReceivedGift] = []
    @Published var rescuedArchive: [ArchivedMessageModel] = []
    @Published var activeChatId: Int64?

    let archiveEngine = TgArchiveEngine()
    private let manager = TDLibClientManager()
    private var client: TDLibClient?

    private var fileIdToMessage: [Int: (Int64, Int64)] = [:]
    private var requestedDownloads: Set<Int> = []
    private var lastTypingSent: [Int64: Foundation.Date] = [:]

    private enum Keys {
        static let apiId = "ayutg_api_id"
        static let apiHash = "ayutg_api_hash"
    }

    init() {
        self.config = archiveEngine.loadConfig()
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

        case .updateNewChat(let u):
            chats[u.chat.id] = u.chat
            prefetchChatPhoto(u.chat)

        case .updateChatTitle(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, title: u.title)
            }

        case .updateChatPhoto(let u):
            if let old = chats[u.chatId] {
                chats[u.chatId] = rebuildChat(old, photo: u.photo)
                if let chat = chats[u.chatId] { prefetchChatPhoto(chat) }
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

        case .updateUserStatus(let u):
            if let old = users[u.userId] {
                users[u.userId] = rebuildUser(old, status: u.status)
            }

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
            try await client.setTdlibParameters(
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

    // MARK: - Auth Actions

    func submitPhone(_ phone: String) async {
        guard let client else { return }
        authLoading = true
        authError = nil
        do {
            try await client.setAuthenticationPhoneNumber(phoneNumber: phone, settings: nil)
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
            try await client.requestQrCodeAuthentication(otherUserIds: nil)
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
            try await client.checkAuthenticationCode(code: code)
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
            try await client.checkAuthenticationPassword(password: password)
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
            try await client.registerUser(disableNotification: false, firstName: firstName, lastName: lastName)
        } catch {
            authError = tdErrorMessage(error)
            authLoading = false
        }
    }

    func logOut() async {
        guard let client else { return }
        try? await client.logOut()
        chats.removeAll()
        chatMessages.removeAll()
        me = nil
    }

    // MARK: - Data Loading & Ghost Mode

    func syncOnlineOption() {
        guard let client else { return }
        let online = !config.ghostHideOnline
        Task {
            try? await client.setOption(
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
            await loadMyGifts(userId: user.id)
        }
        await reloadChats()
    }

    func reloadChats() async {
        guard let client else { return }
        if let res = try? await client.getChats(chatList: .chatListMain, limit: 80) {
            for cid in res.chatIds {
                if chats[cid] == nil, let chat = try? await client.getChat(chatId: cid) {
                    chats[cid] = chat
                    prefetchChatPhoto(chat)
                }
            }
        }
    }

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
        }
    }

    var sortedChats: [Chat] {
        chats.values
            .filter { chat in
                chat.positions.contains { $0.list == .chatListMain && $0.order.rawValue > 0 }
            }
            .sorted { lhs, rhs in
                let lo = lhs.positions.first(where: { $0.list == .chatListMain })?.order.rawValue ?? 0
                let ro = rhs.positions.first(where: { $0.list == .chatListMain })?.order.rawValue ?? 0
                if lo != ro { return lo > ro }
                return lhs.id > rhs.id
            }
    }

    func openChatRoom(_ chatId: Int64) async {
        guard let client else { return }
        activeChatId = chatId
        try? await client.openChat(chatId: chatId)

        let fromId = chats[chatId]?.lastMessage?.id ?? 0
        if let history = try? await client.getChatHistory(
            chatId: chatId,
            fromMessageId: fromId,
            limit: 50,
            offset: -10,
            onlyLocal: false
        ) {
            let msgs = history.messages ?? []
            for msg in msgs {
                ingestMessage(msg)
            }
            if !config.ghostDontReadMessages {
                let ids = msgs.map(\.id)
                if !ids.isEmpty {
                    _ = try? await client.viewMessages(chatId: chatId, forceRead: true, messageIds: ids, source: nil)
                }
            }
        }
    }

    func closeChatRoom(_ chatId: Int64) {
        if activeChatId == chatId { activeChatId = nil }
        guard let client else { return }
        Task {
            try? await client.closeChat(chatId: chatId)
        }
    }

    func markChatReadNow(_ chatId: Int64) async {
        guard let client else { return }
        let ids = (chatMessages[chatId]?.values.map(\.id)) ?? []
        guard !ids.isEmpty else { return }
        try? await client.viewMessages(chatId: chatId, forceRead: true, messageIds: ids, source: nil)
    }

    func notifyTypingIfAllowed(_ chatId: Int64) {
        guard !config.ghostDontSendTyping, let client else { return }
        let now = Foundation.Date()
        if let prev = lastTypingSent[chatId], now.timeIntervalSince(prev) < 4.0 { return }
        lastTypingSent[chatId] = now
        Task {
            try? await client.sendChatAction(
                action: .chatActionTyping,
                businessConnectionId: nil,
                chatId: chatId,
                topicId: nil
            )
        }
    }

    func sendTextMessage(chatId: Int64, text: String, replyToId: Int64? = nil) async {
        guard let client else { return }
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

    func sendPhotoFile(chatId: Int64, path: String, width: Int, height: Int, caption: String = "") async {
        guard let client else { return }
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
        try? await client.deleteMessages(chatId: chatId, messageIds: [messageId], revoke: forAll)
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
            }
        }
    }

    // MARK: - Display Merging (Live + Rust Archive)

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
                let (kind, file) = extractMediaInfo(msg.content)
                if let file {
                    ensureFileDownloaded(file, messageContext: (chatId, msg.id))
                }
                let localPath = file.flatMap { filePaths[$0.id] ?? ($0.local.isDownloadingCompleted ? $0.local.path : nil) }
                let wasTtl = msg.selfDestructType != nil || !msg.canBeSaved || (arch?.wasTtl ?? false)
                result.append(DisplayMessage(
                    id: msg.id,
                    chatId: chatId,
                    senderName: sender,
                    isOutgoing: msg.isOutgoing,
                    date: msg.date,
                    editDate: msg.editDate,
                    text: extractText(msg.content),
                    mediaKind: kind,
                    fileId: file?.id,
                    localPath: localPath,
                    rescuedPath: arch?.savedMediaPath,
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
                    date: Int(arch.timestamp),
                    editDate: 0,
                    text: arch.text,
                    mediaKind: arch.mediaKind,
                    fileId: nil,
                    localPath: arch.savedMediaPath,
                    rescuedPath: arch.savedMediaPath,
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

    // MARK: - Helpers

    private func ingestMessage(_ msg: Message) {
        var map = chatMessages[msg.chatId] ?? [:]
        map[msg.id] = msg
        chatMessages[msg.chatId] = map

        let text = extractText(msg.content)
        let (kind, file) = extractMediaInfo(msg.content)
        let wasTtl = msg.selfDestructType != nil || !msg.canBeSaved
        let sender = resolveSenderName(msg.senderId)

        archiveEngine.recordMessage(
            chatId: msg.chatId,
            messageId: msg.id,
            senderName: sender,
            isOutgoing: msg.isOutgoing,
            timestamp: Int64(msg.date),
            text: text,
            mediaKind: kind,
            wasTtl: wasTtl
        )

        if let file {
            if wasTtl && config.saveTtlMedia {
                ensureFileDownloaded(file, messageContext: (msg.chatId, msg.id))
            } else if file.local.isDownloadingCompleted && !file.local.path.isEmpty {
                filePaths[file.id] = file.local.path
            }
        }
    }

    private func prefetchChatPhoto(_ chat: Chat) {
        if let small = chat.photo?.small {
            ensureFileDownloaded(small)
        }
    }

    func resolveSenderName(_ sender: MessageSender) -> String {
        switch sender {
        case .messageSenderUser(let u):
            if let user = users[u.userId] {
                let full = "\(user.firstName) \(user.lastName)".trimmingCharacters(in: .whitespaces)
                return full.isEmpty ? "User \(u.userId)" : full
            }
            return "User \(u.userId)"
        case .messageSenderChat(let c):
            return chats[c.chatId]?.title ?? "Chat"
        }
    }

    func extractText(_ content: MessageContent) -> String {
        switch content {
        case .messageText(let t): return t.text.text
        case .messagePhoto(let p): return p.caption.text.isEmpty ? "📷 Фото" : p.caption.text
        case .messageVideo(let v): return v.caption.text.isEmpty ? "🎬 Видео" : v.caption.text
        case .messageVoiceNote(let v): return v.caption.text.isEmpty ? "🎤 Голосовое (\(v.voiceNote.duration)с)" : v.caption.text
        case .messageVideoNote(let v): return "⭕️ Кружок (\(v.videoNote.duration)с)"
        case .messageAnimation(let a): return a.caption.text.isEmpty ? "🎞 GIF" : a.caption.text
        case .messageSticker(let s): return "\(s.sticker.emoji) Стикер"
        case .messageDocument(let d): return d.caption.text.isEmpty ? "📎 \(d.document.fileName)" : d.caption.text
        case .messageAudio(let a): return a.caption.text.isEmpty ? "🎵 \(a.audio.title)" : a.caption.text
        default: return "[Системное сообщение]"
        }
    }

    private func extractMediaInfo(_ content: MessageContent) -> (String, File?) {
        switch content {
        case .messagePhoto(let p):
            let best = p.photo.sizes.last?.photo
            return ("photo", best)
        case .messageVideo(let v):
            return ("video", v.video.video)
        case .messageVoiceNote(let v):
            return ("voice", v.voiceNote.voice)
        case .messageVideoNote(let v):
            return ("video_note", v.videoNote.video)
        case .messageSticker(let s):
            return ("sticker", s.sticker.thumbnail?.file ?? s.sticker.sticker)
        case .messageDocument(let d):
            return ("document", d.document.document)
        case .messageAnimation(let a):
            return ("animation", a.animation.animation)
        case .messageAudio(let a):
            return ("audio", a.audio.audio)
        default:
            return ("none", nil)
        }
    }

    private func tdErrorMessage(_ err: Swift.Error) -> String {
        if let tdErr = err as? TDLibKit.Error {
            return "TDLib [\(tdErr.code)]: \(tdErr.message)"
        }
        return err.localizedDescription
    }

    private func rebuildChat(
        _ old: Chat,
        title: String? = nil,
        photo: ChatPhotoInfo?? = nil,
        lastMessage: Message?? = nil,
        positions: [ChatPosition]? = nil,
        lastReadInboxMessageId: Int64? = nil,
        unreadCount: Int? = nil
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
            notificationSettings: old.notificationSettings,
            pendingJoinRequests: old.pendingJoinRequests,
            permissions: old.permissions,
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
