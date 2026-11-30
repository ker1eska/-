import Foundation

enum CalcOpModel: String, Codable {
    case add, sub, mul, div
}

enum TriggerModeModel: String, Codable {
    case immediate
    case onEquals = "on_equals"
}

enum MediaTypeModel: String, Codable {
    case photo
    case video
}

struct CalcSnapshotModel: Codable {
    let display: String
    let rawDisplay: String
    let expression: String
    let clearLabel: String
    let activeOp: CalcOpModel?
    let opHighlighted: CalcOpModel?
    let isError: Bool
    let unlocked: Bool

    enum CodingKeys: String, CodingKey {
        case display
        case rawDisplay = "raw_display"
        case expression
        case clearLabel = "clear_label"
        case activeOp = "active_op"
        case opHighlighted = "op_highlighted"
        case isError = "is_error"
        case unlocked
    }

    static let initial = CalcSnapshotModel(
        display: "0",
        rawDisplay: "0",
        expression: "",
        clearLabel: "AC",
        activeOp: nil,
        opHighlighted: nil,
        isError: false,
        unlocked: false
    )
}

struct AlbumModel: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let createdAt: UInt64

    enum CodingKeys: String, CodingKey {
        case id, name
        case createdAt = "created_at"
    }
}

struct MediaItemModel: Codable, Identifiable, Hashable {
    let id: String
    let mediaType: MediaTypeModel
    let mime: String
    let originalName: String
    let createdAt: UInt64
    let sizeBytes: UInt64
    let width: UInt32
    let height: UInt32
    let durationMs: UInt64
    let albumId: String?
    let favorite: Bool

    enum CodingKeys: String, CodingKey {
        case id, mime, width, height, favorite
        case mediaType = "media_type"
        case originalName = "original_name"
        case createdAt = "created_at"
        case sizeBytes = "size_bytes"
        case durationMs = "duration_ms"
        case albumId = "album_id"
    }
}

struct VaultIndexModel: Codable {
    let albums: [AlbumModel]
    let items: [MediaItemModel]

    static let empty = VaultIndexModel(albums: [], items: [])
}

struct VaultSettingsModel: Codable {
    let triggerMode: TriggerModeModel
    let pinLen: Int
    let itemCount: Int
    let albumCount: Int
    let totalBytes: UInt64

    enum CodingKeys: String, CodingKey {
        case triggerMode = "trigger_mode"
        case pinLen = "pin_len"
        case itemCount = "item_count"
        case albumCount = "album_count"
        case totalBytes = "total_bytes"
    }
}

final class CalcVaultEngine: @unchecked Sendable {
    private let handle: OpaquePointer
    private let queue = DispatchQueue(label: "com.appcustiks.calc_vault.ffi", qos: .userInteractive)
    private let decoder = JSONDecoder()

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let vaultDir = appSupport.appendingPathComponent(".sys_cache_db", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: vaultDir,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        var resValues = URLResourceValues()
        resValues.isExcludedFromBackup = true
        var mutableUrl = vaultDir
        try? mutableUrl.setResourceValues(resValues)

        guard let ptr = vaultDir.path.withCString({ cv_init($0) }) else {
            fatalError("Failed to initialize CalcVault Rust engine")
        }
        self.handle = ptr
    }

    deinit {
        cv_free(handle)
    }

