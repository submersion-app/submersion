import XCTest

@testable import SubmersionWatchCore

private final class CountingSink: RecordingSink {
    var data = Data()
    var flushes = 0
    func append(_ bytes: Data) { data.append(bytes) }
    func flush() { flushes += 1 }
}

final class RecordingTests: XCTestCase {
    private func sample(_ t: Float, heading: Float = 240, accuracy: Float = 10, field: Float = 45)
        -> RecordingSample
    {
        RecordingSample(
            t: t, qw: 1, qx: 0, qy: 0, qz: 0, ax: 0.01, ay: -0.02, az: 0.03, mx: field, my: 0,
            mz: 0, heading: heading, headingAccuracy: accuracy, flags: 1)
    }

    func testASampleIsSixtyBytesAndRoundTrips() throws {
        let original = RecordingSample(
            t: 12.5, qw: 0.5, qx: -0.5, qy: 0.25, qz: 0.75, ax: 0.1, ay: -0.2, az: 0.3, mx: 21,
            my: -33, mz: 40, heading: 247.5, headingAccuracy: 8, flags: 1)
        let bytes = original.encoded()
        XCTAssertEqual(bytes.count, RecordingSample.byteCount)
        XCTAssertEqual(RecordingSample.byteCount, 60)
        XCTAssertEqual(try XCTUnwrap(RecordingSample(bytes: bytes)), original)
    }

    func testTheBytesAreLittleEndian() {
        // 1.0 as a little-endian IEEE 754 single.
        XCTAssertEqual(Array(sample(1).encoded().prefix(4)), [0x00, 0x00, 0x80, 0x3F])
    }

    func testTooFewBytesIsNoSample() {
        XCTAssertNil(RecordingSample(bytes: Data(count: 59)))
    }

    func testTheWriterFlushesEveryTwentySamplesAndOnFinish() {
        let sink = CountingSink()
        let writer = RecordingWriter(sink: sink)
        for i in 0..<45 { writer.write(sample(Float(i) * 0.1)) }
        XCTAssertEqual(sink.flushes, 2)
        writer.finish()
        XCTAssertEqual(sink.flushes, 3)
        XCTAssertEqual(sink.data.count, 45 * 60)
    }

    func testNothingIsWrittenAfterFinish() {
        let sink = CountingSink()
        let writer = RecordingWriter(sink: sink)
        writer.write(sample(0))
        writer.finish()
        writer.write(sample(0.1))
        writer.finish()
        XCTAssertEqual(sink.data.count, 60)
        XCTAssertEqual(sink.flushes, 1)
    }

    func testASummaryOfASteadyTenHertzRecording() {
        var data = Data()
        for i in 0..<100 { data.append(sample(Float(i) * 0.1).encoded()) }
        let summary = RecordingSummary.read(data)
        XCTAssertEqual(summary.sampleCount, 100)
        XCTAssertEqual(summary.durationSeconds, 9.9, accuracy: 0.001)
        XCTAssertEqual(summary.longestGapSeconds, 0.1, accuracy: 0.001)
        XCTAssertEqual(summary.trustedHeadingShare, 1, accuracy: 0.001)
    }

    func testAGapIsTheLongestStepBetweenSamples() {
        var data = Data()
        for i in 0..<100 where !(40..<70).contains(i) {
            data.append(sample(Float(i) * 0.1).encoded())
        }
        let summary = RecordingSummary.read(data)
        XCTAssertEqual(summary.sampleCount, 70)
        XCTAssertEqual(summary.durationSeconds, 9.9, accuracy: 0.001)
        XCTAssertEqual(summary.longestGapSeconds, 3.1, accuracy: 0.001)
    }

    func testATrailingPartialRecordIsIgnored() {
        var data = Data()
        for i in 0..<10 { data.append(sample(Float(i) * 0.1).encoded()) }
        data.append(Data(count: 17))
        XCTAssertEqual(RecordingSummary.read(data).sampleCount, 10)
    }

    func testTheTrustedShareUsesTheCompassRule() {
        var data = Data()
        for i in 0..<10 { data.append(sample(Float(i) * 0.1).encoded()) }
        // No heading, a wide accuracy, and a field far from the Earth's.
        for i in 10..<14 { data.append(sample(Float(i) * 0.1, heading: -1).encoded()) }
        for i in 14..<17 { data.append(sample(Float(i) * 0.1, accuracy: 45).encoded()) }
        for i in 17..<20 { data.append(sample(Float(i) * 0.1, field: 180).encoded()) }
        XCTAssertEqual(RecordingSummary.read(data).trustedHeadingShare, 0.5, accuracy: 0.001)
    }

    func testAnEmptyOrTinyRecordingIsAllZeros() {
        let empty = RecordingSummary(
            durationSeconds: 0, sampleCount: 0, longestGapSeconds: 0, trustedHeadingShare: 0)
        XCTAssertEqual(RecordingSummary.read(Data()), empty)
        XCTAssertEqual(RecordingSummary.read(Data(count: 30)), empty)
    }

    func testOneSampleHasNoDurationOrGap() {
        let summary = RecordingSummary.read(sample(3).encoded())
        XCTAssertEqual(summary.sampleCount, 1)
        XCTAssertEqual(summary.durationSeconds, 0)
        XCTAssertEqual(summary.longestGapSeconds, 0)
    }

    func testTheHeaderRoundTripsWithAndWithoutAnEndReason() throws {
        var meta = RecordingMeta(
            version: 1, enteredMarkId: "E1", startedAt: Date(timeIntervalSince1970: 1_798_000_000),
            utcOffsetSeconds: -28_800, model: "Watch7,5", systemVersion: "27.2", wrist: "left",
            crown: "right", sampleHz: 10, endReason: nil)
        XCTAssertEqual(try XCTUnwrap(RecordingMeta.decode(meta.encoded())), meta)

        meta.endReason = .interrupted
        let decoded = try XCTUnwrap(RecordingMeta.decode(meta.encoded()))
        XCTAssertEqual(decoded.endReason, .interrupted)
        XCTAssertEqual(decoded.startedAt, meta.startedAt)
    }

    func testAHeaderThatIsNotOneIsNil() {
        XCTAssertNil(RecordingMeta.decode(Data("{}".utf8)))
        XCTAssertNil(RecordingMeta.decode(Data()))
    }

    func testTheFileNamesComeFromTheEntry() {
        XCTAssertEqual(RecordingFiles.metaName(for: "E1"), "E1.meta.json")
        XCTAssertEqual(RecordingFiles.samplesName(for: "E1"), "E1.bin")
    }
}
