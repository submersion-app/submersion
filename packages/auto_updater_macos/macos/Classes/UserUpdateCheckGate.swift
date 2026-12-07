import Foundation

/// Holds a user's Check for Updates request until Sparkle can take it.
///
/// `-[SPUUpdater checkForUpdates]` returns without showing anything while a
/// background session is in progress (`canCheckForUpdates` is NO), which with
/// automatic downloads on can last as long as the download. A request made then
/// is held, and replayed when `canCheckForUpdates` turns YES again, so the
/// click always ends in Sparkle's window (issue #5346).
public final class UserUpdateCheckGate {
  private let canCheck: () -> Bool
  private let check: () -> Void
  private let schedule: (@escaping () -> Void) -> Void

  /// Whether a request is waiting for Sparkle to finish its current session.
  public private(set) var isPending = false

  /// `schedule` runs work on a later main-queue turn; tests pass their own.
  public init(
    canCheck: @escaping () -> Bool,
    check: @escaping () -> Void,
    schedule: @escaping (@escaping () -> Void) -> Void = { work in
      DispatchQueue.main.async(execute: work)
    }
  ) {
    self.canCheck = canCheck
    self.check = check
    self.schedule = schedule
  }

  /// The user asked to check for updates. Main thread only.
  ///
  /// Returns whether Sparkle took the request now. False means it is held,
  /// and Sparkle shows nothing until its session ends, so the app says the
  /// update is still downloading instead (issue #5472).
  @discardableResult
  public func request() -> Bool {
    guard canCheck() else {
      isPending = true
      return false
    }
    isPending = false
    check()
    return true
  }

  /// Sparkle's `canCheckForUpdates` changed. Main thread only.
  ///
  /// The replay waits for a later turn: on one of Sparkle's teardown paths
  /// `canCheckForUpdates` turns YES while `sessionInProgress` is still YES,
  /// and `checkForUpdates` ignores a call made in between.
  public func canCheckForUpdatesDidChange() {
    guard isPending else { return }
    schedule { [weak self] in
      guard let self = self, self.isPending, self.canCheck() else { return }
      self.isPending = false
      self.check()
    }
  }
}
