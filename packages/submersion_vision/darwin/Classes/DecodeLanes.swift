import Foundation

/// Work on a video's frames done side by side: each lane decodes one frame
/// at a time while the caller names what the lanes have ready, so neither
/// waits for the other. Needs only Foundation, so tool/check_pipeline.sh
/// can build it on its own.
enum DecodeLanes {
  /// The moments of [times] by the frame they are in, in the video's order:
  /// a frame several animals are in is decoded once. Nil times are left out.
  static func byFrame(_ times: [Int?]) -> [(ms: Int, moments: [Int])] {
    var frames: [Int: [Int]] = [:]
    for (moment, ms) in times.enumerated() {
      if let ms = ms { frames[ms, default: []].append(moment) }
    }
    return frames.keys.sorted().map { ($0, frames[$0] ?? []) }
  }

  /// Runs the items 0 to [count] - 1 through at most [lanes] workers, each
  /// made by [makeWorker] on its own lane and used only there, and hands
  /// each result to [use] on the calling thread, in the order they are
  /// ready. The first error of a worker or of [use] is thrown once every
  /// lane has stopped: nothing runs on after this returns.
  static func run<Output>(
    count: Int, lanes: Int, makeWorker: @escaping () -> (Int) throws -> Output,
    use: (Int, Output) throws -> Void
  ) throws {
    let state = State<Output>(count: count)
    let queue = DispatchQueue(
      label: "app.submersion.vision.decode", qos: .userInitiated, attributes: .concurrent)
    let group = DispatchGroup()
    for _ in 0..<min(max(lanes, 1), count) {
      queue.async(group: group) {
        let work = autoreleasepool { makeWorker() }
        while let index = state.take() {
          // Per item, so a decoded frame is freed before the next one.
          autoreleasepool { state.finish(index, Result { try work(index) }) }
        }
      }
    }
    defer {
      state.stop()
      group.wait()
    }
    for _ in 0..<count {
      let (index, result) = state.next()
      try use(index, try result.get())
    }
  }

  /// What the lanes and the caller share, under one lock.
  private final class State<Output> {
    private let condition = NSCondition()
    private let count: Int
    private var taken = 0
    private var stopped = false
    private var ready: [(Int, Result<Output, Error>)] = []

    init(count: Int) { self.count = count }

    /// The next item to work on; nil when none is left or the run stopped.
    func take() -> Int? {
      condition.lock()
      defer { condition.unlock() }
      guard !stopped, taken < count else { return nil }
      taken += 1
      return taken - 1
    }

    /// A failed item stops the lanes from taking more.
    func finish(_ index: Int, _ result: Result<Output, Error>) {
      condition.lock()
      defer { condition.unlock() }
      if case .failure = result {
        stopped = true
        // Before the results still waiting: they will not be used.
        ready.insert((index, result), at: 0)
      } else {
        ready.append((index, result))
      }
      condition.signal()
    }

    /// The next result, waited for.
    func next() -> (Int, Result<Output, Error>) {
      condition.lock()
      defer { condition.unlock() }
      while ready.isEmpty { condition.wait() }
      return ready.removeFirst()
    }

    func stop() {
      condition.lock()
      defer { condition.unlock() }
      stopped = true
    }
  }
}
