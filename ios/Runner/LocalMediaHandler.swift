import Flutter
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
///
/// # iOS vs macOS bookmark options
///
/// On macOS the sandbox requires `.withSecurityScope` at both bookmark
/// creation time and resolution time (URL.BookmarkCreationOptions /
/// URL.BookmarkResolutionOptions). This option is NOT available on iOS;
/// attempting to use it causes a compile-time error.
///
/// On iOS, URLs returned by UIDocumentPickerViewController already carry an
/// implicit security-scoped entitlement for the picked file. The correct
/// approach is:
///   1. Create the bookmark with `.minimalBookmark` while the URL is still
///      live in the picker callback (security access is active at that point).
///   2. At resolve time use `options: []` (no `.withSecurityScope`), then
///      call `url.startAccessingSecurityScopedResource()` before reading.
///   3. Call `url.stopAccessingSecurityScopedResource()` (via releaseBookmark)
///      when access is no longer needed.
///
/// This matches Apple's documented pattern for persisting picker-supplied
/// URLs across app launches on iOS. The macOS handler differs only because
/// macOS requires the flag at both create and resolve time.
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
        // Defensive cleanup: balance any startAccessingSecurityScopedResource()
        // calls whose matching releaseBookmark never came in (Dart-side bug,
        // missed teardown, etc.). On normal app exit the OS would reclaim
        // these anyway, but draining the dictionary keeps long-lived sandbox
        // accounting clean if the handler is ever recreated mid-process.
        releaseAll()
    }

    /// Stops accessing every URL we hold. AppDelegate calls this before it
    /// replaces the handler for a new engine, since the channel's strong
    /// reference to `handle` keeps deinit from running.
    func releaseAll() {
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
            resolveBookmark(blob: blob.data, result: result)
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
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    /// Mints a bookmark.
    ///
    /// Off the platform thread: bookmarking a file in a Files-provider
    /// location that is not downloaded yet blocks in the same way reading one
    /// does, and the platform thread is the one that paints frames.
    private func createBookmark(filePath: String, result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: filePath)
            do {
                let data = try url.bookmarkData(
                    options: .minimalBookmark,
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
    /// (the file moved, or its folder was renamed), for the Dart side to
    /// store in place of the old one (issue #5502). Minted while
    /// security-scoped access to [url] is held, with the same options as
    /// createBookmark. Nil when the bookmark was not stale, or when minting
    /// fails: the stale one still resolves, so a refresh is best-effort.
    private static func refreshed(_ url: URL, stale: Bool) -> FlutterStandardTypedData? {
        guard stale,
            let data = try? url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        else { return nil }
        return FlutterStandardTypedData(bytes: data)
    }

    /// Resolves a bookmark and starts security-scoped access.
    ///
    /// Off the platform thread for the same reason as readBookmarkBytes:
    /// resolving a bookmark touches the location it points at. `active` is
    /// main-thread-owned state and is mutated back on main.
    private func resolveBookmark(blob: Data, result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var stale = false
            do {
                let url = try URL(
                    resolvingBookmarkData: blob,
                    options: [],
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
                // Off the main thread: minting touches the location too.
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
        releaseAll()
        result(nil)
    }

    /// Reads the bookmarked file's bytes.
    ///
    /// Runs off the platform thread. `Data(contentsOf:)` is a synchronous
    /// whole-file read and this is the ordinary path for every local media
    /// item, grid thumbnails included. Against a Files-provider location that
    /// has not been downloaded yet it blocks until the provider answers, and a
    /// FlutterMethodChannel handler body runs on the thread that paints frames.
    private func readBookmarkBytes(blob: Data, result: @escaping FlutterResult) {
        DispatchQueue.global(qos: .userInitiated).async {
            var stale = false
            do {
                let url = try URL(
                    resolvingBookmarkData: blob,
                    options: [],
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
                    options: .withoutMounting,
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