    private func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { cv_free_str(ptr) }
        return String(cString: ptr)
    }

    func lastError() -> String {
        queue.sync {
            takeString(cv_copy_last_error(handle)) ?? "Unknown error"
        }
    }

    func pressKey(_ key: String) async -> CalcSnapshotModel {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let json = key.withCString { takeString(cv_calc_press(handle, $0)) }
                if let data = json?.data(using: .utf8),
                   let snap = try? decoder.decode(CalcSnapshotModel.self, from: data) {
                    cont.resume(returning: snap)
                } else {
                    cont.resume(returning: .initial)
                }
            }
        }
    }

    func snapshot() -> CalcSnapshotModel {
        queue.sync {
            guard let json = takeString(cv_calc_snapshot(handle)),
                  let data = json.data(using: .utf8),
                  let snap = try? decoder.decode(CalcSnapshotModel.self, from: data) else {
                return .initial
            }
            return snap
        }
    }

    func lock() {
        queue.sync {
            cv_vault_lock(handle)
        }
    }

    func isUnlocked() -> Bool {
        queue.sync {
            cv_vault_is_unlocked(handle)
        }
    }

    func listIndex() -> VaultIndexModel {
        queue.sync {
            guard let json = takeString(cv_vault_list_json(handle)),
                  let data = json.data(using: .utf8),
                  let idx = try? decoder.decode(VaultIndexModel.self, from: data) else {
                return .empty
            }
            return idx
        }
    }

    func settings() -> VaultSettingsModel? {
        queue.sync {
            guard let json = takeString(cv_vault_settings_json(handle)),
                  let data = json.data(using: .utf8) else {
                return nil
            }
            return try? decoder.decode(VaultSettingsModel.self, from: data)
        }
    }

    func importFile(
        srcPath: String,
        thumbPath: String?,
        mediaType: MediaTypeModel,
        mime: String,
        originalName: String,
        width: UInt32,
        height: UInt32,
        durationMs: UInt64,
        albumId: String?
    ) async -> MediaItemModel? {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let mt: UInt8 = mediaType == .video ? 1 : 0
                let json: String? = srcPath.withCString { srcPtr in
                    mime.withCString { mimePtr in
                        originalName.withCString { namePtr in
                            let thumbStr = thumbPath ?? ""
                            let albumStr = albumId ?? ""
                            return thumbStr.withCString { thumbPtr in
                                albumStr.withCString { albumPtr in
                                    takeString(cv_vault_import_file(
                                        handle,
                                        srcPtr,
                                        thumbPath == nil ? nil : thumbPtr,
                                        mt,
                                        mimePtr,
                                        namePtr,
                                        width,
                                        height,
                                        durationMs,
                                        albumId == nil ? nil : albumPtr
                                    ))
                                }
                            }
                        }
                    }
                }
                if let data = json?.data(using: .utf8),
                   let item = try? decoder.decode(MediaItemModel.self, from: data) {
                    cont.resume(returning: item)
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    func readBlob(itemId: String, preferThumb: Bool) async -> Data? {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                var outLen: UInt64 = 0
                let ptr = itemId.withCString { idPtr in
                    cv_vault_read_blob(handle, idPtr, preferThumb, &outLen)
                }
                guard let ptr, outLen > 0 else {
                    if let ptr { cv_free_bytes(ptr, outLen) }
                    cont.resume(returning: nil)
                    return
                }
                let data = Data(bytes: ptr, count: Int(outLen))
                cv_free_bytes(ptr, outLen)
                cont.resume(returning: data)
            }
        }
    }

    func exportFile(itemId: String, destPath: String) async -> Bool {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let ok = itemId.withCString { idPtr in
                    destPath.withCString { destPtr in
                        cv_vault_export_file(handle, idPtr, destPtr)
                    }
                }
                cont.resume(returning: ok)
            }
        }
    }

    func deleteItem(itemId: String) async -> Bool {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let ok = itemId.withCString { cv_vault_delete_item(handle, $0) }
                cont.resume(returning: ok)
            }
        }
    }

    func createAlbum(name: String) async -> AlbumModel? {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                guard let json = name.withCString({ takeString(cv_vault_create_album(handle, $0)) }),
                      let data = json.data(using: .utf8) else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: try? decoder.decode(AlbumModel.self, from: data))
            }
        }
    }

    func deleteAlbum(albumId: String) async -> Bool {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let ok = albumId.withCString { cv_vault_delete_album(handle, $0) }
                cont.resume(returning: ok)
            }
        }
    }

    func moveItem(itemId: String, albumId: String?) async -> Bool {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let ok = itemId.withCString { idPtr in
                    if let albumId {
                        return albumId.withCString { albPtr in
                            cv_vault_move_item(handle, idPtr, albPtr)
                        }
                    } else {
                        return cv_vault_move_item(handle, idPtr, nil)
                    }
                }
                cont.resume(returning: ok)
            }
        }
    }

    func toggleFavorite(itemId: String) async -> Bool? {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let res = itemId.withCString { cv_vault_toggle_favorite(handle, $0) }
                if res < 0 { cont.resume(returning: nil) } else { cont.resume(returning: res == 1) }
            }
        }
    }

    func streamURL(itemId: String) -> URL? {
        queue.sync {
            guard let s = itemId.withCString({ takeString(cv_vault_get_stream_url(handle, $0)) }) else {
                return nil
            }
            return URL(string: s)
        }
    }

    func changePin(oldPin: String, newPin: String) async -> Result<Void, Error> {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let ok = oldPin.withCString { o in
                    newPin.withCString { n in
                        cv_vault_change_pin(handle, o, n)
                    }
                }
                if ok {
                    cont.resume(returning: .success(()))
                } else {
                    let msg = takeString(cv_copy_last_error(handle)) ?? "Failed to update PIN"
                    cont.resume(returning: .failure(NSError(domain: "CalcVault", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])))
                }
            }
        }
    }

    func setTriggerMode(_ mode: TriggerModeModel) async -> Bool {
        await withCheckedContinuation { cont in
            queue.async { [self] in
                let raw: UInt8 = mode == .onEquals ? 1 : 0
                cont.resume(returning: cv_vault_set_trigger_mode(handle, raw))
            }
        }
    }
}
