@testable import Runner
import XCTest

/// Marks from the watch wait on disk until the Dart side has applied them
/// (issue #637).
class WatchInboxStoreTests: XCTestCase {
  private var fileURL: URL!

  override func setUp() {
    super.setUp()
    fileURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("watch-inbox-\(UUID().uuidString).json")
  }

  override func tearDown() {
    try? FileManager.default.removeItem(at: fileURL)
    super.tearDown()
  }

  func testMarksWaitInTheOrderTheyArrived() {
    let store = WatchInboxStore(fileURL: fileURL)
    store.append(markJSON: "{\"a\":1}", id: "e1")
    store.append(markJSON: "{\"a\":2}", id: "s1")

    XCTAssertEqual(store.pending().map(\.id), ["e1", "s1"])
    XCTAssertEqual(store.pending().first?.json, "{\"a\":1}")
  }

  func testAMarkResentUnderTheSameIdWaitsOnce() {
    let store = WatchInboxStore(fileURL: fileURL)
    store.append(markJSON: "{\"a\":1}", id: "e1")
    store.append(markJSON: "{\"a\":9}", id: "e1")

    XCTAssertEqual(store.pending(), [WatchInboxStore.Entry(id: "e1", json: "{\"a\":1}")])
  }

  func testRemovingDropsOnlyTheNamedMarks() {
    let store = WatchInboxStore(fileURL: fileURL)
    for id in ["e1", "s1", "e2"] { store.append(markJSON: "{}", id: id) }

    store.remove(ids: ["e1", "nope"])

    XCTAssertEqual(store.pending().map(\.id), ["s1", "e2"])
  }

  func testMarksSurviveARelaunch() {
    WatchInboxStore(fileURL: fileURL).append(markJSON: "{\"a\":1}", id: "e1")

    let relaunched = WatchInboxStore(fileURL: fileURL)
    XCTAssertEqual(relaunched.pending().map(\.id), ["e1"])

    relaunched.remove(ids: ["e1"])
    XCTAssertTrue(WatchInboxStore(fileURL: fileURL).pending().isEmpty)
  }

  func testTheSiteListRequestIsRememberedUntilCleared() {
    let store = WatchInboxStore(fileURL: fileURL)
    XCTAssertFalse(store.sitesRequested)

    store.sitesRequested = true
    XCTAssertTrue(WatchInboxStore(fileURL: fileURL).sitesRequested)

    store.sitesRequested = false
    XCTAssertFalse(WatchInboxStore(fileURL: fileURL).sitesRequested)
  }

  func testTakingTheSiteListRequestClearsItInTheSameStep() {
    let store = WatchInboxStore(fileURL: fileURL)
    XCTAssertFalse(store.takeSitesRequest())

    store.sitesRequested = true
    XCTAssertTrue(store.takeSitesRequest())
    XCTAssertFalse(store.sitesRequested)
    XCTAssertFalse(store.takeSitesRequest())
    // Cleared on disk too, not only in this object.
    XCTAssertFalse(WatchInboxStore(fileURL: fileURL).sitesRequested)
  }

  func testEveryRequestThatArrivesIsTakenOnce() {
    // Requests land on the session's queue while Dart takes them on the
    // main one: none may be cleared without being returned.
    let store = WatchInboxStore(fileURL: fileURL)
    var taken = 0
    for _ in 0..<200 {
      let arrives = DispatchQueue(label: "arrives")
      let done = expectation(description: "arrived")
      arrives.async {
        store.sitesRequested = true
        done.fulfill()
      }
      if store.takeSitesRequest() { taken += 1 }
      wait(for: [done], timeout: 5)
      if store.takeSitesRequest() { taken += 1 }
    }
    XCTAssertEqual(taken, 200)
  }

