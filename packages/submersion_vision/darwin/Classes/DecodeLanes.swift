import Foundation

/// Work on a video's frames done side by side: each lane decodes one frame
/// at a time while the caller names what the lanes have ready, so neither
/// waits for the other. Uses no model and no video itself, so
/// tool/check_pipeline.sh can check it.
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

  /// Names the animals of a video at [times], one reply per moment, nil
  /// for one that could not be read. A worker of [makeWorker] decodes the
  /// frame at a time and returns the crop of each moment asked for, nil for
  /// one too small to read, or nil when the frame cannot be read; [name]
  /// runs on the calling thread. Throws `notForeground` once [stillWanted]
  /// is false, and `decodeFailed` when no frame at all could be read.
  ///
  /// A frame that fails is tried once more after the others, on its own: a
  /// decoder interrupted for a moment, as when the system suspends the app,
  /// fails what every lane was reading, and an animal with no crop is left
  /// out of the video for good.
  static func nameMoments<Crop, Reply>(
    at times: [Int?], lanes: Int, stillWanted: @escaping () -> Bool,
    makeWorker: @escaping () -> (_ ms: Int, _ moments: [Int]) throws -> [Crop?]?,
    name: (Crop) throws -> Reply
  ) throws -> [Reply?] {
    let frames = byFrame(times)
    var replies = [Reply?](repeating: nil, count: times.count)
    func nameAll(_ index: Int, _ crops: [Crop?]) throws {
      for (moment, crop) in zip(frames[index].moments, crops) {
        if !stillWanted() { throw VisionError.notForeground }
        // None for a crop too small to read: that fish is simply not named.
        guard let crop = crop else { continue }
        replies[moment] = try autoreleasepool { try name(crop) }
      }
    }

    var lost: [Int] = []
    try run(count: frames.count, lanes: lanes, makeWorker: {
      let work = makeWorker()
      return { index -> [Crop?]? in
        if !stillWanted() { throw VisionError.notForeground }
        return try work(frames[index].ms, frames[index].moments)
      }
    }) { index, crops in
      if let crops = crops { return try nameAll(index, crops) }
      // Lost because the app left, not because the file is bad.
      if !stillWanted() { throw VisionError.notForeground }
      lost.append(index)
    }
    guard !lost.isEmpty else { return replies }

    // A new worker: the lanes' own may be what was interrupted.
    let work = makeWorker()
    var unread = 0
    for index in lost.sorted() {
      if !stillWanted() { throw VisionError.notForeground }
      let crops = try autoreleasepool { try work(frames[index].ms, frames[index].moments) }
      if let crops = crops {
        try nameAll(index, crops)
      } else {
        unread += frames[index].moments.count
      }
    }
    // The decoder can stop just before the app is marked inactive, so a
    // lost frame is asked about once more before the rest counts as whole.
    if unread > 0, !stillWanted() { throw VisionError.notForeground }
    if unread == times.count { throw VisionError.decodeFailed("no frame could be read") }
    return replies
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
