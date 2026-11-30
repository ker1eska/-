import SwiftUI
import UIKit

final class ThumbnailMemoryCache {
    static let shared = ThumbnailMemoryCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 300
    }

    func get(_ id: String) -> UIImage? {
        cache.object(forKey: id as NSString)
    }

    func set(_ id: String, image: UIImage) {
        cache.setObject(image, forKey: id as NSString)
    }

    func clear() {
        cache.removeAllObjects()
    }
}

private enum VaultFilter: Hashable {
    case all
    case photos
    case videos
    case favorites
    case album(String)
}

struct VaultView: View {
    let engine: CalcVaultEngine
    let onLock: () -> Void

    @State private var index: VaultIndexModel = .empty
    @State private var filter: VaultFilter = .all
    @State private var showPhotoPicker = false
    @State private var showFilePicker = false
    @State private var showSettings = false
    @State private var showNewAlbumAlert = false
    @State private var newAlbumName = ""
    @State private var isImporting = false
    @State private var selectedItem: MediaItemModel?
    @State private var pendingDeleteAssetIds: [String] = []
    @State private var showDeleteOriginalsPrompt = false

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    private var filteredItems: [MediaItemModel] {
        switch filter {
        case .all:
            return index.items
        case .photos:
            return index.items.filter { $0.mediaType == .photo }
        case .videos:
            return index.items.filter { $0.mediaType == .video }
        case .favorites:
            return index.items.filter { $0.favorite }
        case .album(let albumId):
            return index.items.filter { $0.albumId == albumId }
        }
    }

