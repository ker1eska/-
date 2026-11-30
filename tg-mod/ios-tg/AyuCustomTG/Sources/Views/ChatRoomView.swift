import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import TDLibKit
import UIKit
import UniformTypeIdentifiers

private final class VoiceAudioController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var playingMessageId: Int64?
    private var player: AVAudioPlayer?

    func toggle(messageId: Int64, path: String) {
        if playingMessageId == messageId {
            player?.stop()
            player = nil
            playingMessageId = nil
            return
        }
        player?.stop()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            p.delegate = self
            p.play()
            player = p
            playingMessageId = messageId
        } catch {
            playingMessageId = nil
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingMessageId = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.playingMessageId = nil
        }
    }
}

private struct ExportShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ChatRoomView: View {
    @ObservedObject var tg: TelegramService
    let chatId: Int64

    @StateObject private var voiceCtrl = VoiceAudioController()
    @State private var draft = ""
    @State private var replyToMsg: DisplayMessage?
    @State private var editingMsg: DisplayMessage?
    @State private var editingHistoryMsg: DisplayMessage?
    @State private var mediaPickerItems: [PhotosPickerItem] = []
    @State private var previewImage: UIImage?
    @State private var previewVideoURL: URL?
    @State private var shareFileItem: ExportShareItem?
    @State private var showChatInfo = false

    private var chat: Chat? { tg.chats[chatId] }
    private var chatTitle: String { chat?.title ?? "Чат" }
    private var messages: [DisplayMessage] { tg.displayMessages(for: chatId) }
    private var writeState: ChatWriteState { tg.chatWriteState(for: chatId) }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [tg.config.bgTopColor, tg.config.bgBottomColor],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            if messages.count >= 40 {
                                Button("Загрузить более ранние сообщения") {
                                    Task { await tg.loadOlderHistory(chatId) }
                                }
                                .font(.caption.weight(.medium))
                                .foregroundColor(tg.config.accentColor)
                                .padding(.vertical, 8)
                            }

