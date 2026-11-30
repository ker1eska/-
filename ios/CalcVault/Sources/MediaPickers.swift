import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ImportedPickResult {
    let importedCount: Int
    let assetIdentifiers: [String]
}

struct PhotoLibraryPicker: UIViewControllerRepresentable {
    let engine: CalcVaultEngine
    let targetAlbumId: String?
    let onImporting: (Bool) -> Void
    let onComplete: (ImportedPickResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 0
        config.filter = .any(of: [.images, .videos])
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PhotoLibraryPicker

        init(_ parent: PhotoLibraryPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            let onImporting = parent.onImporting
            let onComplete = parent.onComplete
            let engine = parent.engine
            let albumId = parent.targetAlbumId

            guard !results.isEmpty else {
                onComplete(ImportedPickResult(importedCount: 0, assetIdentifiers: []))
                return
            }
            onImporting(true)

            Task {
                var importedCount = 0
                var assetIds: [String] = []
                for result in results {
                    if let ok = await importProvider(
                        result.itemProvider,
                        engine: engine,
                        albumId: albumId
                    ), ok {
                        importedCount += 1
                        if let aid = result.assetIdentifier {
                            assetIds.append(aid)
                        }
                    }
                }
                await MainActor.run {
                    onImporting(false)
                    onComplete(ImportedPickResult(importedCount: importedCount, assetIdentifiers: assetIds))
                }
            }
        }
    }
}

struct DocumentMediaPicker: UIViewControllerRepresentable {
    let engine: CalcVaultEngine
    let targetAlbumId: String?
    let onImporting: (Bool) -> Void
    let onComplete: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image, .movie], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentMediaPicker

        init(_ parent: DocumentMediaPicker) {
            self.parent = parent
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onComplete(0)
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let onImporting = parent.onImporting
            let onComplete = parent.onComplete
            let engine = parent.engine
            let albumId = parent.targetAlbumId

            guard !urls.isEmpty else {
                onComplete(0)
                return
            }
            onImporting(true)
            Task {
                var count = 0
                for url in urls {
                    let isVideo = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .movie)) ?? false
                    if await importLocalURL(url, isVideo: isVideo, engine: engine, albumId: albumId) {
                        count += 1
                    }
                    try? FileManager.default.removeItem(at: url)
                }
                await MainActor.run {
                    onImporting(false)
                    onComplete(count)
                }
            }
        }
    }
}

private func importProvider(
    _ provider: NSItemProvider,
    engine: CalcVaultEngine,
    albumId: String?
) async -> Bool? {
    let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
    let typeId = isVideo
        ? UTType.movie.identifier
        : (provider.registeredTypeIdentifiers.first ?? UTType.image.identifier)

    let copiedURL: URL? = await withCheckedContinuation { cont in
        provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, _ in
            guard let url else {
                cont.resume(returning: nil)
                return
            }
            let ext = url.pathExtension.isEmpty ? (isVideo ? "mov" : "jpg") : url.pathExtension
            let tempCopy = FileManager.default.temporaryDirectory
                .appendingPathComponent("imp_\(UUID().uuidString).\(ext)")
            do {
                try FileManager.default.copyItem(at: url, to: tempCopy)
                cont.resume(returning: tempCopy)
            } catch {
                cont.resume(returning: nil)
            }
        }
    }

    guard let tempURL = copiedURL else { return false }
    defer { try? FileManager.default.removeItem(at: tempURL) }
    return await importLocalURL(tempURL, isVideo: isVideo, engine: engine, albumId: albumId)
}

private func importLocalURL(
    _ fileURL: URL,
    isVideo: Bool,
    engine: CalcVaultEngine,
    albumId: String?
) async -> Bool {
    let ext = fileURL.pathExtension.lowercased()
    let mime = mimeForExtension(ext, isVideo: isVideo)
    let originalName = fileURL.lastPathComponent

    var width: UInt32 = 0
    var height: UInt32 = 0
    var durationMs: UInt64 = 0
    var thumbTempURL: URL?

    if isVideo {
        let asset = AVURLAsset(url: fileURL)
        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            if secs.isFinite && secs > 0 {
                durationMs = UInt64(secs * 1000.0)
            }
        }
        if let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first {
            if let natural = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let rect = CGRect(origin: .zero, size: natural).applying(transform)
                width = UInt32(abs(rect.width).rounded())
                height = UInt32(abs(rect.height).rounded())
            }
        }

        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        if let (cgImg, _) = try? await gen.image(at: CMTime(seconds: 0.15, preferredTimescale: 600)) {
            let uiImg = UIImage(cgImage: cgImg)
            if let jpgData = uiImg.jpegData(compressionQuality: 0.82) {
                let tUrl = FileManager.default.temporaryDirectory.appendingPathComponent("th_\(UUID().uuidString).jpg")
                try? jpgData.write(to: tUrl)
                thumbTempURL = tUrl
            }
        }
    } else if let img = UIImage(contentsOfFile: fileURL.path) {
        if let cg = img.cgImage {
            width = UInt32(cg.width)
            height = UInt32(cg.height)
        }
        // Generate JPEG thumbnail in UIKit so HEIC/WebP/RAW photos always have crisp fast previews
        let maxDim: CGFloat = 420
        let scale = min(1.0, maxDim / max(img.size.width, img.size.height))
        let targetSize = CGSize(width: max(1, img.size.width * scale), height: max(1, img.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let scaled = renderer.image { _ in
            img.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        if let jpgData = scaled.jpegData(compressionQuality: 0.82) {
            let tUrl = FileManager.default.temporaryDirectory.appendingPathComponent("th_\(UUID().uuidString).jpg")
            try? jpgData.write(to: tUrl)
            thumbTempURL = tUrl
        }
    }

    defer {
        if let thumbTempURL {
            try? FileManager.default.removeItem(at: thumbTempURL)
        }
    }

    let imported = await engine.importFile(
        srcPath: fileURL.path,
        thumbPath: thumbTempURL?.path,
        mediaType: isVideo ? .video : .photo,
        mime: mime,
        originalName: originalName,
        width: width,
        height: height,
        durationMs: durationMs,
        albumId: albumId
    )
    return imported != nil
}

private func mimeForExtension(_ ext: String, isVideo: Bool) -> String {
    switch ext {
    case "jpg", "jpeg": return "image/jpeg"
    case "png": return "image/png"
    case "heic": return "image/heic"
    case "heif": return "image/heif"
    case "gif": return "image/gif"
    case "webp": return "image/webp"
    case "mov": return "video/quicktime"
    case "mp4", "m4v": return "video/mp4"
    default: return isVideo ? "video/mp4" : "image/jpeg"
    }
}

func deleteAssetsFromApplePhotos(_ identifiers: [String]) {
    guard !identifiers.isEmpty else { return }
    let fetch = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
    guard fetch.count > 0 else { return }
    PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.deleteAssets(fetch)
    }, completionHandler: nil)
}
