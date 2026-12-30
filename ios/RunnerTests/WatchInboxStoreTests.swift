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

  func testACorruptFileReadsAsEmptyAndIsReplaced() throws {
    try Data("not json".utf8).write(to: fileURL)

    let store = WatchInboxStore(fileURL: fileURL)
    XCTAssertTrue(store.pending().isEmpty)

    store.append(markJSON: "{}", id: "e1")
    XCTAssertEqual(WatchInboxStore(fileURL: fileURL).pending().map(\.id), ["e1"])
  }
}