    private var activeAlbumTargetId: String? {
        if case .album(let id) = filter { return id }
        return nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    filterStrip

                    if filteredItems.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 46, weight: .light))
                                .foregroundColor(.orange)
                            Text("No Hidden Media Here")
                                .font(.headline)
                                .foregroundColor(.white)
                            Text("Tap + to encrypt photos and videos inside the vault.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 36)
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 2) {
                                ForEach(filteredItems) { item in
                                    VaultThumbnailTile(engine: engine, item: item)
                                        .onTapGesture {
                                            selectedItem = item
                                        }
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                }

                if isImporting {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(.orange).scaleEffect(1.3)
                        Text("Encrypting media...")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white)
                    }
                    .padding(24)
                    .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .navigationTitle("Media Vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        ThumbnailMemoryCache.shared.clear()
                        onLock()
                    } label: {
                        Label("Lock", systemImage: "lock.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .tint(.orange)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showPhotoPicker = true
                        } label: {
                            Label("Import from Photos", systemImage: "photo.on.rectangle")
                        }
                        Button {
                            showFilePicker = true
                        } label: {
                            Label("Import from Files", systemImage: "folder")
                        }
                        Divider()
                        Button {
                            newAlbumName = ""
                            showNewAlbumAlert = true
                        } label: {
                            Label("New Album", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundColor(.orange)
                    }

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .foregroundColor(.white)
                    }
                }
            }
            .sheet(isPresented: $showPhotoPicker) {
                PhotoLibraryPicker(
                    engine: engine,
                    targetAlbumId: activeAlbumTargetId,
                    onImporting: { isImporting = $0 },
                    onComplete: { result in
                        reloadIndex()
                        if !result.assetIdentifiers.isEmpty {
                            pendingDeleteAssetIds = result.assetIdentifiers
                            showDeleteOriginalsPrompt = true
                        }
                    }
                )
            }
            .sheet(isPresented: $showFilePicker) {
                DocumentMediaPicker(
                    engine: engine,
                    targetAlbumId: activeAlbumTargetId,
                    onImporting: { isImporting = $0 },
                    onComplete: { _ in reloadIndex() }
                )
            }
            .sheet(isPresented: $showSettings) {
                VaultSettingsView(engine: engine)
            }
            .fullScreenCover(item: $selectedItem) { item in
                VaultMediaViewer(
                    engine: engine,
                    items: filteredItems,
                    albums: index.albums,
                    currentItem: item,
                    onRefresh: reloadIndex,
                    onClose: { selectedItem = nil }
                )
            }
            .alert("New Album", isPresented: $showNewAlbumAlert) {
                TextField("Album name", text: $newAlbumName)
                Button("Create") {
                    let trimmed = newAlbumName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    Task {
                        if let alb = await engine.createAlbum(name: trimmed) {
                            await MainActor.run {
                                reloadIndex()
                                filter = .album(alb.id)
                            }
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Remove Originals from Photos?", isPresented: $showDeleteOriginalsPrompt) {
                Button("Delete Originals", role: .destructive) {
                    deleteAssetsFromApplePhotos(pendingDeleteAssetIds)
                    pendingDeleteAssetIds = []
                }
                Button("Keep in Photos", role: .cancel) {
                    pendingDeleteAssetIds = []
                }
            } message: {
                Text("Media is safely encrypted in your vault. Would you also like to delete the originals from Apple Photos?")
            }
            .onAppear {
                reloadIndex()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip("All", selected: filter == .all) { filter = .all }
                filterChip("Photos", selected: filter == .photos) { filter = .photos }
                filterChip("Videos", selected: filter == .videos) { filter = .videos }
                filterChip("Favorites", selected: filter == .favorites) { filter = .favorites }

                ForEach(index.albums) { album in
                    filterChip(album.name, selected: filter == .album(album.id)) {
                        filter = .album(album.id)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(Color(white: 0.08))
    }

    private func filterChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(selected ? .black : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? Color.orange : Color(white: 0.18), in: Capsule())
        }
    }

    private func reloadIndex() {
        index = engine.listIndex()
    }
}

private struct VaultThumbnailTile: View {
    let engine: CalcVaultEngine
    let item: MediaItemModel

    @State private var thumbImage: UIImage?

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width
            ZStack(alignment: .bottomTrailing) {
                Color(white: 0.12)

                if let thumbImage {
                    Image(uiImage: thumbImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: side, height: side)
                        .clipped()
                } else if item.mediaType == .video {
                    Image(systemName: "video.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                        .frame(width: side, height: side)
                }

                if item.favorite {
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundColor(.white)
                                .shadow(radius: 2)
                                .padding(5)
                            Spacer()
                        }
                    }
                }

                if item.mediaType == .video {
                    Text(formatDuration(item.durationMs))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                        .padding(5)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: item.id) {
            if let cached = ThumbnailMemoryCache.shared.get(item.id) {
                thumbImage = cached
                return
            }
            if let data = await engine.readBlob(itemId: item.id, preferThumb: true),
               let img = UIImage(data: data) {
                ThumbnailMemoryCache.shared.set(item.id, image: img)
                thumbImage = img
            }
        }
    }

    private func formatDuration(_ ms: UInt64) -> String {
        let totalSec = Int(ms / 1000)
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

private struct VaultSettingsView: View {
    let engine: CalcVaultEngine
    @Environment(\.dismiss) private var dismiss

    @State private var settings: VaultSettingsModel?
    @State private var triggerMode: TriggerModeModel = .immediate
    @State private var oldPin = ""
    @State private var newPin = ""
    @State private var confirmPin = ""
    @State private var statusMessage: String?
    @State private var isError = false

    var body: some View {
        NavigationStack {
            Form {
                if let settings {
                    Section("Encrypted Storage") {
                        LabeledContent("Hidden Items", value: "\(settings.itemCount)")
                        LabeledContent("Albums", value: "\(settings.albumCount)")
                        LabeledContent("Protected Size", value: ByteCountFormatter.string(fromByteCount: Int64(settings.totalBytes), countStyle: .file))
                        LabeledContent("Encryption", value: "XChaCha20-Poly1305 + Argon2id")
                    }
                }

                Section("Calculator Unlock Mode") {
                    Picker("Trigger", selection: $triggerMode) {
                        Text("Immediate (on last digit)").tag(TriggerModeModel.immediate)
                        Text("After pressing =").tag(TriggerModeModel.onEquals)
                    }
                    .onChange(of: triggerMode) { _, newValue in
                        Task {
                            _ = await engine.setTriggerMode(newValue)
                            settings = engine.settings()
                        }
                    }
                }

                Section("Change Secret PIN (4–9 digits)") {
                    SecureField("Current PIN", text: $oldPin)
                        .keyboardType(.numberPad)
                    SecureField("New PIN", text: $newPin)
                        .keyboardType(.numberPad)
                    SecureField("Confirm New PIN", text: $confirmPin)
                        .keyboardType(.numberPad)

                    Button("Update PIN") {
                        guard newPin == confirmPin else {
                            statusMessage = "New PINs do not match"
                            isError = true
                            return
                        }
                        Task {
                            let res = await engine.changePin(oldPin: oldPin, newPin: newPin)
                            await MainActor.run {
                                switch res {
                                case .success:
                                    statusMessage = "PIN updated successfully"
                                    isError = false
                                    oldPin = ""
                                    newPin = ""
                                    confirmPin = ""
                                    settings = engine.settings()
                                case .failure(let err):
                                    statusMessage = err.localizedDescription
                                    isError = true
                                }
                            }
                        }
                    }
                    .foregroundColor(.orange)

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundColor(isError ? .red : .green)
                    }
                }
            }
            .navigationTitle("Vault Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.orange)
                }
            }
            .onAppear {
                settings = engine.settings()
                if let settings {
                    triggerMode = settings.triggerMode
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
