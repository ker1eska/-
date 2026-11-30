import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import TDLibKit
import UIKit
import UniformTypeIdentifiers

struct ChatRoomView: View {
    @ObservedObject var tg: TelegramService
    let chatId: Int64

    @State private var draft = ""
    @State private var replyToMsg: DisplayMessage?
    @State private var editingHistoryMsg: DisplayMessage?
    @State private var mediaPickerItems: [PhotosPickerItem] = []
    @State private var previewImage: UIImage?
    @State private var previewVideoURL: URL?

    private var chatTitle: String {
        tg.chats[chatId]?.title ?? "Чат"
    }

    private var messages: [DisplayMessage] {
        tg.displayMessages(for: chatId)
    }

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
                        LazyVStack(spacing: 8) {
                            ForEach(messages) { msg in
                                MessageBubbleRow(
                                    tg: tg,
                                    msg: msg,
                                    onReply: { replyToMsg = msg },
                                    onShowHistory: { editingHistoryMsg = msg },
                                    onOpenImage: { img in previewImage = img },
                                    onOpenVideo: { url in previewVideoURL = url },
                                    onDelete: { forAll in
                                        Task { await tg.deleteMessage(chatId: chatId, messageId: msg.id, forAll: forAll) }
                                    }
                                )
                                .id(msg.id)
                                .transition(tg.config.messageTransition)
                            }
                        }
                        .padding(.horizontal, 12)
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

                if let replyToMsg {
                    HStack {
                        Rectangle()
                            .fill(tg.config.accentColor)
                            .frame(width: 3, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(replyToMsg.senderName)
                                .font(.caption.bold())
                                .foregroundColor(tg.config.accentColor)
                            Text(replyToMsg.text)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            self.replyToMsg = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.45))
                }

                composerBar
            }
        }
        .navigationTitle(chatTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 10) {
                    if tg.config.ghostDontReadMessages {
                        Button {
                            Task { await tg.markChatReadNow(chatId) }
                        } label: {
                            Label("Прочитать", systemImage: "eye")
                                .font(.caption)
                        }
                        .tint(tg.config.accentColor)
                    }
                }
            }
        }
        .task {
            await tg.openChatRoom(chatId)
        }
        .onDisappear {
            tg.closeChatRoom(chatId)
        }
        .sheet(item: $editingHistoryMsg) { msg in
            EditHistorySheet(msg: msg, accent: tg.config.accentColor)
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
                VideoPlayerSheet(url: previewVideoURL) {
                    self.previewVideoURL = nil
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

    private var composerBar: some View {
        HStack(spacing: 10) {
            PhotosPicker(
                selection: $mediaPickerItems,
                maxSelectionCount: 5,
                matching: .any(of: [.images, .videos])
            ) {
                Image(systemName: "paperclip")
                    .font(.title3)
                    .foregroundColor(tg.config.accentColor)
            }

            TextField(
                tg.config.ghostDontSendTyping ? "Сообщение (👻 тихий ввод)" : "Сообщение...",
                text: $draft,
                axis: .vertical
            )
            .lineLimit(1...5)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
            .onChange(of: draft) { _, newVal in
                if !newVal.isEmpty {
                    tg.notifyTypingIfAllowed(chatId)
                }
            }

            Button {
                let text = draft
                let reply = replyToMsg?.id
                draft = ""
                replyToMsg = nil
                Task {
                    await tg.sendTextMessage(chatId: chatId, text: text, replyToId: reply)
                }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundColor(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .gray : tg.config.accentColor)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func handlePickedMedia(_ items: [PhotosPickerItem]) async {
        for item in items {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }),
               let data = try? await item.loadTransferable(type: Data.self) {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("send_\(UUID().uuidString).mp4")
                try? data.write(to: tmp)
                await tg.sendVideoFile(chatId: chatId, path: tmp.path, width: 720, height: 1280, duration: 1)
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
    let msg: DisplayMessage
    let onReply: () -> Void
    let onShowHistory: () -> Void
    let onOpenImage: (UIImage) -> Void
    let onOpenVideo: (URL) -> Void
    let onDelete: (Bool) -> Void

    var body: some View {
        let radius = CGFloat(tg.config.bubbleRadius)
        let activeMediaPath = msg.rescuedPath ?? msg.localPath

        HStack {
            if msg.isOutgoing { Spacer(minLength: 52) }

            VStack(alignment: .leading, spacing: 5) {
                if !msg.isOutgoing {
                    Text(msg.senderName)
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
                        Text("TTL / Защищённое медиа сохранено")
                    }
                    .font(.caption2.bold())
                    .foregroundColor(.orange)
                }

                if msg.mediaKind == "photo", let path = activeMediaPath, let img = UIImage(contentsOfFile: path) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: 230, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: max(6, radius - 4)))
                        .onTapGesture { onOpenImage(img) }
                } else if (msg.mediaKind == "video" || msg.mediaKind == "video_note"), let path = activeMediaPath {
                    Button {
                        onOpenVideo(URL(fileURLWithPath: path))
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                            Text(msg.mediaKind == "video_note" ? "Воспроизвести кружок" : "Воспроизвести видео")
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .foregroundColor(.white)
                }

                if !msg.text.isEmpty {
                    Text(msg.text)
                        .font(.system(size: tg.config.fontSize))
                        .foregroundColor(msg.isOutgoing ? tg.config.outgoingTextColor : tg.config.incomingTextColor)
                }

                HStack(spacing: 6) {
                    if !msg.edits.isEmpty {
                        Button {
                            onShowHistory()
                        } label: {
                            Text("✏️ правки (\(msg.edits.count))")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(tg.config.accentColor)
                        }
                    } else if msg.editDate > 0 {
                        Text("изм.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(formatTime(msg.date))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.65))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Group {
                    if msg.isOutgoing {
                        LinearGradient(
                            colors: [tg.config.outgoingTopColor, tg.config.outgoingBottomColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    } else {
                        tg.config.incomingBgColor
                    }
                }
                .opacity(tg.config.bubbleGlassOpacity)
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(
                        msg.isDeleted ? Color.red.opacity(0.85) : Color.white.opacity(0.08),
                        style: StrokeStyle(lineWidth: msg.isDeleted ? 1.5 : 0.6, dash: msg.isDeleted ? [5, 3] : [])
                    )
            )
            .contextMenu {
                Button {
                    onReply()
                } label: {
                    Label("Ответить", systemImage: "arrowshape.turn.up.left")
                }
                Button {
                    UIPasteboard.general.string = msg.text
                } label: {
                    Label("Копировать текст", systemImage: "doc.on.doc")
                }
                if !msg.edits.isEmpty {
                    Button {
                        onShowHistory()
                    } label: {
                        Label("История правок (\(msg.edits.count))", systemImage: "clock.arrow.circlepath")
                    }
                }
                if msg.isOutgoing {
                    Button(role: .destructive) {
                        onDelete(true)
                    } label: {
                        Label("Удалить у всех", systemImage: "trash")
                    }
                }
            }

            if !msg.isOutgoing { Spacer(minLength: 52) }
        }
    }

    private func formatTime(_ ts: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Foundation.Date(timeIntervalSince1970: TimeInterval(ts)))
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
    let onDismiss: () -> Void

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        let p = AVPlayer(url: url)
        vc.player = p
        p.play()
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}
}
