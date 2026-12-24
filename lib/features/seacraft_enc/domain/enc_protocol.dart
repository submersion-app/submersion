import 'dart:convert';
import 'dart:typed_data';

import 'package:submersion/core/utils/utf8_or_latin1.dart';

/// The Seacraft ENC console's line protocol over its Bluetooth serial
/// characteristic (design spec 2026-12-09-seacraft-enc-ble-import-design.md,
/// "The console protocol"). Pure: no Bluetooth, no timing.

/// A response from the console that does not follow the protocol: a block
/// whose checksum does not match, an unexpected line, a short file.
class EncProtocolException implements Exception {
  final String message;

  const EncProtocolException(this.message);

  @override
  String toString() => 'EncProtocolException: $message';
}

/// CRC-16/CCITT-FALSE: polynomial 0x1021, initial value 0xFFFF, no
/// reflection, no final XOR. The console appends it to every block.
int crc16CcittFalse(List<int> data) {
  var crc = 0xFFFF;
  for (final byte in data) {
    crc ^= (byte & 0xFF) << 8;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 0x8000) != 0
          ? ((crc << 1) ^ 0x1021) & 0xFFFF
          : (crc << 1) & 0xFFFF;
    }
  }
  return crc;
}

/// The commands this app sends. All of them only read.
abstract final class EncCommands {
  /// Ends whatever the console was doing.
  static const brk = '@BRK#';

  /// Lists the `DATA` folder: one `<name> <size>` line per file.
  static const list = '@LST DATA #';

  /// The next block of the file being read.
  static const nextBlock = '@DP#';

  static final _routeNumber = RegExp(r'^\d{3}$');
  static final _fileName = RegExp(r'^[A-Za-z0-9]+(\.[A-Za-z0-9]+)?$');

  /// Reads route [number]'s recording, `DATA/<number>.DAT`.
  static String readRoute(String number) {
    if (!_routeNumber.hasMatch(number)) {
      throw ArgumentError.value(number, 'number', 'not a three-digit route');
    }
    return '@RD $number#';
  }

  /// Reads `DATA/<fileName>`, e.g. `013.LOC`.
  static String readFile(String fileName) {
    if (!_fileName.hasMatch(fileName)) {
      throw ArgumentError.value(fileName, 'fileName', 'not a console file');
    }
    return '@RBF DATA/$fileName#';
  }
}

/// [command] as the bytes to write. Every command but the block request ends
/// in CRLF, matching what the official app sends.
Uint8List encodeEncCommand(String command) =>
    ascii.encode(command == EncCommands.nextBlock ? command : '$command\r\n');

/// Turns the notification stream into the console's lines.
///
/// A line ends at CRLF only: a block carries a bare LF between its Base64
/// and its checksum, and a notification may end anywhere, even between the
/// CR and the LF.
class EncLineFramer {
  final _buffer = <int>[];

  /// Adds [chunk] and returns every line it completed, without the CRLF.
  List<String> add(List<int> chunk) {
    final lines = <String>[];
    for (final byte in chunk) {
      if (byte == 0x0A && _buffer.isNotEmpty && _buffer.last == 0x0D) {
        _buffer.removeLast();
        // Decoded only once the line is whole, so a multi-byte UTF-8
        // character split across notifications stays intact.
        lines.add(decodeUtf8OrLatin1(_buffer));
        _buffer.clear();
      } else {
        _buffer.add(byte);
      }
    }
    return lines;
  }

  /// Drops a partial line, e.g. after a command was abandoned.
  void reset() => _buffer.clear();
}

final _hex4 = RegExp(r'^[0-9A-Fa-f]{4}$');

/// The bytes of one block line, `:<base64>` optionally followed by
/// `\n@<crc>`. The checksum is verified when present.
///
/// Throws [EncProtocolException] for a line that is not a block, Base64 that
/// does not decode, or a checksum that does not match.
Uint8List decodeEncBlock(String line) {
  if (!line.startsWith(':')) {
    throw EncProtocolException('expected a data block, got "$line"');
  }
  final separator = line.indexOf('\n@');
  final payload = separator < 0
      ? line.substring(1)
      : line.substring(1, separator);
  final Uint8List bytes;
  try {
    bytes = base64.decode(payload);
  } on FormatException {
    throw const EncProtocolException('data block is not valid Base64');
  }
  if (separator >= 0) {
    final checksum = line.substring(separator + 2);
    if (!_hex4.hasMatch(checksum)) {
      throw EncProtocolException('malformed block checksum "$checksum"');
    }
    final expected = int.parse(checksum, radix: 16);
    final actual = crc16CcittFalse(bytes);
    if (actual != expected) {
      throw EncProtocolException(
        'block checksum mismatch: got '
        '${actual.toRadixString(16)}, expected $checksum',
      );
    }
  }
  return bytes;
}

final _listingLine = RegExp(r'^\s*(\S+)\s+(\d+)\s*$');

/// A directory entry, or null for a line that is not one (the `LST:`
/// header, an empty line).
({String name, int size})? parseEncListingLine(String line) {
  final match = _listingLine.firstMatch(line);
  if (match == null) return null;
  final size = int.tryParse(match.group(2)!);
  if (size == null) return null;
  return (name: match.group(1)!, size: size);
}
