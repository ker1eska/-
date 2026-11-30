import SwiftUI
import UIKit

private enum ArchiveFilter: String, CaseIterable {
    case all = "Все"
    case deleted = "Удалённые"
    case edits = "Правки"
    case ttl = "TTL Медиа"
}

struct DeletedArchiveView: View {
    @ObservedObject var tg: TelegramService
    @State private var filter: ArchiveFilter = .all
    @State private var showClearConfirm = false

    private var items: [ArchivedMessageModel] {
        tg.rescuedArchive.filter { item in
            switch filter {
            case .all: return true
            case .deleted: return item.isDeleted
            case .edits: return !item.edits.isEmpty
            case .ttl: return item.wasTtl || item.savedMediaPath != nil
            }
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
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ArchiveFilter.allCases, id: \.self) { tab in
                                Button {
                                    withAnimation(tg.config.springAnimation) { filter = tab }
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(filter == tab ? tg.config.accentColor : Color.white.opacity(0.08), in: Capsule())
                                        .foregroundColor(filter == tab ? .black : .white)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }

                    if items.isEmpty {
                        Spacer()
                        VStack(spacing: 10) {
                            Image(systemName: "shield.lefthalf.filled")
                                .font(.system(size: 44))
                                .foregroundColor(tg.config.accentColor)
                            Text("Локальный архив пуст")
                                .font(.headline)
                            Text("Удалённые собеседниками сообщения, правки и TTL-медиа автоматически попадут сюда.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 36)
                        }
                        Spacer()
                    } else {
                        List(items) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(tg.chats[item.chatId]?.title ?? item.senderName)
                                        .font(.caption.bold())
                                        .foregroundColor(tg.config.accentColor)
                                    Spacer()
                                    if item.isDeleted {
                                        Text("УДАЛЕНО")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.25), in: Capsule())
                                            .foregroundColor(.red)
                                    }
                                    if item.wasTtl {
                                        Text("TTL")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.25), in: Capsule())
                                            .foregroundColor(.orange)
                                    }
                                }

                                if let path = item.savedMediaPath, let img = UIImage(contentsOfFile: path) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(maxHeight: 160)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }

                                Text(item.text)
                                    .font(.subheadline)
                                    .foregroundColor(.white)

                                if !item.edits.isEmpty {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(item.edits) { ed in
                                            Text("Было: \(ed.previousText)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .listRowBackground(Color.white.opacity(0.04))
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            .navigationTitle("Анти-удаление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }
                }
            }
            .confirmationDialog("Очистить локальный архив?", isPresented: $showClearConfirm) {
                Button("Очистить всё", role: .destructive) {
                    tg.archiveEngine.clearArchive()
                    tg.refreshRescuedArchive()
                }
                Button("Отмена", role: .cancel) {}
            }
            .onAppear {
                tg.refreshRescuedArchive()
            }
        }
    }
}
