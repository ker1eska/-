import AVKit
import Photos
import SwiftUI
import UIKit

struct VaultMediaViewer: View {
    let engine: CalcVaultEngine
    let items: [MediaItemModel]
    let albums: [AlbumModel]
    @State var currentItem: MediaItemModel
    let onRefresh: () -> Void
    let onClose: () -> Void

    @State private var fullImage: UIImage?
    @State private var player: AVPlayer?
    @State private var showDeleteConfirm = false
    @State private var showAlbumSheet = false
    @State private var shareItem: ShareItem?
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if currentItem.mediaType == .video {
                    if let player {
                        NativeVideoPlayer(player: player)
                            .ignoresSafeArea(edges: .bottom)
                    } else {
                        ProgressView().tint(.white)
                    }
                } else {
                    if let fullImage {
                        ZoomableImageView(image: fullImage)
                            .ignoresSafeArea()
                    } else {
                        ProgressView().tint(.white)
                    }
                }

                if let statusBanner {
                    VStack {
                        Spacer()
                        Text(statusBanner)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 90)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.black.opacity(0.85), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        cleanupPlayback()
                        onClose()
                    }
                    .foregroundColor(.orange)
                }
                ToolbarItem(placement: .principal) {
                    Text(currentItem.originalName)
                        .font(.caption.weight(.medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        Task { await exportToPhotosOrShare() }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }

                    Spacer()

                    Button {
                        Task {
                            if let fav = await engine.toggleFavorite(itemId: currentItem.id) {
                                currentItem = MediaItemModel(
                                    id: currentItem.id,
                                    mediaType: currentItem.mediaType,
                                    mime: currentItem.mime,
                                    originalName: currentItem.originalName,
                                    createdAt: currentItem.createdAt,
                                    sizeBytes: currentItem.sizeBytes,
                                    width: currentItem.width,
                                    height: currentItem.height,
                                    durationMs: currentItem.durationMs,
                                    albumId: currentItem.albumId,
                                    favorite: fav
                                )
                                onRefresh()
                            }
                        }
                    } label: {
                        Image(systemName: currentItem.favorite ? "heart.fill" : "heart")
                            .foregroundColor(currentItem.favorite ? .red : .white)
                    }

                    Spacer()

                    if !albums.isEmpty {
                        Button {
                            showAlbumSheet = true
                        } label: {
                            Image(systemName: "folder")
                        }
                        Spacer()
                    }

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }
                }
            }
            .confirmationDialog("Delete from encrypted vault?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete Permanently", role: .destructive) {
                    Task {
                        cleanupPlayback()
                        _ = await engine.deleteItem(itemId: currentItem.id)
                        onRefresh()
                        onClose()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Move to Album", isPresented: $showAlbumSheet, titleVisibility: .visible) {
                Button("No Album (All Media)") {
                    Task {
                        _ = await engine.moveItem(itemId: currentItem.id, albumId: nil)
                        onRefresh()
                    }
                }
                ForEach(albums) { album in
                    Button(album.name) {
                        Task {
                            _ = await engine.moveItem(itemId: currentItem.id, albumId: album.id)
                            onRefresh()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(item: $shareItem, onDismiss: {
                if let shareItem {
                    try? FileManager.default.removeItem(at: shareItem.url)
                }
                shareItem = nil
            }) { item in
                ShareSheet(url: item.url)
            }
            .task {
                await loadContent()
            }
            .onDisappear {
                cleanupPlayback()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func loadContent() async {
        if currentItem.mediaType == .video {
            if let url = engine.streamURL(itemId: currentItem.id) {
                let p = AVPlayer(url: url)
                await MainActor.run {
                    self.player = p
                    p.play()
                }
            }
        } else {
            if let data = await engine.readBlob(itemId: currentItem.id, preferThumb: false),
               let img = UIImage(data: data) {
                await MainActor.run {
                    self.fullImage = img
                }
            }
        }
    }

    private func cleanupPlayback() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        if let shareItem {
            try? FileManager.default.removeItem(at: shareItem.url)
            self.shareItem = nil
        }
    }

    private func exportToPhotosOrShare() async {
        let ext = (currentItem.originalName as NSString).pathExtension
        let safeExt = ext.isEmpty ? (currentItem.mediaType == .video ? "mp4" : "jpg") : ext
        let tempDest = FileManager.default.temporaryDirectory
            .appendingPathComponent("exp_\(UUID().uuidString).\(safeExt)")
        let ok = await engine.exportFile(itemId: currentItem.id, destPath: tempDest.path)
        guard ok else { return }

        await MainActor.run {
            self.shareItem = ShareItem(url: tempDest)
        }
    }
}

private struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct NativeVideoPlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = false
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}

private struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.backgroundColor = .black
        scroll.minimumZoomScale = 1.0
        scroll.maximumZoomScale = 5.0
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.delegate = context.coordinator

        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(iv)
        NSLayoutConstraint.activate([
            iv.widthAnchor.constraint(equalTo: scroll.widthAnchor),
            iv.heightAnchor.constraint(equalTo: scroll.heightAnchor),
            iv.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        context.coordinator.imageView = iv

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        context.coordinator.scrollView = scroll
        return scroll
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                scrollView.setZoomScale(2.5, animated: true)
            }
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
