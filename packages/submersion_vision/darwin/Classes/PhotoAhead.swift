import Foundation

/// The next photo of a run, prepared on a lane of its own while the one
/// before it is analysed, named and saved (issue #6264). One waits at a
/// time, so photos never pile up in memory, and one nobody claims is let go
/// after [keptFor] seconds. Whoever finds no photo here prepares it: a
/// ticket that is gone costs time, never a result.
///
/// Uses no model, so tool/check_pipeline.sh can check it. Safe from any
/// thread.
final class PhotoAhead<Photo> {
  /// One photo's place, from its start until it is claimed or let go.
  /// Guarded by its own condition. `make` is there until the photo begins or
  /// is no longer wanted, as it may hold the photo's file in memory; `wanted`
  /// is read when the photo is done.
  final class Claim {
    fileprivate let ticket: Int
    private let condition = NSCondition()
    private var make: (() throws -> Photo)?
    private var photo: Photo?
    private var done = false
    private var wanted = true

    fileprivate init(ticket: Int, make: @escaping () throws -> Photo) {
      self.ticket = ticket
      self.make = make
    }

    /// The photo once it is prepared, waited for, or nil when it could not
    /// be. Handed over once: nothing here keeps it in memory afterwards.
    ///
    /// One not begun gives nil at once and is never prepared: the lane is
    /// then held by a photo already let go of, whose drive may have stopped
    /// answering, and the claimer had better prepare this one itself.
    func wait() -> Photo? {
      condition.lock()
      defer { condition.unlock() }
      if make != nil {
        make = nil
        done = true
      }
      while !done { condition.wait() }
      defer { photo = nil }
      return photo
    }

    /// What prepares it, handed to the lane as it begins, or nil when it is
    /// no longer wanted.
    fileprivate func begin() -> (() throws -> Photo)? {
      condition.lock()
      defer { condition.unlock() }
      defer { make = nil }
      return make
    }

    fileprivate func finish(_ made: Photo?) {
      condition.lock()
      defer { condition.unlock() }
      done = true
      if wanted { photo = made }
      condition.broadcast()
    }

    fileprivate func letGo() {
      condition.lock()
      defer { condition.unlock() }
      wanted = false
      make = nil
      photo = nil
    }
  }

  private let keptFor: TimeInterval
  private let lane = DispatchQueue(label: "app.submersion.vision.ahead", qos: .userInitiated)
  private let lock = NSLock()
  private var waiting: Claim?

  init(keptFor: TimeInterval) { self.keptFor = keptFor }

  /// Prepares a photo with [make], to be claimed by [ticket], in place of
  /// one still waiting to be claimed.
  func start(_ ticket: Int, _ make: @escaping () throws -> Photo) {
    let next = Claim(ticket: ticket, make: make)
    replace(with: next)
    lane.async { [weak self] in
      guard let make = next.begin() else { return }
      // A failure is not told: the photo is read again when it is claimed.
      next.finish(autoreleasepool { try? make() })
      self?.expireLater(next)
    }
  }

  /// The photo started with [ticket], prepared or still being prepared, or
  /// nil when it is not here. Never waits, and makes room for the next one.
  func claim(_ ticket: Int) -> Claim? {
    lock.lock()
    defer { lock.unlock() }
    guard let found = waiting, found.ticket == ticket else { return nil }
    waiting = nil
    return found
  }

  /// Lets go of the one waiting to be claimed; a claimed one is its
  /// claimer's.
  func drop() { replace(with: nil) }

  private func replace(with next: Claim?) {
    lock.lock()
    let previous = waiting
    waiting = next
    lock.unlock()
    previous?.letGo()
  }

  /// Lets go of [claim] after [keptFor] unless it was claimed by then.
  private func expireLater(_ claim: Claim) {
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + keptFor) { [weak self, weak claim] in
      if let claim = claim { self?.expire(claim) }
    }
  }

  private func expire(_ claim: Claim) {
    lock.lock()
    let unclaimed = waiting === claim
    if unclaimed { waiting = nil }
    lock.unlock()
    if unclaimed { claim.letGo() }
  }
}
