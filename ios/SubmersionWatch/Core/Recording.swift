import Foundation

/// What a recording is about, kept beside its samples as JSON. Written when
/// the recording starts and again when it ends.
public struct RecordingMeta: Codable, Equatable, Sendable {
    public enum EndReason: String, Codable, Sendable {
        /// The diver tapped Surfaced.
        case surfaced

        /// Another app took the watch's one workout session.
        case interrupted

        /// Six hours passed with no Surfaced tap.
        case timeLimit
    }

    /// The format of the samples file.
    public var version: Int

    /// The "Entered water" mark the recording belongs to.
    public var enteredMarkId: String

    /// The instant sample time 0 stands for.
    public var startedAt: Date
    public var utcOffsetSeconds: Int
    public var model: String
    public var systemVersion: String

    /// Which wrist the watch is set to, "left" or "right".
    public var wrist: String

    /// Which side the Digital Crown is on, "left" or "right".
    public var crown: String
    public var sampleHz: Int

    /// Nil while the recording runs, and for one that ended without the app
    /// (a crash, a dead battery).
    public var endReason: EndReason?

    public init(
        version: Int, enteredMarkId: String, startedAt: Date, utcOffsetSeconds: Int, model: String,
        systemVersion: String, wrist: String, crown: String, sampleHz: Int, endReason: EndReason?
    ) {
        self.version = version
        self.enteredMarkId = enteredMarkId
        self.startedAt = startedAt
        self.utcOffsetSeconds = utcOffsetSeconds
        self.model = model
        self.systemVersion = systemVersion
        self.wrist = wrist
        self.crown = crown
        self.sampleHz = sampleHz
        self.endReason = endReason
    }

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }

    public static func decode(_ data: Data) -> RecordingMeta? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(RecordingMeta.self, from: data)
    }
}

/// A recording is two files named after its "Entered water" mark.
public enum RecordingFiles {
    public static func metaName(for enteredMarkId: String) -> String {
        "\(enteredMarkId).meta.json"
    }

    public static func samplesName(for enteredMarkId: String) -> String {
        "\(enteredMarkId).bin"
    }
}

/// One reading of the watch's motion sensors: fourteen 32-bit floats and a
/// flags word, little endian, 60 bytes.
public struct RecordingSample: Equatable, Sendable {
    public static let byteCount = 60

    /// Bit 0 of [flags]: the magnetic field is calibrated.
    public static let fieldCalibrated: UInt32 = 1

    /// Seconds since the recording started.
    public var t: Float

    /// The watch's attitude as a quaternion, against magnetic north.
    public var qw, qx, qy, qz: Float

    /// The acceleration the wearer gives the watch, gravity removed, in g.
    public var ax, ay, az: Float

    /// The magnetic field, in microtesla.
    public var mx, my, mz: Float

    /// Magnetic degrees, or -1 when the watch had no heading.
    public var heading: Float

    /// The heading's accuracy in degrees, or -1 when it is not valid.
    public var headingAccuracy: Float
    public var flags: UInt32

    public init(
        t: Float, qw: Float, qx: Float, qy: Float, qz: Float, ax: Float, ay: Float, az: Float,
        mx: Float, my: Float, mz: Float, heading: Float, headingAccuracy: Float, flags: UInt32
    ) {
        self.t = t
        self.qw = qw
        self.qx = qx
        self.qy = qy
        self.qz = qz
        self.ax = ax
        self.ay = ay
        self.az = az
        self.mx = mx
        self.my = my
        self.mz = mz
        self.heading = heading
        self.headingAccuracy = headingAccuracy
        self.flags = flags
    }

    private var floats: [Float] {
        [t, qw, qx, qy, qz, ax, ay, az, mx, my, mz, heading, headingAccuracy]
    }

    public func encoded() -> Data {
        var data = Data(capacity: Self.byteCount)
        // The float after the thirteen named ones is reserved, so a later
        // format can add a reading without changing the record's size.
        for word in floats.map(\.bitPattern) + [Float(0).bitPattern, flags] {
            withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// Reads the first 60 bytes of [bytes]. Nil when there are fewer.
    public init?(bytes: Data) {
        guard bytes.count >= Self.byteCount else { return nil }
        let words: [UInt32] = bytes.withUnsafeBytes { raw in
            (0..<Self.byteCount / 4).map {
                UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))
            }
        }
        let value = { (index: Int) in Float(bitPattern: words[index]) }
        self.init(
            t: value(0), qw: value(1), qx: value(2), qy: value(3), qz: value(4), ax: value(5),
            ay: value(6), az: value(7), mx: value(8), my: value(9), mz: value(10),
            heading: value(11), headingAccuracy: value(12), flags: words[14])
    }
}

/// Where a recording's samples go.
public protocol RecordingSink {
    func append(_ data: Data)

    /// Makes what was appended survive a crash or a dead battery.
    func flush()
}

/// Appends samples to a sink, flushing every [flushEvery] so that at most
/// that many samples (two seconds at ten a second) can be lost.
public final class RecordingWriter {
    private let sink: RecordingSink
    private let flushEvery: Int
    private var written = 0
    private var finished = false

    public init(sink: RecordingSink, flushEvery: Int = 20) {
        self.sink = sink
        self.flushEvery = max(1, flushEvery)
    }

    public func write(_ sample: RecordingSample) {
        guard !finished else { return }
        sink.append(sample.encoded())
        written += 1
        if written % flushEvery == 0 { sink.flush() }
    }

    public func finish() {
        guard !finished else { return }
        finished = true
        sink.flush()
    }
}