  /// Makes the inbox file one that is there and cannot be read, as every
  /// file of the app is before the phone's first unlock after a restart.
  private func closeFile() throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o000], ofItemAtPath: fileURL.path)
  }

  private func openFile() throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
  }

  func testAnInboxThatCannotBeReadYetIsNotWrittenOver() throws {
    // Two marks wait on disk, and the app is started before the phone is
    // unlocked. Taken for an empty inbox, the next save would write over
    // them, and the watch already counts them as delivered.
    let earlier = WatchInboxStore(fileURL: fileURL)
    earlier.append(markJSON: "{\"a\":1}", id: "e1")
    earlier.append(markJSON: "{\"a\":2}", id: "s1")
    try closeFile()

    let store = WatchInboxStore(fileURL: fileURL)
    XCTAssertTrue(store.pending().isEmpty)
    store.append(markJSON: "{\"a\":3}", id: "e2")
    store.sitesRequested = true
    // What arrived meanwhile is still handed over.
    XCTAssertEqual(store.pending().map(\.id), ["e2"])

    try openFile()

    XCTAssertEqual(store.pending().map(\.id), ["e1", "s1", "e2"])
    XCTAssertTrue(store.sitesRequested)
    // And all of it is on disk for the next launch.
    let relaunched = WatchInboxStore(fileURL: fileURL)
    XCTAssertEqual(relaunched.pending().map(\.id), ["e1", "s1", "e2"])
    XCTAssertTrue(relaunched.sitesRequested)
  }

  func testAMarkAcknowledgedBeforeTheFileOpenedDoesNotComeBack() throws {
    WatchInboxStore(fileURL: fileURL).append(markJSON: "{}", id: "e1")
    try closeFile()

    let store = WatchInboxStore(fileURL: fileURL)
    store.append(markJSON: "{}", id: "e2")
    store.remove(ids: ["e2"])
    try openFile()

    XCTAssertEqual(store.pending().map(\.id), ["e1"])
  }

  func testACorruptFileReadsAsEmptyAndIsReplaced() throws {
    try Data("not json".utf8).write(to: fileURL)

    let store = WatchInboxStore(fileURL: fileURL)
    XCTAssertTrue(store.pending().isEmpty)

    store.append(markJSON: "{}", id: "e1")
    XCTAssertEqual(WatchInboxStore(fileURL: fileURL).pending().map(\.id), ["e1"])
  }
}

/// A site list whose transfer failed is sent again (issue #637): the Dart
/// side counts a list as sent when it is queued, and the watch has no way
/// to know one was lost.
class WatchSiteListTransferTests: XCTestCase {
  private var inboxURL: URL!
  private var listURL: URL!

  override func setUp() {
    super.setUp()
    let folder = FileManager.default.temporaryDirectory
    inboxURL = folder.appendingPathComponent("watch-inbox-\(UUID().uuidString).json")
    listURL = folder.appendingPathComponent("watch-sites-\(UUID().uuidString).json")
    FileManager.default.createFile(atPath: listURL.path, contents: Data("{}".utf8))
  }

  override func tearDown() {
    try? FileManager.default.removeItem(at: inboxURL)
    try? FileManager.default.removeItem(at: listURL)
    super.tearDown()
  }

  private func owner() -> WatchSessionOwner {
    WatchSessionOwner(inbox: WatchInboxStore(fileURL: inboxURL))
  }

  func testAFailedTransferIsAskedForAgain() {
    let owner = owner()

    owner.fileTransferEnded(url: listURL, failed: true)

    XCTAssertTrue(owner.inbox.sitesRequested)
    XCTAssertFalse(FileManager.default.fileExists(atPath: listURL.path))
  }

  func testATransferThatArrivedAsksForNothing() {
    let owner = owner()

    owner.fileTransferEnded(url: listURL, failed: false)

    XCTAssertFalse(owner.inbox.sitesRequested)
    XCTAssertFalse(FileManager.default.fileExists(atPath: listURL.path))
  }

  func testATransferCancelledForANewerListIsNotAFailure() {
    let owner = owner()

    owner.noteCancelled(listURL)
    owner.fileTransferEnded(url: listURL, failed: true)

    XCTAssertFalse(owner.inbox.sitesRequested)
    // Only that one end is forgiven: the same file failing again is real.
    owner.fileTransferEnded(url: listURL, failed: true)
    XCTAssertTrue(owner.inbox.sitesRequested)
  }
}
