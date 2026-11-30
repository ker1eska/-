import Foundation

struct VisualNftGiftModel: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var slug: String
    var title: String
    var symbol: String
    var number: UInt32
    var totalSupply: UInt32
    var modelName: String
    var backdropName: String
    var symbolName: String
    var rarityPermille: UInt16
    var centerHex: String
    var edgeHex: String
    var accentHex: String
    var textHex: String
    var stickerFileId: Int32
    var stickerRemoteId: String
    var stickerLocalPath: String
    var stickerFormat: String
    var symbolFileId: Int32
    var symbolLocalPath: String
    var pinned: Bool

    enum CodingKeys: String, CodingKey {
        case id, slug, title, symbol, number, pinned
        case totalSupply = "total_supply"
        case modelName = "model_name"
        case backdropName = "backdrop_name"
        case symbolName = "symbol_name"
        case rarityPermille = "rarity_permille"
        case centerHex = "center_hex"
        case edgeHex = "edge_hex"
        case accentHex = "accent_hex"
        case textHex = "text_hex"
        case stickerFileId = "sticker_file_id"
        case stickerRemoteId = "sticker_remote_id"
        case stickerLocalPath = "sticker_local_path"
        case stickerFormat = "sticker_format"
        case symbolFileId = "symbol_file_id"
        case symbolLocalPath = "symbol_local_path"
    }
}

struct AyuModConfigModel: Codable, Equatable {
    var ghostDontReadMessages: Bool
    var ghostDontSendTyping: Bool
    var ghostHideOnline: Bool
    var ghostDontReadStories: Bool
    var ghostReadOnReply: Bool
    var antiDelete: Bool
    var saveEditHistory: Bool
    var saveTtlMedia: Bool
    var disableAds: Bool

    var customPhoneEnabled: Bool
    var customPhone: String
    var localPremiumBadge: Bool
    var localVerifiedBadge: Bool
    var customBioOverrideEnabled: Bool
    var customBio: String
    var customEmojiStatus: String
    var visualGifts: [VisualNftGiftModel]

    var themePreset: String
    var accentHex: String
    var bgTopHex: String
    var bgBottomHex: String
    var outgoingTopHex: String
    var outgoingBottomHex: String
    var outgoingTextHex: String
    var incomingBgHex: String
    var incomingTextHex: String
    var bubbleRadius: Double
    var avatarRadiusRatio: Double
    var fontSize: Double
    var bubbleGlassOpacity: Double
    var compactChatList: Bool
    var hideStoriesBar: Bool

    var animSpeed: Double
    var springResponse: Double
    var springDamping: Double
    var messageAnim: String
    var giftAnim: String
    var heroParallax: Bool
    var tabBounce: Bool
    var gamePin: String?

    enum CodingKeys: String, CodingKey {
        case ghostDontReadMessages = "ghost_dont_read_messages"
        case ghostDontSendTyping = "ghost_dont_send_typing"
        case ghostHideOnline = "ghost_hide_online"
        case ghostDontReadStories = "ghost_dont_read_stories"
        case ghostReadOnReply = "ghost_read_on_reply"
        case antiDelete = "anti_delete"
        case saveEditHistory = "save_edit_history"
        case saveTtlMedia = "save_ttl_media"
        case disableAds = "disable_ads"
        case customPhoneEnabled = "custom_phone_enabled"
        case customPhone = "custom_phone"
        case localPremiumBadge = "local_premium_badge"
        case localVerifiedBadge = "local_verified_badge"
        case customBioOverrideEnabled = "custom_bio_override_enabled"
        case customBio = "custom_bio"
        case customEmojiStatus = "custom_emoji_status"
        case visualGifts = "visual_gifts"
        case themePreset = "theme_preset"
        case accentHex = "accent_hex"
        case bgTopHex = "bg_top_hex"
        case bgBottomHex = "bg_bottom_hex"
        case outgoingTopHex = "outgoing_top_hex"
        case outgoingBottomHex = "outgoing_bottom_hex"
        case outgoingTextHex = "outgoing_text_hex"
        case incomingBgHex = "incoming_bg_hex"
        case incomingTextHex = "incoming_text_hex"
        case bubbleRadius = "bubble_radius"
        case avatarRadiusRatio = "avatar_radius_ratio"
        case fontSize = "font_size"
        case bubbleGlassOpacity = "bubble_glass_opacity"
        case compactChatList = "compact_chat_list"
        case hideStoriesBar = "hide_stories_bar"
        case animSpeed = "anim_speed"
        case springResponse = "spring_response"
        case springDamping = "spring_damping"
        case messageAnim = "message_anim"
        case giftAnim = "gift_anim"
        case heroParallax = "hero_parallax"
        case tabBounce = "tab_bounce"
        case gamePin = "game_pin"
    }

    static let fallback = AyuModConfigModel(
        ghostDontReadMessages: true,
        ghostDontSendTyping: true,
        ghostHideOnline: true,
        ghostDontReadStories: true,
        ghostReadOnReply: false,
        antiDelete: true,
        saveEditHistory: true,
        saveTtlMedia: true,
        disableAds: true,
        customPhoneEnabled: false,
        customPhone: "+888 0777 0001",
        localPremiumBadge: false,
        localVerifiedBadge: false,
        customBioOverrideEnabled: false,
        customBio: "",
        customEmojiStatus: "",
        visualGifts: [],
        themePreset: "Telegram iOS",
        accentHex: "#007AFF",
        bgTopHex: "#000000",
        bgBottomHex: "#000000",
        outgoingTopHex: "#007AFF",
        outgoingBottomHex: "#005EC4",
        outgoingTextHex: "#FFFFFF",
        incomingBgHex: "#1C1C1E",
        incomingTextHex: "#FFFFFF",
        bubbleRadius: 17.0,
        avatarRadiusRatio: 0.5,
        fontSize: 16.0,
        bubbleGlassOpacity: 1.0,
        compactChatList: false,
        hideStoriesBar: false,
        animSpeed: 1.0,
        springResponse: 0.32,
        springDamping: 0.86,
        messageAnim: "slide_pop",
        giftAnim: "holo_orbit",
        heroParallax: true,
        tabBounce: false,
        gamePin: "210910"
    )
}

