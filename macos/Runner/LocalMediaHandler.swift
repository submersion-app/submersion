import AppKit
import FlutterMacOS
import Foundation

/// Handles security-scoped bookmark creation and resolution for the
/// Media Source Extension feature.
///
/// Methods (channel: com.submersion.app/local_media):
///   - createBookmark(filePath: String) -> bookmarkBlob: FlutterStandardTypedData
///       Creates a security-scoped bookmark for [filePath] and returns the
///       raw bookmark blob. The Dart side stores this in flutter_secure_storage
///       and provides it back on resolveBookmark.
///
///   - resolveBookmark(bookmarkBlob: FlutterStandardTypedData) -> Dictionary
///       Resolves a stored bookmark blob, starts security-scoped resource
///       access, and returns:
///         - bookmarkRef: a session-local key to release the resource later
///         - filePath: the resolved file path
///         - stale: whether the bookmark needs to be re-created
///         - refreshedBookmark: when stale, a fresh bookmark minted while
///           access is held, for the Dart side to store in place of the old
///           one (absent when not stale or minting failed)
///
///   - readBookmarkBytes(bookmarkBlob: FlutterStandardTypedData) -> Dictionary
///       Resolves, reads and releases in one call, and returns:
///         - bytes: the file's contents
///         - refreshedBookmark: as for resolveBookmark
///       A failed read's error details say what went wrong and where the file
///       was: see BookmarkFacts.
///
///   - checkBookmark(bookmarkBlob: FlutterStandardTypedData) -> Void
///       Opens and closes the file without reading it, and without mounting
///       its volume. Fails as readBookmarkBytes does.
///
///   - releaseBookmark(bookmarkRef: String) -> Void
///       Stops the security-scoped resource access for the given session ref.
///
///   - releaseAllBookmarks() -> Void
///       Stops security-scoped access for every URL currently held by this
///       handler. Intended for logout / app-teardown flows where the Dart
///       side wants to drop every outstanding resolve at once.
class LocalMediaHandler: NSObject {
    private let channel: FlutterMethodChannel
    /// Active security-scoped URLs that callers must release. Keyed by a
    /// session-local UUID returned to the Dart side.
    private var active: [String: URL] = [:]

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(
            name: "com.submersion.app/local_media",
            binaryMessenger: messenger
        )
        super.init()
        channel.setMethodCallHandler(handle)
    }

    deinit {
        releaseAllActiveBookmarks()
    }

    /// Defensive cleanup: balances any startAccessingSecurityScopedResource()
    /// calls whose matching releaseBookmark never came in (Dart-side bug,
    /// missed teardown, etc.). On normal app exit the OS would reclaim these
    /// anyway, but draining the dictionary keeps long-lived sandbox accounting
    /// clean if the handler is ever recreated mid-process.
    ///
    /// Internal rather than private so `applicationWillTerminate` can call it
    /// too: `deinit` does not run when the process terminates, and the app
    /// delegate holds this handler for the whole session.
    ///
    /// **Contract: the caller must have exclusive access to `active`.** That is
    /// the real requirement; being on the main thread is just the ordinary way
    /// to satisfy it, since `active` is main-thread-owned (see
    /// `resolveBookmark`, which hops back to main purely to mutate it).
    ///
    /// The two callers satisfy it in different ways, which is why the contract
    /// is stated as exclusivity rather than as "call this on main":
    ///   * `applicationWillTerminate` runs on the main thread.
    ///   * `deinit` may run on any thread, and does not need to be on main:
    ///     it runs only once the reference count reaches zero, so no other
    ///     reference exists and nothing can be concurrently inside a method
    ///     that touches `active`. Exclusivity holds by construction.
    ///
    /// A third caller on some other queue would break it. Not enforced with
    /// `dispatchPrecondition`, which would be wrong twice over: it would reject
    /// the legitimate `deinit` case, and it traps in release builds, so it
    /// would trade a theoretical race for a definite crash on the path the user
    /// takes to quit.
    func releaseAllActiveBookmarks() {
        for (_, url) in active {
            url.stopAccessingSecurityScopedResource()
        }
        active.removeAll()
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "createBookmark":
            guard let args = call.arguments as? [String: Any],
                let path = args["filePath"] as? String
            else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "filePath required",
                        details: nil
                    ))
                return
            }
            createBookmark(filePath: path, result: result)
        case "resolveBookmark":
            guard let args = call.arguments as? [String: Any],
                let blob = args["bookmarkBlob"] as? FlutterStandardTypedData
            else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "bookmarkBlob required",
                        details: nil
                    ))
                return
            }
            // Absent from older callers: they may mount, as before #5546.
            let mayMount = (args["mayMount"] as? Bool) ?? true
            resolveBookmark(blob: blob.data, mayMount: mayMount, result: result)
        case "releaseBookmark":
            guard let args = call.arguments as? [String: Any],
                let key = args["bookmarkRef"] as? String
            else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "bookmarkRef required",
                        details: nil
                    ))
                return
            }
            releaseBookmark(key: key, result: result)
        case "releaseAllBookmarks":
            releaseAllBookmarks(result: result)
        case "readBookmarkBytes":
            guard let args = call.arguments as? [String: Any],
                let blob = args["bookmarkBlob"] as? FlutterStandardTypedData
            else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "bookmarkBlob required",
                        details: nil
                    ))
                return
            }
            readBookmarkBytes(blob: blob.data, result: result)
        case "checkBookmark":
            guard let args = call.arguments as? [String: Any],
                let blob = args["bookmarkBlob"] as? FlutterStandardTypedData
            else {
                result(
                    FlutterError(
                        code: "INVALID_ARGS",
                        message: "bookmarkBlob required",
                        details: nil
                    ))
                return
            }
            checkBookmark(blob: blob.data, result: result)
        case "generateVideoThumbnail":
            guard let args = call.arguments as? [String: Any] else {
                result(nil)
                return
            }
            // Clamp at the channel boundary (mirrors the Dart caller's
            // 1...4096): a zero/negative size would make an invalid QuickLook
            // request, and an absurd one would provoke a huge render.
            let maxDim = min(max((args["maxDimension"] as? Int) ?? 512, 1), 4096)
            let blob = (args["bookmarkBlob"] as? FlutterStandardTypedData)?.data
            let path = args["path"] as? String
            generateVideoThumbnail(
                path: path, bookmarkBlob: blob, maxDimension: maxDim,
                result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    /// Generates a poster frame via QuickLook, or a frame grabbed in-process
    /// when QuickLook has none (see `VideoPoster`). On the sandbox, resolves
    /// the security-scoped bookmark and brackets access; falls back to the raw
    /// path when no bookmark is supplied (unsandboxed dev builds). Returns nil
    /// on any failure so the Dart side keeps the placeholder.
    private func generateVideoThumbnail(
        path: String?, bookmarkBlob: Data?, maxDimension: Int,
        result: @escaping FlutterResult
    ) {
        // QuickLook's own call is already asynchronous, but the bookmark
        // resolution ahead of it is not, and resolving a bookmark touches the
        // volume it points at. One video tile per unreachable share was enough
        // to block the platform thread before the generator was ever reached.
        DispatchQueue.global(qos: .userInitiated).async {
            var url: URL?
            var scoped = false
            if let blob = bookmarkBlob {
                var stale = false
                // Never mounts the volume (issue #5546): a tile render must
                // not mount a network share. A bookmark to a file on an
                // unmounted share fails here and the tile keeps its
                // placeholder until the share is back.
                url = try? URL(
                    resolvingBookmarkData: blob,
                    options: [.withSecurityScope, .withoutMounting],
                    relativeTo: nil, bookmarkDataIsStale: &stale)
                if let u = url { scoped = u.startAccessingSecurityScopedResource() }
            } else if let p = path {
                url = URL(fileURLWithPath: p)
            }
            guard let fileURL = url else {
                DispatchQueue.main.async { result(nil) }
                return
            }

            // Access stays open until the poster is made: the in-process
            // fallback reads the file after QuickLook has given up on it.
            VideoPoster.make(fileURL: fileURL, maxDimension: maxDimension) { image in
                defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
                guard let cg = image else {
                    DispatchQueue.main.async { result(nil) }
                    return
                }
                let bitmap = NSBitmapImageRep(cgImage: cg)
                let jpeg = bitmap.representation(
                    using: .jpeg, properties: [.compressionFactor: 0.8])
                DispatchQueue.main.async {
                    if let data = jpeg {
                        result(FlutterStandardTypedData(bytes: data))
                    } else {
                        result(nil)
                    }
                }
            }
        }
    }

    /// Mints a security-scoped bookmark.
    ///
    /// Off the platform thread: bookmarking a file on an unreachable share
    /// blocks in the same way reading one does.
    private func createBookmark(filePath: String, result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: filePath)
            do {
                let data = try url.bookmarkData(
                    options: .withSecurityScope,
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                DispatchQueue.main.async {
                    result(FlutterStandardTypedData(bytes: data))
                }
            } catch {
                DispatchQueue.main.async {
                    result(
                        FlutterError(
                            code: "BOOKMARK_FAILED",
                            message:
                                "Could not create bookmark: \(error.localizedDescription)",
                            details: nil
                        ))
                }
            }
        }
    }

    /// A fresh bookmark for [url] when the one it resolved from was [stale]
    /// (the file moved, or its folder or volume was renamed), for the Dart
    /// side to store in place of the old one (issue #5502). Minted while
    /// security-scoped access to [url] is held, as Apple advises. Nil when
    /// the bookmark was not stale, or when minting fails: the stale one still
    /// resolves, so a refresh is best-effort.
    private static func refreshed(_ url: URL, stale: Bool) -> FlutterStandardTypedData? {
        guard stale,
            let data = try? url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        else { return nil }
        return FlutterStandardTypedData(bytes: data)
    }

    /// Resolves a bookmark and starts security-scoped access.
    ///
    /// Off the platform thread for the same reason as readBookmarkBytes:
    /// resolving a bookmark touches the volume it points at, so a dead mount
    /// blocks here too. `active` is main-thread-owned state and is mutated back
    /// on main, which also keeps the ref's registration ordered ahead of the
    /// Dart side ever seeing it.
    ///
    /// `mayMount` false adds `.withoutMounting`, for reads the diver did not
    /// ask for (issue #5546): a bookmark to a file on an unmounted network
    /// share then fails instead of mounting the share.
    private func resolveBookmark(
        blob: Data, mayMount: Bool, result: @escaping FlutterResult
    ) {
        let options: URL.BookmarkResolutionOptions =
            mayMount ? [.withSecurityScope] : [.withSecurityScope, .withoutMounting]
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var stale = false
            do {
                let url = try URL(
                    resolvingBookmarkData: blob,
                    options: options,
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                )
                guard url.startAccessingSecurityScopedResource() else {
                    DispatchQueue.main.async {
                        result(
                            FlutterError(
                                code: "ACCESS_DENIED",
                                message: "Security-scoped resource access denied",
                                details: nil
                            ))
                    }
                    return
                }
                let ref = UUID().uuidString
                // Off the main thread: minting touches the volume too.
                var reply: [String: Any] = [
                    "bookmarkRef": ref,
                    "filePath": url.path,
                    "stale": stale,
                ]
                if let fresh = Self.refreshed(url, stale: stale) {
                    reply["refreshedBookmark"] = fresh
                }
                let answer = reply
                DispatchQueue.main.async {
                    guard let self else {
                        // The handler went away mid-resolve, so nothing will
                        // ever release this scope. Balance it here.
                        url.stopAccessingSecurityScopedResource()
                        result(
                            FlutterError(
                                code: "RESOLVE_FAILED",
                                message: "Handler released before the bookmark resolved",
                                details: nil
                            ))
                        return
                    }
                    self.active[ref] = url
                    result(answer)
                }
            } catch {
                DispatchQueue.main.async {
                    result(
                        FlutterError(
                            code: "RESOLVE_FAILED",
                            message:
                                "Could not resolve bookmark: \(error.localizedDescription)",
                            details: nil
                        ))
                }
            }
        }
    }

    private func releaseBookmark(key: String, result: @escaping FlutterResult) {
        if let url = active.removeValue(forKey: key) {
            url.stopAccessingSecurityScopedResource()
        }
        result(nil)
    }

    private func releaseAllBookmarks(result: @escaping FlutterResult) {
        for (_, url) in active {
            url.stopAccessingSecurityScopedResource()
        }
        active.removeAll()
        result(nil)
    }

    /// Reads the bookmarked file's bytes.
    ///
    /// Runs off the platform thread. `Data(contentsOf:)` is a synchronous
    /// whole-file read, and on a sandboxed build this is the ordinary path for
    /// every local media item, grid thumbnails included. Against a network
    /// share or an evicted iCloud Drive file it blocks until the mount's own
    /// timeout, and on macOS the platform thread IS the main thread: the thread
    /// that paints frames, and the thread that must run
    /// applicationShouldTerminate and deliver its reply. Blocking it froze the
    /// Media section outright and left the process alive after its window had
    /// already closed.
    private func readBookmarkBytes(blob: Data, result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async {
            var stale = false
            do {
                let url = try URL(
                    resolvingBookmarkData: blob,
                    options: .withSecurityScope,
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                )
                guard url.startAccessingSecurityScopedResource() else {
                    DispatchQueue.main.async {
                        result(
                            FlutterError(
                                code: "ACCESS_DENIED",
                                message: "Security-scoped resource access denied",
                                details: nil
                            ))
                    }
                    return
                }
                defer { url.stopAccessingSecurityScopedResource() }
                // Minted before the read, so a read that fails still hands
                // the fresh bookmark back (in the error's details).
                let fresh = Self.refreshed(url, stale: stale)
                let data: Data
                do {
                    data = try Data(contentsOf: url)
                } catch {
                    var facts = BookmarkFacts.details(of: error, blob: blob)
                    facts["refreshedBookmark"] = fresh
                    let details = facts
                    DispatchQueue.main.async {
                        result(
                            FlutterError(
                                code: "READ_FAILED",
                                message:
                                    "Could not read bookmark bytes: \(error.localizedDescription)",
                                details: details
                            ))
                    }
                    return
                }
                var reply: [String: Any] = ["bytes": FlutterStandardTypedData(bytes: data)]
                if let fresh {
                    reply["refreshedBookmark"] = fresh
                }
                let answer = reply
                DispatchQueue.main.async {
                    result(answer)
                }
            } catch {
                let details = BookmarkFacts.details(of: error, blob: blob)
                DispatchQueue.main.async {
                    result(
                        FlutterError(
                            code: "READ_FAILED",
                            message:
                                "Could not read bookmark bytes: \(error.localizedDescription)",
                            details: details
                        ))
                }
            }
        }
    }

    /// Whether a linked file is there and may be read, without reading it
    /// (issue #5589): for a grid tile, which must neither load a whole file
    /// nor mount a network share. Fails as readBookmarkBytes does.
    private func checkBookmark(blob: Data, result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async {
            var stale = false
            let answer: FlutterError?
            do {
                let url = try URL(
                    resolvingBookmarkData: blob,
                    options: [.withSecurityScope, .withoutMounting],
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                )
                if url.startAccessingSecurityScopedResource() {
                    defer { url.stopAccessingSecurityScopedResource() }
                    try BookmarkFacts.open(url)
                    answer = nil
                } else {
                    answer = FlutterError(
                        code: "ACCESS_DENIED",
                        message: "Security-scoped resource access denied",
                        details: nil
                    )
                }
            } catch {
                answer = FlutterError(
                    code: "READ_FAILED",
                    message: "Could not open bookmark: \(error.localizedDescription)",
                    details: BookmarkFacts.details(of: error, blob: blob)
                )
            }
            DispatchQueue.main.async { result(answer) }
        }
    }
}
