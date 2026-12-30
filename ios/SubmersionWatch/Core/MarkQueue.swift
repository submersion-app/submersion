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
    ///
    /// [diverId] is the diver the watch belongs to now, who the dive and
    /// every mark for it are then filed under.
    public func enter(
        at: Date, fix: Fix?, zone: TimeZone = .current, diverId: String? = nil
    ) -> Mark {
        if let open = openEntered { return open }
        let mark = Mark(
            id: UUID().uuidString, action: .entered, at: at, enteredId: nil, fix: fix,
            utcOffsetSeconds: zone.secondsFromGMT(for: at), diverId: diverId)
        stored.unsent.append(mark)
        save()
        return mark
    }

    /// Closes the open dive. Nil when none is open.
    public func surface(at: Date, fix: Fix?, zone: TimeZone = .current) -> Mark? {
        guard let open = openEntered else { return nil }
        let mark = Mark(
            id: UUID().uuidString, action: .surfaced, at: at, enteredId: open.id, fix: fix,
            utcOffsetSeconds: zone.secondsFromGMT(for: at), diverId: open.diverId)
        stored.unsent.append(mark)
        save()
        return mark
    }

    /// Sends the position of a surfacing that was marked without one: a
    /// second Surfaced for the same entry and the same moment, which the
    /// phone uses to fill the dive's exit position. The tap itself is never
    /// held back for GPS, which needs a while after being underwater. Nil
    /// when [mark] is not a surfacing or already has a position.
    public func addExitFix(_ fix: Fix, to mark: Mark) -> Mark? {
        guard mark.action == .surfaced, mark.fix == nil, let enteredId = mark.enteredId else {
            return nil
        }
        let follow = Mark(
            id: UUID().uuidString, action: .surfaced, at: mark.at, enteredId: enteredId, fix: fix,
            utcOffsetSeconds: mark.utcOffsetSeconds, diverId: mark.diverId)
        stored.unsent.append(follow)
        save()
        return follow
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
                utcOffsetSeconds: zone.secondsFromGMT(for: at), diverId: open.diverId))
        save()
        return true
    }

    /// Forgets the marks the phone has, when the watch stops being one
    /// diver's: the link was switched off, or it now names another diver.
    /// Their dives are not the next diver's to see. The entry of a dive
    /// still open stays, so it can be closed from here, and nothing unsent
    /// is dropped.
    public func forgetDelivered() {
        let open = openEntered
        stored.history.removeAll { $0.id != open?.id }
        save()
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