                            ForEach(Array(messages.enumerated()), id: \.element.id) { idx, msg in
                                if shouldShowDateHeader(at: idx) {
                                    datePill(for: msg.date)
                                }

                                MessageBubbleRow(
                                    tg: tg,
                                    chat: chat,
                                    msg: msg,
                                    playingVoiceId: voiceCtrl.playingMessageId,
                                    onPlayVoice: { path in voiceCtrl.toggle(messageId: msg.id, path: path) },
                                    onReply: {
                                        editingMsg = nil
                                        replyToMsg = msg
                                    },
                                    onEdit: {
                                        replyToMsg = nil
                                        editingMsg = msg
                                        draft = msg.text
                                    },
                                    onShowHistory: { editingHistoryMsg = msg },
                                    onOpenImage: { img in previewImage = img },
                                    onOpenVideo: { url in previewVideoURL = url },
                                    onShareFile: { url in shareFileItem = ExportShareItem(url: url) },
                                    onReact: { emoji, chosen in
                                        Task {
                                            await tg.toggleReaction(
                                                chatId: chatId,
                                                messageId: msg.id,
                                                emoji: emoji,
                                                alreadyChosen: chosen
                                            )
                                        }
                                    },
                                    onDelete: { forAll in
                                        Task { await tg.deleteMessage(chatId: chatId, messageId: msg.id, forAll: forAll) }
                                    }
                                )
                                .id(msg.id)
                                .transition(tg.config.messageTransition)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .animation(tg.config.springAnimation, value: messages.count)
                    }
                    .onChange(of: messages.last?.id) { _, lastId in
                        if let lastId {
                            withAnimation(tg.config.springAnimation) {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                if let bannerMsg = editingMsg ?? replyToMsg {
                    contextBanner(bannerMsg, isEdit: editingMsg != nil)
                }

                bottomBarForChatState
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button {
                    showChatInfo = true
                } label: {
                    HStack(spacing: 9) {
                        if let chat {
                            ChatAvatarView(
                                title: chat.title,
                                fileId: chat.photo?.small.id,
                                filePath: chat.photo.flatMap { tg.filePaths[$0.small.id] },
                                accent: tg.config.accentColor,
                                size: 34,
                                cornerRadius: 34 * CGFloat(tg.config.avatarRadiusRatio)
                            )
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(chatTitle)
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                                .lineLimit(1)
                            if let chat {
                                Text(tg.chatSubtitle(chat))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            ToolbarItem(placement: .topBarTrailing) {
                if tg.config.ghostDontReadMessages {
                    Button {
                        Task { await tg.markChatReadNow(chatId) }
                    } label: {
                        Image(systemName: "eye")
                            .foregroundColor(tg.config.accentColor)
                    }
                }
            }
        }
        .task {
            await tg.openChatRoom(chatId)
        }
        .onDisappear {
            voiceCtrl.stop()
            tg.closeChatRoom(chatId)
        }
        .sheet(isPresented: $showChatInfo) {
            ChatInfoSheet(tg: tg, chatId: chatId)
        }
        .sheet(item: $editingHistoryMsg) { msg in
            EditHistorySheet(msg: msg, accent: tg.config.accentColor)
        }
        .sheet(item: $shareFileItem) { item in
            ShareFileSheet(url: item.url)
        }
        .fullScreenCover(isPresented: Binding(
            get: { previewImage != nil },
            set: { if !$0 { previewImage = nil } }
        )) {
            if let previewImage {
                ZStack(alignment: .topTrailing) {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: previewImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Button("Закрыть") { self.previewImage = nil }
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding()
                        .foregroundColor(.white)
                }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { previewVideoURL != nil },
            set: { if !$0 { previewVideoURL = nil } }
        )) {
            if let previewVideoURL {
                ZStack(alignment: .topLeading) {
                    VideoPlayerSheet(url: previewVideoURL)
                        .ignoresSafeArea()
                    Button("Закрыть") { self.previewVideoURL = nil }
                        .font(.subheadline.bold())
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding()
                        .foregroundColor(.white)
                }
            }
        }
        .onChange(of: mediaPickerItems) { _, items in
            guard !items.isEmpty else { return }
            let picked = items
            mediaPickerItems = []
            Task { await handlePickedMedia(picked) }
        }
    }

    @ViewBuilder
    private var bottomBarForChatState: some View {
        switch writeState {
        case .canWrite:
            composerBar

        case .channelReadOnly(let isMuted, let needsJoin):
            HStack {
                if needsJoin {
                    Button {
                        Task { await tg.joinChat(chatId) }
                    } label: {
                        Text("ПОДПИСАТЬСЯ")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .foregroundColor(tg.config.accentColor)
                } else {
                    Button {
                        Task { await tg.toggleChatMute(chatId) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isMuted ? "bell.fill" : "bell.slash.fill")
                            Text(isMuted ? "Включить уведомления" : "Выключить уведомления")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                    }
                    .foregroundColor(tg.config.accentColor)
                }
            }
            .background(.ultraThinMaterial)

        case .restricted(let reason, let canJoin):
            HStack {
                if canJoin {
                    Button {
                        Task { await tg.joinChat(chatId) }
                    } label: {
                        Text("Вступить в группу")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .foregroundColor(tg.config.accentColor)
                } else {
                    Text(reason)
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
            }
            .background(.ultraThinMaterial)
        }
    }

    private func contextBanner(_ msg: DisplayMessage, isEdit: Bool) -> some View {
        HStack {
            Rectangle()
                .fill(tg.config.accentColor)
                .frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(isEdit ? "Редактирование" : msg.senderName)
                    .font(.caption.bold())
                    .foregroundColor(tg.config.accentColor)
                Text(msg.text.isEmpty ? "Медиа" : msg.text)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                replyToMsg = nil
                if editingMsg != nil {
                    editingMsg = nil
                    draft = ""
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.45))
    }

    private var composerBar: some View {
        HStack(spacing: 10) {
            if editingMsg == nil {
                PhotosPicker(
                    selection: $mediaPickerItems,
                    maxSelectionCount: 5,
                    matching: .any(of: [.images, .videos])
                ) {
                    Image(systemName: "paperclip")
                        .font(.title3)
                        .foregroundColor(tg.config.accentColor)
                }
            }

            TextField(
                tg.config.ghostDontSendTyping ? "Сообщение (👻 тихо)" : "Сообщение...",
                text: $draft,
                axis: .vertical
            )
            .lineLimit(1...5)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
            .onChange(of: draft) { _, newVal in
                if !newVal.isEmpty && editingMsg == nil {
                    tg.notifyTypingIfAllowed(chatId)
                }
            }

            Button {
                let text = draft
                if let editTarget = editingMsg {
                    editingMsg = nil
                    draft = ""
                    Task {
                        await tg.editMessage(chatId: chatId, messageId: editTarget.id, newText: text)
                    }
                } else {
                    let reply = replyToMsg?.id
                    draft = ""
                    replyToMsg = nil
                    Task {
                        await tg.sendTextMessage(chatId: chatId, text: text, replyToId: reply)
                    }
                }
            } label: {
                Image(systemName: editingMsg != nil ? "checkmark.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundColor(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .gray : tg.config.accentColor)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func shouldShowDateHeader(at idx: Int) -> Bool {
        if idx == 0 { return true }
        let d1 = Foundation.Date(timeIntervalSince1970: TimeInterval(messages[idx - 1].date))
        let d2 = Foundation.Date(timeIntervalSince1970: TimeInterval(messages[idx].date))
        return !Calendar.current.isDate(d1, inSameDayAs: d2)
    }

    private func datePill(for ts: Int) -> some View {
        let d = Foundation.Date(timeIntervalSince1970: TimeInterval(ts))
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        let label: String
        if Calendar.current.isDateInToday(d) {
            label = "Сегодня"
        } else if Calendar.current.isDateInYesterday(d) {
            label = "Вчера"
        } else {
            f.dateFormat = "d MMMM"
            label = f.string(from: d)
        }
        return Text(label)
            .font(.caption.weight(.semibold))
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.35), in: Capsule())
            .padding(.vertical, 6)
    }

    private func handlePickedMedia(_ items: [PhotosPickerItem]) async {
        for item in items {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }),
               let data = try? await item.loadTransferable(type: Data.self) {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("send_\(UUID().uuidString).mp4")
                try? data.write(to: tmp)
                let asset = AVURLAsset(url: tmp)
                var w = 720, h = 1280, dur = 1
                if let d = try? await asset.load(.duration) {
                    dur = max(1, Int(CMTimeGetSeconds(d).rounded()))
                }
                if let tr = (try? await asset.loadTracks(withMediaType: .video))?.first,
                   let nat = try? await tr.load(.naturalSize),
                   let t = try? await tr.load(.preferredTransform) {
                    let r = CGRect(origin: .zero, size: nat).applying(t)
                    w = max(1, Int(abs(r.width)))
                    h = max(1, Int(abs(r.height)))
                }
                await tg.sendVideoFile(chatId: chatId, path: tmp.path, width: w, height: h, duration: dur)
            } else if let data = try? await item.loadTransferable(type: Data.self),
                      let uiImg = UIImage(data: data) {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("send_\(UUID().uuidString).jpg")
                let jpg = uiImg.jpegData(compressionQuality: 0.85) ?? data
                try? jpg.write(to: tmp)
                await tg.sendPhotoFile(
                    chatId: chatId,
                    path: tmp.path,
                    width: Int(uiImg.size.width),
                    height: Int(uiImg.size.height)
                )
            }
        }
    }
}

private struct MessageBubbleRow: View {
    @ObservedObject var tg: TelegramService
    let chat: Chat?
    let msg: DisplayMessage
    let playingVoiceId: Int64?
    let onPlayVoice: (String) -> Void
    let onReply: () -> Void
    let onEdit: () -> Void
    let onShowHistory: () -> Void
    let onOpenImage: (UIImage) -> Void
    let onOpenVideo: (URL) -> Void
    let onShareFile: (URL) -> Void
    let onReact: (String, Bool) -> Void
    let onDelete: (Bool) -> Void

    var body: some View {
        let radius = CGFloat(tg.config.bubbleRadius)
        let activePath = msg.rescuedPath ?? msg.localPath
        let isSticker = msg.mediaKind == "sticker"

        HStack {
            if msg.isOutgoing && !msg.isChannelPost { Spacer(minLength: 48) }

            VStack(alignment: .leading, spacing: 5) {
                if !msg.isOutgoing && !msg.isChannelPost {
                    Text(msg.senderName)
                        .font(.caption.bold())
                        .foregroundColor(tg.config.accentColor)
                } else if msg.isChannelPost {
                    Text(chat?.title ?? msg.senderName)
                        .font(.caption.bold())
                        .foregroundColor(tg.config.accentColor)
                }

                if msg.isDeleted {
                    HStack(spacing: 4) {
                        Image(systemName: "trash.slash.fill")
                        Text("Удалено • Сохранено AyuMod")
                    }
                    .font(.caption2.bold())
                    .foregroundColor(.red)
                }

                if msg.wasTtl {
                    HStack(spacing: 4) {
                        Image(systemName: "timer")
                        Text("TTL / Защита • Сохранено")
                    }
                    .font(.caption2.bold())
                    .foregroundColor(.orange)
                }

                if let rSender = msg.replyToSender, let rText = msg.replyToText {
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(tg.config.accentColor)
                            .frame(width: 2.5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rSender)
                                .font(.caption2.bold())
                                .foregroundColor(tg.config.accentColor)
                            Text(rText)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }

                mediaContentView(activePath: activePath, radius: radius)

                if !msg.text.isEmpty {
                    Text(msg.text)
                        .font(.system(size: tg.config.fontSize))
                        .foregroundColor(msg.isOutgoing ? tg.config.outgoingTextColor : tg.config.incomingTextColor)
                }

                if !msg.reactions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(msg.reactions) { r in
                            Button {
                                onReact(r.emoji, r.isChosen)
                            } label: {
                                HStack(spacing: 3) {
                                    Text(r.emoji).font(.caption)
                                    Text("\(r.count)").font(.caption2.bold())
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    r.isChosen ? tg.config.accentColor.opacity(0.35) : Color.white.opacity(0.1),
                                    in: Capsule()
                                )
                                .foregroundColor(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }

                HStack(spacing: 6) {
                    if !msg.edits.isEmpty {
                        Button {
                            onShowHistory()
                        } label: {
                            Text("изм. (\(msg.edits.count))")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(tg.config.accentColor)
                        }
                    } else if msg.editDate > 0 {
                        Text("изм.")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.55))
                    }

                    Spacer(minLength: 8)

                    if msg.viewCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "eye")
                            Text(formatViews(msg.viewCount))
                        }
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                    }

                    Text(formatTime(msg.date))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.65))

                    if msg.isOutgoing && !msg.isChannelPost {
                        let isRead = (chat?.lastReadOutboxMessageId ?? 0) >= msg.id
                        Image(systemName: isRead ? "checkmark.circle.fill" : "checkmark")
                            .font(.caption2)
                            .foregroundColor(tg.config.accentColor)
                    }
                }
            }
            .padding(.horizontal, isSticker ? 4 : 12)
            .padding(.vertical, isSticker ? 4 : 8)
            .background(
                Group {
                    if isSticker {
                        Color.clear
                    } else if msg.isOutgoing && !msg.isChannelPost {
                        LinearGradient(
                            colors: [tg.config.outgoingTopColor, tg.config.outgoingBottomColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .opacity(tg.config.bubbleGlassOpacity)
                    } else {
                        tg.config.incomingBgColor.opacity(tg.config.bubbleGlassOpacity)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                Group {
                    if !isSticker {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(
                                msg.isDeleted ? Color.red.opacity(0.85) : Color.white.opacity(0.08),
                                style: StrokeStyle(lineWidth: msg.isDeleted ? 1.5 : 0.6, dash: msg.isDeleted ? [5, 3] : [])
                            )
                    }
                }
            )
            .contextMenu {
                if !msg.isChannelPost || chat != nil {
                    Button { onReply() } label: { Label("Ответить", systemImage: "arrowshape.turn.up.left") }
                }
                if !msg.text.isEmpty {
                    Button { UIPasteboard.general.string = msg.text } label: { Label("Копировать", systemImage: "doc.on.doc") }
                }
                if msg.isOutgoing && msg.mediaKind == "none" && !msg.isDeleted {
                    Button { onEdit() } label: { Label("Изменить", systemImage: "pencil") }
                }
                if let activePath, FileManager.default.fileExists(atPath: activePath) {
                    Button {
                        onShareFile(URL(fileURLWithPath: activePath))
                    } label: {
                        Label("Сохранить / Поделиться", systemImage: "square.and.arrow.up")
                    }
                }
                Menu("Реакция") {
                    ForEach(["❤️", "👍", "🔥", "😂", "👏", "🤯"], id: \.self) { emoji in
                        Button(emoji) {
                            let chosen = msg.reactions.first(where: { $0.emoji == emoji })?.isChosen ?? false
                            onReact(emoji, chosen)
                        }
                    }
                }
                if !msg.edits.isEmpty {
                    Button { onShowHistory() } label: {
                        Label("История правок (\(msg.edits.count))", systemImage: "clock.arrow.circlepath")
                    }
                }
                if msg.isOutgoing {
                    Button(role: .destructive) { onDelete(true) } label: {
                        Label("Удалить у всех", systemImage: "trash")
                    }
                }
            }

            if !msg.isOutgoing && !msg.isChannelPost { Spacer(minLength: 48) }
        }
    }

    @ViewBuilder
    private func mediaContentView(activePath: String?, radius: CGFloat) -> some View {
        switch msg.mediaKind {
        case "sticker":
            TelegramStickerView(
                localPath: activePath ?? msg.thumbPath,
                format: activePath != nil ? msg.stickerFormat : "webp",
                fallbackEmoji: msg.stickerEmoji,
                size: 148,
                speed: tg.config.animSpeed
            )

        case "photo":
            if let path = activePath, let img = UIImage(contentsOfFile: path) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: 250, maxHeight: 290)
                    .clipShape(RoundedRectangle(cornerRadius: max(6, radius - 4)))
                    .onTapGesture { onOpenImage(img) }
            } else if let tp = msg.thumbPath, let img = UIImage(contentsOfFile: tp) {
                ZStack {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: 250, maxHeight: 240)
                        .blur(radius: 5)
                    ProgressView().tint(.white)
                }
                .clipShape(RoundedRectangle(cornerRadius: max(6, radius - 4)))
            } else {
                ProgressView("Загрузка фото...")
                    .font(.caption)
                    .padding(16)
            }

        case "video", "video_note", "animation":
            ZStack {
                if let tp = msg.thumbPath, let img = UIImage(contentsOfFile: tp) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: msg.mediaKind == "video_note" ? 190 : 250,
                               maxHeight: msg.mediaKind == "video_note" ? 190 : 220)
                } else {
                    Color.black.opacity(0.35)
                        .frame(width: 210, height: 140)
                }

                if let path = activePath {
                    Button {
                        onOpenVideo(URL(fileURLWithPath: path))
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 46))
                            .foregroundColor(.white)
                            .shadow(radius: 4)
                    }
                } else {
                    ProgressView().tint(.white)
                }
            }
            .clipShape(
                msg.mediaKind == "video_note"
                    ? AnyShape(Circle())
                    : AnyShape(RoundedRectangle(cornerRadius: max(6, radius - 4)))
            )

        case "voice", "audio":
            HStack(spacing: 10) {
                if let path = activePath {
                    Button {
                        onPlayVoice(path)
                    } label: {
                        Image(systemName: playingVoiceId == msg.id ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 34))
                            .foregroundColor(tg.config.accentColor)
                    }
                } else {
                    ProgressView().tint(tg.config.accentColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(msg.mediaKind == "voice" ? "Голосовое сообщение" : (msg.fileName.isEmpty ? "Аудио" : msg.fileName))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                    Text(formatDuration(msg.mediaDuration))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .padding(.vertical, 4)

        case "document":
            HStack(spacing: 10) {
                Image(systemName: "doc.fill")
                    .font(.title2)
                    .foregroundColor(tg.config.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(msg.fileName.isEmpty ? "Файл" : msg.fileName)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if let path = activePath {
                        Button("Открыть / Сохранить") {
                            onShareFile(URL(fileURLWithPath: path))
                        }
                        .font(.caption.bold())
                        .foregroundColor(tg.config.accentColor)
                    } else {
                        Text("Загрузка...")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)

        default:
            EmptyView()
        }
    }

    private func formatTime(_ ts: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Foundation.Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    private func formatDuration(_ sec: Int) -> String {
        String(format: "%d:%02d", sec / 60, sec % 60)
    }

    private func formatViews(_ v: Int) -> String {
        if v >= 1_000_000 { return String(format: "%.1fM", Double(v) / 1_000_000.0) }
        if v >= 1_000 { return String(format: "%.1fK", Double(v) / 1_000.0) }
        return "\(v)"
    }
}

private struct ChatInfoSheet: View {
    @ObservedObject var tg: TelegramService
    let chatId: Int64
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chat = tg.chats[chatId]
        let muted = chat.map { tg.isChatMuted($0) } ?? false

        NavigationStack {
            List {
                if let chat {
                    Section {
                        HStack(spacing: 14) {
                            ChatAvatarView(
                                title: chat.title,
                                fileId: chat.photo?.small.id,
                                filePath: chat.photo.flatMap { tg.filePaths[$0.small.id] },
                                accent: tg.config.accentColor,
                                size: 62,
                                cornerRadius: 62 * CGFloat(tg.config.avatarRadiusRatio)
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(chat.title)
                                    .font(.title3.bold())
                                Text(tg.chatSubtitle(chat))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    Section {
                        Button {
                            Task { await tg.toggleChatMute(chatId) }
                        } label: {
                            Label(
                                muted ? "Включить уведомления" : "Выключить уведомления",
                                systemImage: muted ? "bell.fill" : "bell.slash.fill"
                            )
                        }
                        if tg.config.ghostDontReadMessages {
                            Button {
                                Task { await tg.markChatReadNow(chatId) }
                            } label: {
                                Label("Отметить все прочитанными", systemImage: "eye")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Информация")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct EditHistorySheet: View {
    let msg: DisplayMessage
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Текущая версия") {
                    Text(msg.text)
                }
                Section("История изменений") {
                    ForEach(msg.edits.reversed()) { edit in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(edit.previousText)
                                .font(.body)
                            Text(Foundation.Date(timeIntervalSince1970: TimeInterval(edit.timestamp)), style: .time)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("История правок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundColor(accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct VideoPlayerSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        let p = AVPlayer(url: url)
        vc.player = p
        p.play()
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}
}

private struct ShareFileSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
