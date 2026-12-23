import Foundation

/// Where the queue keeps itself between launches.
public protocol MarkStorage {
    func load() -> Data?
    func save(_ data: Data)
}

/// The watch's dive marks: the ones still to reach the phone, and the last
/// few that did, so the open dive and the last surfacing survive a
/// relaunch. A mark leaves the unsent list only when the phone confirms it.
public final class MarkQueue {
    /// How many sent marks are kept. Unsent marks are never dropped.
    public static let keptSent = 20

    private struct Stored: Codable {
        var unsent: [Mark]
        var history: [Mark]

        /// The time of a Surfaced tap whose mark is not written yet.
        var pendingSurfaceAt: Date?
    }

    private let storage: MarkStorage
    private var stored: Stored

    public init(storage: MarkStorage) {
        self.storage = storage
        // Anything unreadable starts an empty queue.
        let loaded = storage.load().flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        stored = loaded ?? Stored(unsent: [], history: [])
    }

    /// The marks still to reach the phone, oldest first.
    public var unsent: [Mark] { stored.unsent }

    /// The newest marks the phone has confirmed, oldest first.
    public var history: [Mark] { stored.history }

    private var all: [Mark] { stored.history + stored.unsent }

    public var lastEntered: Mark? { all.last { $0.action == .entered } }
    public var lastSurfaced: Mark? { all.last { $0.action == .surfaced } }

    /// The entry no surfacing has closed.
    public var openEntered: Mark? {
        guard let entered = lastEntered else { return nil }
        let closed = all.contains { $0.action == .surfaced && $0.enteredId == entered.id }
        return closed ? nil : entered
    }

    /// Marks the diver in the water. While a dive is open the tap keeps it:
    /// a second tap is a late or repeated one, as on the phone.
    public func enter(at: Date, fix: Fix?, zone: TimeZone = .current) -> Mark {
        if let open = openEntered { return open }
        let mark = Mark(
            id: UUID().uuidString, action: .entered, at: at, enteredId: nil, fix: fix,
            utcOffsetSeconds: zone.secondsFromGMT(for: at))
        stored.unsent.append(mark)
        save()
        return mark
    }

    /// The time of a Surfaced tap that [beginSurface] kept and no
    /// [surface] has finished: the app ended while it waited for a position.
    public var pendingSurfaceAt: Date? { stored.pendingSurfaceAt }

    /// Keeps the time of a Surfaced tap before the wait for a position, so
    /// the tap is not lost if the app ends during it. Does nothing when no
    /// dive is open.
    public func beginSurface(at: Date) {
        guard openEntered != nil else { return }
        stored.pendingSurfaceAt = at
        save()
    }

    /// Closes the open dive. Nil when none is open.
    public func surface(at: Date, fix: Fix?, zone: TimeZone = .current) -> Mark? {
        guard let open = openEntered else { return nil }
        let mark = Mark(
            id: UUID().uuidString, action: .surfaced, at: at, enteredId: open.id, fix: fix,
            utcOffsetSeconds: zone.secondsFromGMT(for: at))
        stored.unsent.append(mark)
        stored.pendingSurfaceAt = nil
        save()
        return mark
    }

    /// Closes the open dive on the watch alone, at [at], because the phone
    /// reports it ended there. Nothing is sent: the phone already has that
    /// dive's end, and a Surfaced mark with this time could close some
    /// other dive there. Refused while the dive's entry has not reached the
    /// phone, since what the phone reports cannot then be about this dive.
    /// Returns whether a dive was closed.
    @discardableResult
    public func closeOpenWithoutMark(at: Date, zone: TimeZone = .current) -> Bool {
        guard let open = openEntered, !stored.unsent.contains(where: { $0.id == open.id })
        else { return false }
        stored.history.append(
            Mark(
                id: UUID().uuidString, action: .surfaced, at: at, enteredId: open.id, fix: nil,
                utcOffsetSeconds: zone.secondsFromGMT(for: at)))
        stored.pendingSurfaceAt = nil
        save()
        return true
    }

    /// The phone has the mark [id].
    public func confirmSent(id: String) {
        guard let index = stored.unsent.firstIndex(where: { $0.id == id }) else { return }
        stored.history.append(stored.unsent.remove(at: index))
        if stored.history.count > Self.keptSent {
            stored.history.removeFirst(stored.history.count - Self.keptSent)
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stored) { storage.save(data) }
    }
}
