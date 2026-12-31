import 'dart:typed_data';

/// Which stored transmitter serials of a Shearwater Teric dive the old parser
/// reversed (issue #5782).
///
/// libdivecomputer reverses the three BCD digit pairs of every Teric tank
/// serial. Teric logs of log version 16 and newer store the serial in the
/// order printed on the transmitter, as every other Shearwater does: the
/// transmitter labelled 180777 holds the bytes 18 07 77, and the app stored
/// it as 770718. The fork's parser now keeps the order for those logs
/// (patch 0017), so a fresh download is right; this reads a stored download's
/// raw bytes to tell which serials already in the library are reversed.
///
/// It walks the log the way the native parser does
/// (src/shearwater_predator_parser.c, shearwater_predator_parser_cache), so
/// the two agree on every byte it reads.

/// Teric logs of this log version and newer store serials in label order.
const int tericLabelOrderLogVersion = 16;

const int _recordSize = 32;
const int _opening4 = 0x14;
const int _opening5 = 0x15;
const int _opening6 = 0x16;
const int _opening7 = 0x17;
const int _finalRecord = 0xFF;
const int _modelTeric = 8;

/// Maps each serial the old parser stored for this log, reversed, to the
/// serial printed on the transmitter: `{'770718': '180777'}`. Values are the
/// stored text, the decimal integer libdivecomputer reports.
///
/// Empty unless [raw] is a Teric log of log version
/// [tericLabelOrderLogVersion] or newer in Petrel Native Format: older Teric
/// logs keep the reversal, and no other model was ever reversed. A serial
/// that reads the same reversed is left out, and so is a reversed value that
/// is another transmitter's serial in the same log, which rewriting would
/// corrupt.
Map<String, String> tericSerialCorrections(Uint8List raw) {
  // A Petrel-family log that does not open with FFFF is Petrel Native
  // Format: 32-byte records, the record type in the first byte.
  if (raw.length < 2 || (raw[0] == 0xFF && raw[1] == 0xFF)) return const {};

  var logVersion = 0;
  int? model;
  final serials = List<int>.filled(4, 0);
  for (
    var offset = 0;
    offset + _recordSize <= raw.length;
    offset += _recordSize
  ) {
    final type = raw[offset];
    if (type == _opening4) {
      logVersion = raw[offset + 16];
    } else if (type == _opening5 && logVersion >= 9) {
      serials[0] = _bcd(raw, offset + 1);
      serials[1] = _bcd(raw, offset + 10);
    } else if (type == _opening6 && logVersion >= 13) {
      serials[2] = _bcd(raw, offset + 25);
    } else if (type == _opening7 && logVersion >= 13) {
      serials[3] = _bcd(raw, offset + 4);
    } else if (type == _finalRecord) {
      model = raw[offset + 13];
    }
  }
  if (model != _modelTeric || logVersion < tericLabelOrderLogVersion) {
    return const {};
  }

  final canonical = {
    for (final s in serials)
      if (s != 0) s.toString(),
  };
  final out = <String, String>{};
  for (final serial in serials) {
    if (serial == 0) continue;
    final reversed = reverseSerialDigitPairs(serial).toString();
    final label = serial.toString();
    if (reversed == label || canonical.contains(reversed)) continue;
    out[reversed] = label;
  }
  return out;
}

/// The old parser's Teric fix: the three two-digit pairs of [serial] in
/// reverse order. Its own inverse.
int reverseSerialDigitPairs(int serial) =>
    (serial ~/ 10000) % 100 +
    ((serial ~/ 100) % 100) * 100 +
    (serial % 100) * 10000;

/// Three BCD bytes at [offset] as a decimal integer, as libdivecomputer's
/// array_convert_bcd2dec reads them.
int _bcd(Uint8List raw, int offset) {
  var value = 0;
  for (var i = 0; i < 3; i++) {
    final b = raw[offset + i];
    value = value * 100 + (b >> 4) * 10 + (b & 0x0F);
  }
  return value;
}
