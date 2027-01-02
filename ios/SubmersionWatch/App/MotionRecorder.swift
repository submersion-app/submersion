import CoreMotion
import Foundation
import WatchKit

/// A recording's samples file.
private final class FileSink: RecordingSink {
    private let handle: FileHandle

    init?(url: URL) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else { return nil }
        self.handle = handle
    }

    func append(_ data: Data) {
        try? handle.write(contentsOf: data)
    }

    func flush() {
        try? handle.synchronize()
    }

    func close() {
        try? handle.close()
    }
}

/// Records the watch's motion and compass through a dive, for the path
/// reconstruction that comes later. Recordings stay on the watch.
final class MotionRecorder {
    static let sampleHz = 10

    private let motion = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        return queue
    }()

    private var writer: RecordingWriter?
    private var sink: FileSink?
    private var meta: RecordingMeta?

    /// The newest compass accuracy in degrees, supplied by the app: Core
    /// Motion gives a heading but not how far off it may be.
    var headingAccuracy: () -> Double = { -1 }

    var isRecording: Bool { writer != nil }

    static var folder: URL {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Starts a recording for the dive [enteredMarkId] opened.
    func start(enteredMarkId: String, at start: Date) {
        guard writer == nil, motion.isDeviceMotionAvailable else { return }
        let device = WKInterfaceDevice.current()
        let meta = RecordingMeta(
            version: 1, enteredMarkId: enteredMarkId, startedAt: start,
            utcOffsetSeconds: TimeZone.current.secondsFromGMT(for: start), model: device.model,
            systemVersion: device.systemVersion,
            wrist: device.wristLocation == .left ? "left" : "right",
            crown: device.crownOrientation == .left ? "left" : "right",
            sampleHz: Self.sampleHz, endReason: nil)
        let samplesURL = Self.folder.appendingPathComponent(
            RecordingFiles.samplesName(for: enteredMarkId))
        guard let sink = FileSink(url: samplesURL) else { return }
        write(meta)
        let writer = RecordingWriter(sink: sink)
        self.meta = meta
        self.sink = sink
        self.writer = writer

        motion.deviceMotionUpdateInterval = 1.0 / Double(Self.sampleHz)
        // A watch with no compass has no magnetic frame, and asking for it
        // delivers nothing. Its samples carry a heading of -1.
        let frame: CMAttitudeReferenceFrame =
            CMMotionManager.availableAttitudeReferenceFrames().contains(.xMagneticNorthZVertical)
            ? .xMagneticNorthZVertical : .xArbitraryZVertical
        // Each sample is timed by the sensor, not by when this callback
        // runs or by a wall clock that can be corrected during the dive.
        let clock = SampleClock()
        motion.startDeviceMotionUpdates(using: frame, to: queue) {
            [weak self] sample, _ in
            guard let self, let sample else { return }
            let field = sample.magneticField
            let attitude = sample.attitude.quaternion
            let acceleration = sample.userAcceleration
            let seconds = clock.seconds(
                sensorTimestamp: sample.timestamp, sinceStart: Date().timeIntervalSince(start))
            writer.write(
                RecordingSample(
                    t: Float(seconds), qw: Float(attitude.w),
                    qx: Float(attitude.x), qy: Float(attitude.y), qz: Float(attitude.z),
                    ax: Float(acceleration.x), ay: Float(acceleration.y),
                    az: Float(acceleration.z), mx: Float(field.field.x),
                    my: Float(field.field.y), mz: Float(field.field.z),
                    heading: Float(sample.heading), headingAccuracy: Float(self.headingAccuracy()),
                    flags: field.accuracy == .uncalibrated
                        ? 0 : RecordingSample.fieldCalibrated))
        }
    }

    /// Ends the recording and returns what it holds. Nil when none ran.
    @discardableResult
    func finish(_ reason: RecordingMeta.EndReason) -> RecordingSummary? {
        guard let writer, var meta else { return nil }
        motion.stopDeviceMotionUpdates()
        // Let a sample already being written finish first.
        queue.waitUntilAllOperationsAreFinished()
        writer.finish()
        sink?.close()
        meta.endReason = reason
        write(meta)
        self.writer = nil
        self.sink = nil
        self.meta = nil
        return Self.summary(enteredMarkId: meta.enteredMarkId)
    }

    private func write(_ meta: RecordingMeta) {
        let url = Self.folder.appendingPathComponent(
            RecordingFiles.metaName(for: meta.enteredMarkId))
        try? meta.encoded().write(to: url, options: .atomic)
    }

    static func summary(enteredMarkId: String) -> RecordingSummary? {
        let url = folder.appendingPathComponent(RecordingFiles.samplesName(for: enteredMarkId))
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return RecordingSummary.read(data)
    }

    /// How many recordings the watch holds, and their size in bytes.
    static func stored() -> (count: Int, bytes: Int) {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let samples = files.filter { $0.pathExtension == "bin" }
        let bytes = files.reduce(0) {
            $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return (samples.count, bytes)
    }
}
