import Foundation

/// What the watch has sent that the Dart side has not handled yet (issue
/// #637): dive marks, and whether the watch asked for the site list.
///
/// The system can deliver from the watch while the app runs in the
/// background, before the Flutter engine exists, and the process can end
/// before Dart reads anything. So each delivery is written to a file as it
/// arrives and stays there until Dart acknowledges it.
final class WatchInboxStore {
  struct Entry: Codable, Equatable {
    let id: String
    let json: String
  }

  private struct Stored: Codable {
    var marks: [Entry] = []
    var sitesRequested = false
  }

  private let fileURL: URL
  private let lock = NSLock()
  private var stored = Stored()

  /// False while the file is there and could not be read yet.
  private var loaded = false

  init(fileURL: URL) {
    self.fileURL = fileURL
    lock.lock()
    defer { lock.unlock() }
    loadIfNeeded()
  }

  /// Reads the file once it can be read; every use of the inbox tries again
  /// until it has been. Call with the lock held.
  ///
  /// The system can start the app before the phone is first unlocked after
  /// a restart, when the file is there and closed. Taken for an empty inbox
  /// then, the next save would write over the marks in it, which the watch
  /// already counts as delivered. So until the file opens the inbox holds
  /// only what arrives and saves nothing, and what arrived is put after
  /// what was waiting.
  private func loadIfNeeded() {
    guard !loaded else { return }
    let arrived = stored
    do {
      let data = try Data(contentsOf: fileURL)
      // Anything that is not an inbox starts an empty one.
      var kept = (try? JSONDecoder().decode(Stored.self, from: data)) ?? Stored()
      for mark in arrived.marks where !kept.marks.contains(where: { $0.id == mark.id }) {
        kept.marks.append(mark)
      }
      kept.sitesRequested = kept.sitesRequested || arrived.sitesRequested
      stored = kept
    } catch {
      // No file is an empty inbox. One that is there and cannot be read is
      // tried again next time.
      guard !FileManager.default.fileExists(atPath: fileURL.path) else { return }
    }
    loaded = true
    if !arrived.marks.isEmpty || arrived.sitesRequested { save() }
  }

  /// The inbox in the app's support folder.
  static func standard() -> WatchInboxStore {
    let folder = FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("WatchLink", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return WatchInboxStore(fileURL: folder.appendingPathComponent("inbox.json"))
  }

  /// Adds a mark. One already waiting under [id] is kept as it is: the
  /// watch resends a mark it has no confirmation for.
  func append(markJSON: String, id: String) {
    lock.lock()
    defer { lock.unlock() }
    loadIfNeeded()
    guard !stored.marks.contains(where: { $0.id == id }) else { return }
    stored.marks.append(Entry(id: id, json: markJSON))
    save()
  }

  /// The marks waiting, oldest first.
  func pending() -> [Entry] {
    lock.lock()
    defer { lock.unlock() }
    loadIfNeeded()
    return stored.marks
  }

  func remove(ids: [String]) {
    lock.lock()
    defer { lock.unlock() }
    loadIfNeeded()
    let gone = Set(ids)
    stored.marks.removeAll { gone.contains($0.id) }
    save()
  }

  /// Whether the watch asked for the site list and has not been answered.
  var sitesRequested: Bool {
    get {
      lock.lock()
      defer { lock.unlock() }
      loadIfNeeded()
      return stored.sitesRequested
    }
    set {
      lock.lock()
      defer { lock.unlock() }
      loadIfNeeded()
      guard stored.sitesRequested != newValue else { return }
      stored.sitesRequested = newValue
      save()
    }
  }

  /// Whether the watch asked for the site list, clearing the request in
  /// the same step. Read and cleared separately, a request that arrived
  /// between the two would be cleared without ever being seen, and the
  /// watch asks only once in a while.
  func takeSitesRequest() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    loadIfNeeded()
    guard stored.sitesRequested else { return false }
    stored.sitesRequested = false
    save()
    return true
  }

  /// Call with the lock held. Nothing is written before the file has been
  /// read.
  private func save() {
    guard loaded, let data = try? JSONEncoder().encode(stored) else { return }
    try? data.write(to: fileURL, options: .atomic)
  }
}
