import CoreML
import Foundation

// Checks two parts of the Core ML engine that need no model: reading a
// model's output whatever its memory layout (VisionPipeline.floats), and
// running a video's frames on several lanes (DecodeLanes). Prints `ok` or
// `FAIL` per case, and any failure exits 1.

/// Stands in for Flutter's type, which VisionPipeline.swift replies with.
struct FlutterStandardTypedData {
  let data: Data
  init(bytes: Data) { data = bytes }
  init(float32: Data) { data = float32 }
}

struct Stop: Error, Equatable { let at: Int }

@main
struct PipelineCheck {
  static var failures = 0

  static func check(_ name: String, _ condition: Bool) {
    print("\(condition ? "ok  " : "FAIL") \(name)")
    if !condition { failures += 1 }
  }

  /// An array of [shape] stored with [strides], each element holding its
  /// place in row-major order, and -1 in the padding.
  static func array(_ shape: [Int], strides: [Int], type: MLMultiArrayDataType) throws -> MLMultiArray {
    let size = zip(shape, strides).map { ($0 - 1) * $1 }.reduce(1, +)
    var offsets = [0]
    for (n, stride) in zip(shape, strides) {
      offsets = offsets.flatMap { base in (0..<n).map { base + $0 * stride } }
    }
    let bytes = type == .double ? 8 : 4
    let memory = UnsafeMutableRawPointer.allocate(byteCount: size * bytes, alignment: 16)
    for i in 0..<size {
      switch type {
      case .double: memory.storeBytes(of: -1, toByteOffset: i * 8, as: Double.self)
      case .int32: memory.storeBytes(of: -1, toByteOffset: i * 4, as: Int32.self)
      default: memory.storeBytes(of: -1, toByteOffset: i * 4, as: Float.self)
      }
    }
    for (value, offset) in offsets.enumerated() {
      switch type {
      case .double: memory.storeBytes(of: Double(value), toByteOffset: offset * 8, as: Double.self)
      case .int32: memory.storeBytes(of: Int32(value), toByteOffset: offset * 4, as: Int32.self)
      default: memory.storeBytes(of: Float(value), toByteOffset: offset * 4, as: Float.self)
      }
    }
    return try MLMultiArray(
      dataPointer: memory, shape: shape.map { NSNumber(value: $0) }, dataType: type,
      strides: strides.map { NSNumber(value: $0) }, deallocator: { $0.deallocate() })
  }

  static func reads(_ shape: [Int], _ strides: [Int], _ type: MLMultiArrayDataType = .float32) throws -> Bool {
    let count = shape.reduce(1, *)
    return VisionPipeline.floats(try array(shape, strides: strides, type: type)) == (0..<count).map { Float($0) }
  }

  static func checkFloats() throws {
    check("a contiguous output is read in order", try reads([1, 5, 40], [200, 40, 1]))
    check("a padded output skips its padding", try reads([1, 300, 91], [28800, 96, 1]))
    check("a padded double output is read", try reads([1, 7, 5], [56, 8, 1], .double))
    check("an output padded between values is read", try reads([1, 6, 3], [48, 8, 2]))
    check("a type with no quick path is read", try reads([1, 6, 3], [24, 4, 1], .int32))
    check("a single value is read", try reads([1], [1]))
    // The people detector's own shape, once per sampled frame. Value by
    // value it took about 12 ms; the bound is wide for a busy CI machine.
    let people = try array([1, 300, 91], strides: [28800, 96, 1], type: .float32)
    let start = Date()
    for _ in 0..<50 { _ = VisionPipeline.floats(people) }
    let each = Date().timeIntervalSince(start) * 1000 / 50
    check(String(format: "a padded output is read quickly (%.2f ms)", each), each < 3)
  }

