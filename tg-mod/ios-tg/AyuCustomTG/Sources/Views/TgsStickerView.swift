import Foundation
import Lottie
import SwiftUI
import UIKit

enum TgsDecoder {
    private static let cache = NSCache<NSString, LottieAnimation>()

    static func loadAnimation(fromFile path: String) -> LottieAnimation? {
        if let cached = cache.object(forKey: path as NSString) {
            return cached
        }
        guard let rawData = try? Data(contentsOf: URL(fileURLWithPath: path)), !rawData.isEmpty else {
            return nil
        }

        let jsonData: Data
        if rawData.count >= 2 && rawData[0] == 0x1F && rawData[1] == 0x8B {
            guard let unzipped = gunzip(rawData) else { return nil }
            jsonData = unzipped
        } else {
            jsonData = rawData
        }

        guard let anim = try? LottieAnimation.from(data: jsonData) else {
            return nil
        }
        cache.setObject(anim, forKey: path as NSString)
        return anim
    }

    static func gunzip(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        return data.withUnsafeBytes { rawBuf -> Data? in
            guard let base = rawBuf.bindMemory(to: Bytef.self).baseAddress else { return nil }
            var stream = z_stream()
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
            stream.avail_in = uInt(data.count)

            let initStatus = "1.2.12".withCString { ver in
                inflateInit2_(&stream, 15 + 32, ver, Int32(MemoryLayout<z_stream>.size))
            }
            guard initStatus == Z_OK else { return nil }
            defer { inflateEnd(&stream) }

            var out = Data()
            let chunkSize = 32 * 1024
            var buffer = [UInt8](repeating: 0, count: chunkSize)

            var status: Int32 = Z_OK
            repeat {
                stream.avail_out = uInt(chunkSize)
                status = buffer.withUnsafeMutableBytes { outBuf in
                    stream.next_out = outBuf.bindMemory(to: Bytef.self).baseAddress
                    return inflate(&stream, Z_NO_FLUSH)
                }
                if status == Z_STREAM_ERROR || status == Z_DATA_ERROR || status == Z_MEM_ERROR || status == Z_NEED_DICT {
                    return nil
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    out.append(contentsOf: buffer[0..<produced])
                }
            } while status != Z_STREAM_END

            return out
        }
    }
}

struct LottieTgsPlayerView: UIViewRepresentable {
    let filePath: String
    var speed: Double = 1.0
    var loop: Bool = true

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.clipsToBounds = false

        let lottie = LottieAnimationView()
        lottie.backgroundColor = .clear
        lottie.contentMode = .scaleAspectFit
        lottie.backgroundBehavior = .pauseAndRestore
        lottie.loopMode = loop ? .loop : .playOnce
        lottie.animationSpeed = CGFloat(max(0.25, speed))
        lottie.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(lottie)

        NSLayoutConstraint.activate([
            lottie.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            lottie.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            lottie.topAnchor.constraint(equalTo: container.topAnchor),
            lottie.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        context.coordinator.lottieView = lottie
        loadIntoView(lottie)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let lottie = context.coordinator.lottieView else { return }
        lottie.animationSpeed = CGFloat(max(0.25, speed))
        lottie.loopMode = loop ? .loop : .playOnce
        if context.coordinator.loadedPath != filePath {
            context.coordinator.loadedPath = filePath
            loadIntoView(lottie)
        } else if !lottie.isAnimationPlaying {
            lottie.play()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private func loadIntoView(_ lottie: LottieAnimationView) {
        let path = filePath
        DispatchQueue.global(qos: .userInitiated).async {
            let anim = TgsDecoder.loadAnimation(fromFile: path)
            DispatchQueue.main.async {
                lottie.animation = anim
                if anim != nil {
                    lottie.play()
                }
            }
        }
    }

    final class Coordinator {
        var loadedPath: String = ""
        weak var lottieView: LottieAnimationView?
    }
}

struct TelegramStickerView: View {
    let localPath: String?
    let format: String
    let fallbackEmoji: String
    let size: CGFloat
    var speed: Double = 1.0

    var body: some View {
        Group {
            if let localPath, !localPath.isEmpty, FileManager.default.fileExists(atPath: localPath) {
                if format == "tgs" || localPath.lowercased().hasSuffix(".tgs") {
                    LottieTgsPlayerView(filePath: localPath, speed: speed)
                        .frame(width: size, height: size)
                } else if let img = UIImage(contentsOfFile: localPath) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size, height: size)
                } else {
                    LottieTgsPlayerView(filePath: localPath, speed: speed)
                        .frame(width: size, height: size)
                }
            } else if !fallbackEmoji.isEmpty {
                Text(fallbackEmoji)
                    .font(.system(size: size * 0.62))
                    .frame(width: size, height: size)
            } else {
                ProgressView()
                    .tint(.white.opacity(0.6))
                    .frame(width: size, height: size)
            }
        }
    }
}
