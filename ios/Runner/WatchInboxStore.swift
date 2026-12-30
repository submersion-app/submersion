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
  private var stored: Stored

  init(fileURL: URL) {
    self.fileURL = fileURL
    // Anything unreadable starts an empty inbox.
    let data = try? Data(contentsOf: fileURL)
    stored = data.flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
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
    guard !stored.marks.contains(where: { $0.id == id }) else { return }
    stored.marks.append(Entry(id: id, json: markJSON))
    save()
  }

  /// The marks waiting, oldest first.
  func pending() -> [Entry] {
    lock.lock()
    defer { lock.unlock() }
    return stored.marks
  }

  func remove(ids: [String]) {
    lock.lock()
    defer { lock.unlock() }
    let gone = Set(ids)
    stored.marks.removeAll { gone.contains($0.id) }
    save()
  }

  /// Whether the watch asked for the site list and has not been answered.
  var sitesRequested: Bool {
    get {
      lock.lock()
      defer { lock.unlock() }
      return stored.sitesRequested
    }
    set {
      lock.lock()
      defer { lock.unlock() }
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
    guard stored.sitesRequested else { return false }
    stored.sitesRequested = false
    save()
    return true
  }

  /// Call with the lock held.
  private func save() {
    guard let data = try? JSONEncoder().encode(stored) else { return }
    try? data.write(to: fileURL, options: .atomic)
  }
}
