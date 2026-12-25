import Foundation

/// What a failed read of a linked file says about the file (issue #5589).
///
/// Reports facts only; the Dart side decides what they mean
/// (`local_failure.dart`). Imports nothing from Flutter, so it also runs
/// outside the app.
enum BookmarkFacts {
    /// The error's domain and code, the POSIX code beneath it when there is
    /// one, and where the bookmark last knew the file to be.
    ///
    /// The place matters because the error alone does not tell a deleted file
    /// from one on an ejected volume: both are "The file doesn't exist". It is
    /// read from the bookmark itself, so it needs no volume.
    static func details(of error: Error, blob: Data) -> [String: Any] {
        let error = error as NSError
        var facts: [String: Any] = ["domain": error.domain, "code": error.code]
        facts["posixCode"] = posixCode(beneath: error)
        let stored = URL.resourceValues(
            forKeys: [.pathKey, .volumeURLKey, .volumeIsInternalKey, .volumeIsLocalKey],
            fromBookmarkData: blob)
        facts["path"] = stored?.path
        facts["volumeIsInternal"] = stored?.volumeIsInternal
        facts["volumeIsLocal"] = stored?.volumeIsLocal
        if let volume = stored?.volume?.path {
            facts["volumePath"] = volume
            facts["volumeIsMounted"] = isMounted(volume)
        }
        return facts
    }

    /// Opens and closes [url]'s file without reading it.
    static func open(_ url: URL) throws {
        try FileHandle(forReadingFrom: url).close()
    }

    private static func posixCode(beneath error: NSError) -> Int? {
        var next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        while let current = next {
            if current.domain == NSPOSIXErrorDomain { return current.code }
            next = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return nil
    }

    private static func isMounted(_ volume: String) -> Bool? {
        #if os(macOS)
            return FileManager.default
                .mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [])?
                .contains { $0.path == volume }
        #else
            // iOS shows an app no list of volumes.
            return nil
        #endif
    }
}
