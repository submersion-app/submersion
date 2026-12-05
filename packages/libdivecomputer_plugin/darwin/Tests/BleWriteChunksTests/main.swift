import Foundation

// Standalone test runner for BleWriteChunks (no XCTest: the LibDCDarwin
// package cannot build under SwiftPM because it depends on Flutter modules
// only present in the CocoaPods build). Run via darwin/run_native_tests.sh.
//
// Issue #5394: a write-without-response larger than what CoreBluetooth can
// carry in one packet (maximumWriteValueLength(for: .withoutResponse)) is
// split, as the Android twin (BleWriteChunksTest.kt) does by MTU.

var failures = 0

func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    if condition {
        print("PASS: \(message)")
    } else {
        print("FAIL: \(message) (main.swift:\(line))")
        failures += 1
    }
}

func bytes(_ count: Int) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0) })
}

// 1. A write that fits goes out whole.
do {
    let data = bytes(20)
    let chunks = BleWriteChunks.split(data, maxLength: 20)
    expect(chunks == [data], "fits: a write within the limit is one piece")
}

// 2. A larger write is split in order and reassembles to the original.
do {
    let data = bytes(27)
    let chunks = BleWriteChunks.split(data, maxLength: 20)
    expect(chunks.map(\.count) == [20, 7], "split: 27 bytes at 20 give 20 + 7")
    expect(chunks.reduce(Data(), +) == data, "split: the pieces reassemble in order")
    expect(chunks.allSatisfy { $0.startIndex == 0 },
           "split: every piece is re-based at index 0")
}

// 3. An exact multiple leaves no empty tail.
do {
    let chunks = BleWriteChunks.split(bytes(40), maxLength: 20)
    expect(chunks.map(\.count) == [20, 20], "multiple: no empty trailing piece")
}

// 4. A full 244-byte HDLC buffer fits a 247-byte MTU's 244-byte payload.
do {
    let chunks = BleWriteChunks.split(bytes(244), maxLength: 244)
    expect(chunks.count == 1, "hdlc: 244 bytes fit a 244-byte payload")
}

// 5. A limit below the ATT minimum payload falls back to it rather than
// looping on zero-byte pieces.
do {
    let chunks = BleWriteChunks.split(bytes(45), maxLength: 0)
    expect(chunks.map(\.count) == [20, 20, 5], "implausible: falls back to 20 bytes")
}

// 6a. No piece exceeds 512 bytes, the largest attribute value ATT allows,
// whatever limit CoreBluetooth reports.
do {
    let chunks = BleWriteChunks.split(bytes(600), maxLength: 524)
    expect(chunks.map(\.count) == [512, 88], "cap: pieces never exceed 512 bytes")
}

// 6. An empty write goes out as is.
do {
    let chunks = BleWriteChunks.split(Data(), maxLength: 20)
    expect(chunks.count == 1 && chunks[0].isEmpty, "empty: one empty piece")
}

// 7. A slice that does not start at index 0 is split by its own bounds.
do {
    let whole = bytes(50)
    let slice = whole[10..<37]
    let chunks = BleWriteChunks.split(slice, maxLength: 20)
    expect(chunks.map(\.count) == [20, 7], "slice: split by the slice's own length")
    expect(chunks.reduce(Data(), +) == Data(slice), "slice: pieces hold the slice's bytes")
}

if failures == 0 {
    print("All BleWriteChunks tests passed.")
    exit(0)
} else {
    print("\(failures) BleWriteChunks test(s) FAILED.")
    exit(1)
}