struct EditSnapshotModel: Codable, Identifiable, Hashable {
    var id: String { "\(timestamp)_\(previousText.hashValue)" }
    let timestamp: Int64
    let previousText: String

    enum CodingKeys: String, CodingKey {
        case timestamp
        case previousText = "previous_text"
    }
}

struct ArchivedMessageModel: Codable, Identifiable, Hashable {
    var id: String { "\(chatId)_\(messageId)" }
    let chatId: Int64
    let messageId: Int64
    let senderName: String
    let isOutgoing: Bool
    let timestamp: Int64
    let text: String
    let mediaKind: String
    let savedMediaPath: String?
    let isDeleted: Bool
    let deletedAt: Int64?
    let wasTtl: Bool
    let edits: [EditSnapshotModel]

    enum CodingKeys: String, CodingKey {
        case timestamp, text, edits
        case chatId = "chat_id"
        case messageId = "message_id"
        case senderName = "sender_name"
        case isOutgoing = "is_outgoing"
        case mediaKind = "media_kind"
        case savedMediaPath = "saved_media_path"
        case isDeleted = "is_deleted"
        case deletedAt = "deleted_at"
        case wasTtl = "was_ttl"
    }
}

final class TgArchiveEngine: @unchecked Sendable {
    private let handle: OpaquePointer
    private let queue = DispatchQueue(label: "com.appcustiks.ayutg.rust", qos: .userInitiated)
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AyuModData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let ptr = dir.path.withCString({ tg_init($0) }) else {
            fatalError("Failed to initialize Rust tg-core engine")
        }
        self.handle = ptr
    }

    deinit {
        tg_free(handle)
    }

    private func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { tg_free_str(ptr) }
        return String(cString: ptr)
    }

    func loadConfig() -> AyuModConfigModel {
        queue.sync {
            guard let json = takeString(tg_get_config_json(handle)),
                  let data = json.data(using: .utf8),
                  let cfg = try? decoder.decode(AyuModConfigModel.self, from: data) else {
                return .fallback
            }
            return cfg
        }
    }

    func saveConfig(_ config: AyuModConfigModel) {
        queue.async { [self] in
            guard let data = try? encoder.encode(config),
                  let str = String(data: data, encoding: .utf8) else { return }
            _ = str.withCString { tg_set_config_json(handle, $0) }
        }
    }

    func recordMessage(
        chatId: Int64,
        messageId: Int64,
        senderName: String,
        isOutgoing: Bool,
        timestamp: Int64,
        text: String,
        mediaKind: String,
        wasTtl: Bool
    ) {
        queue.async { [self] in
            _ = senderName.withCString { sPtr in
                text.withCString { tPtr in
                    mediaKind.withCString { mPtr in
                        tg_record_message(handle, chatId, messageId, sPtr, isOutgoing, timestamp, tPtr, mPtr, wasTtl)
                    }
                }
            }
        }
    }

    func recordEdit(chatId: Int64, messageId: Int64, editDate: Int64, newText: String) {
        queue.async { [self] in
            _ = newText.withCString { nPtr in
                tg_record_edit(handle, chatId, messageId, editDate, nPtr)
            }
        }
    }

    func markDeleted(chatId: Int64, messageIds: [Int64], deletedAt: Int64) {
        guard !messageIds.isEmpty else { return }
        queue.async { [self] in
            _ = messageIds.withUnsafeBufferPointer { buf in
                tg_mark_deleted(handle, chatId, buf.baseAddress, UInt64(buf.count), deletedAt)
            }
        }
    }

    func rescueMediaFile(chatId: Int64, messageId: Int64, srcPath: String) -> String? {
        queue.sync {
            srcPath.withCString { takeString(tg_rescue_media_file(handle, chatId, messageId, $0)) }
        }
    }

    func chatArchive(chatId: Int64) -> [ArchivedMessageModel] {
        queue.sync {
            guard let json = takeString(tg_chat_archive_json(handle, chatId)),
                  let data = json.data(using: .utf8),
                  let list = try? decoder.decode([ArchivedMessageModel].self, from: data) else {
                return []
            }
            return list
        }
    }

    func allRescued(limit: UInt32 = 300) -> [ArchivedMessageModel] {
        queue.sync {
            guard let json = takeString(tg_all_rescued_json(handle, limit)),
                  let data = json.data(using: .utf8),
                  let list = try? decoder.decode([ArchivedMessageModel].self, from: data) else {
                return []
            }
            return list
        }
    }

    func flush() {
        queue.sync { tg_flush_archive(handle) }
    }

    func clearArchive() {
        queue.sync { tg_clear_archive(handle) }
    }

    func verifyGamePin(_ pin: String) -> Bool {
        queue.sync {
            pin.withCString { tg_verify_game_pin(handle, $0) }
        }
    }

    func setGamePin(_ pin: String) -> Bool {
        queue.sync {
            pin.withCString { tg_set_game_pin(handle, $0) }
        }
    }
}
