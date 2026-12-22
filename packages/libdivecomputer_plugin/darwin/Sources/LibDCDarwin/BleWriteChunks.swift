import Foundation

/// Splits a command write to fit one BLE packet (issue #5394).
///
/// Pure Foundation so it runs in the standalone native test runner. Twin of
/// Android's BleWriteChunks.kt, which takes the MTU; this one takes the payload
/// CoreBluetooth reports directly.
///
/// A write without response is a single ATT Write Command, and CoreBluetooth
/// does not fragment one: a value longer than
/// `maximumWriteValueLength(for: .withoutResponse)` never reaches the computer
/// whole. libdivecomputer sizes its writes for the MTU a protocol was designed
/// around (244 bytes of HDLC for Divesoft), so on a link that settled on a
/// smaller MTU the command goes out in pieces, and the serial framing on top
/// reassembles them. A write with response is not split: CoreBluetooth sends
/// an oversized one as a long write.
enum BleWriteChunks {
    /// The payload of the ATT default MTU (23 - 3), in force until an
    /// exchange raises it.
    static let minimumPayload = 20

    /// The largest attribute value ATT allows. A large MTU can report a
    /// longer payload, but no single write may carry more than this.
    static let maximumAttributeValue = 512

    static func split(_ data: Data, maxLength: Int) -> [Data] {
        // Nothing below the ATT minimum is a real limit; fall back to it so a
        // bad value can never produce zero-byte pieces.
        let payload = min(max(maxLength, minimumPayload), maximumAttributeValue)
        guard data.count > payload else { return [data] }
        return stride(from: data.startIndex, to: data.endIndex, by: payload).map { start in
            Data(data[start..<min(start + payload, data.endIndex)])
        }
    }
}