  static func checkLanes() throws {
    var seen: [Int: Int] = [:]
    try DecodeLanes.run(count: 20, lanes: 3, makeWorker: { { $0 * 10 } }) { index, value in
      seen[index] = value
    }
    check("every item is used once, with its own result",
          seen == Dictionary(uniqueKeysWithValues: (0..<20).map { ($0, $0 * 10) }))

    var none = 0
    try DecodeLanes.run(count: 0, lanes: 3, makeWorker: { { $0 } }) { _, _ in none += 1 }
    check("no items ends at once", none == 0)

    let lock = NSLock()
    var workers = 0, running = 0, most = 0
    try DecodeLanes.run(count: 12, lanes: 3, makeWorker: {
      lock.lock(); workers += 1; lock.unlock()
      return { index in
        lock.lock(); running += 1; most = max(most, running); lock.unlock()
        usleep(5000)
        lock.lock(); running -= 1; lock.unlock()
        return index
      }
    }) { _, _ in }
    check("each lane makes one worker", workers == 3)
    check("the lanes run side by side, never more than asked", most > 1 && most <= 3)

    workers = 0
    try DecodeLanes.run(count: 2, lanes: 3, makeWorker: {
      lock.lock(); workers += 1; lock.unlock()
      return { $0 }
    }) { _, _ in }
    check("no more lanes than items", workers == 2)

    // An error on either side stops the rest, and nothing runs on after it.
    var started = 0
    running = 0
    func slow(_ index: Int, failing: Int?) throws -> Int {
      lock.lock(); started += 1; running += 1; lock.unlock()
      defer { lock.lock(); running -= 1; lock.unlock() }
      usleep(5000)
      if index == failing { throw Stop(at: index) }
      return index
    }
    var thrown: Stop?
    do {
      try DecodeLanes.run(count: 200, lanes: 3, makeWorker: { { try slow($0, failing: 4) } }) { _, _ in }
    } catch let stop as Stop { thrown = stop }
    check("a lane's error is thrown", thrown == Stop(at: 4))
    check("a lane's error stops the rest first", started < 200 && running == 0)

    started = 0
    thrown = nil
    do {
      try DecodeLanes.run(count: 200, lanes: 3, makeWorker: { { try slow($0, failing: nil) } }) { index, _ in
        throw Stop(at: -1)
      }
    } catch let stop as Stop { thrown = stop }
    check("the user's error is thrown", thrown == Stop(at: -1))
    check("the user's error stops the rest first", started < 200 && running == 0)
  }

  static func checkFrames() {
    let frames = DecodeLanes.byFrame([500, 250, nil, 500, 0, 250])
    check("moments of one frame share it, in the video's order",
          frames.map { $0.ms } == [0, 250, 500] && frames.map { $0.moments } == [[4], [1, 5], [0, 3]])
    check("no moments make no frames", DecodeLanes.byFrame([]).isEmpty)
  }

  /// The moments at [times] named on [lanes], the frames in [unread] not
  /// readable and those in [once] not readable the first time, with the
  /// app in the foreground for the first [active] times it is asked: the
  /// replies, `-` for a missing one, or a failure's code.
  static func named(
    _ times: [Int?], unread: Set<Int> = [], once: Set<Int> = [], active: Int = .max, lanes: Int = 1
  ) -> String {
    let lock = NSLock()
    var asked = 0
    var failing = once
    do {
      let replies = try DecodeLanes.nameMoments(
        at: times, lanes: lanes,
        stillWanted: {
          lock.lock(); defer { lock.unlock() }
          asked += 1
          return asked <= active
        },
        makeWorker: { { (ms: Int, moments: [Int]) -> [Int?]? in
          lock.lock(); defer { lock.unlock() }
          if unread.contains(ms) || failing.remove(ms) != nil { return nil }
          return moments.map { $0 * 10 }
        } },
        name: { "\($0)" })
      return replies.map { $0 ?? "-" }.joined(separator: " ")
    } catch { return (error as? VisionError)?.code ?? "\(error)" }
  }

  static func checkMoments() {
    check("each moment gets its own reply", named([500, 250, nil, 500]) == "0 10 - 30")
    check("a frame that cannot be read leaves its moments out", named([0, 250], unread: [250]) == "0 -")
    check("no frame read at all is a failure", named([0, 250], unread: [0, 250]) == "decode_failed")
    check("a scan stopped at once is not_foreground", named([0], active: 0) == "not_foreground")
    // The app left while the frame was decoded, which is why it failed:
    // the chunk must not count as scanned (review of PR #6257).
    check("a frame lost as the app left is not_foreground, not decode_failed",
          named([0], unread: [0], active: 1) == "not_foreground")
    check("a frame lost just before the app was marked inactive is the same",
          named([0], unread: [0], active: 2) == "not_foreground")
    // A decoder interrupted for a moment fails the frames under way on
    // every lane: they are read again, or their animals would be lost.
    check("frames that fail once are read again",
          named([500, 0, 250, 0], once: [0, 250, 500], lanes: 3) == "0 10 20 30")
    check("one that fails again is left out", named([0, 250], unread: [250], once: [0]) == "0 -")
    check("leaving before a frame is read again is not_foreground",
          named([0], once: [0], active: 2) == "not_foreground")
    check("leaving as it fails again is not_foreground",
          named([0], unread: [0], active: 3) == "not_foreground")
    for active in 1...5 {
      check("leaving with a frame named and one lost is not a whole chunk (\(active))",
            named([0, 250], unread: [250], active: active) == "not_foreground")
    }
    check("leaving after every frame was read and named keeps them", named([0], active: 2) == "0")
  }

  static func main() throws {
    try checkFloats()
    try checkLanes()
    checkFrames()
    checkMoments()
    if failures > 0 {
      print("pipeline: \(failures) failed")
      exit(1)
    }
    print("pipeline: ok")
  }
}
