import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/seacraft_enc/domain/enc_protocol.dart';

/// A block line as the console sends it: `:<base64>\n@<crc>`.
String blockLine(List<int> bytes, {int? crc}) {
  final checksum = (crc ?? crc16CcittFalse(bytes))
      .toRadixString(16)
      .toUpperCase()
      .padLeft(4, '0');
  return ':${base64.encode(bytes)}\n@$checksum';
}

void main() {
  group('crc16CcittFalse', () {
    test('matches the standard check value', () {
      expect(crc16CcittFalse(ascii.encode('123456789')), 0x29B1);
    });

    test('is 0xFFFF for no bytes', () {
      expect(crc16CcittFalse(const []), 0xFFFF);
    });
  });

  group('EncLineFramer', () {
    test('splits on CRLF and keeps a bare LF inside a line', () {
      final framer = EncLineFramer();
      final lines = framer.add(ascii.encode('!FB\r\n:QUJD\n@1234\r\n'));
      expect(lines, ['!FB', ':QUJD\n@1234']);
    });

    test('joins a line split at every byte', () {
      final framer = EncLineFramer();
      final input = ascii.encode('LST:\r\n001.DAT 3132\r\n\r\n.END\r\n');
      final lines = <String>[];
      for (final byte in input) {
        lines.addAll(framer.add(Uint8List.fromList([byte])));
      }
      expect(lines, ['LST:', '001.DAT 3132', '', '.END']);
    });

    test('holds a CR at the end of a chunk until the LF arrives', () {
      final framer = EncLineFramer();
      expect(framer.add(ascii.encode('.END\r')), isEmpty);
      expect(framer.add(ascii.encode('\n')), ['.END']);
    });

    test('reads a UTF-8 line whose umlaut is split across chunks (#6035)', () {
      final framer = EncLineFramer();
      final input = utf8.encode('@Mühle\r\n');
      final lines = <String>[];
      for (final byte in input) {
        lines.addAll(framer.add(Uint8List.fromList([byte])));
      }
      expect(lines, ['@Mühle']);
    });

    test('still reads a line the console sent as Latin-1 (#6035)', () {
      final framer = EncLineFramer();
      expect(framer.add(latin1.encode('@Mühle\r\n')), ['@Mühle']);
    });

    test('reset drops a partial line', () {
      final framer = EncLineFramer();
      framer.add(ascii.encode('garb'));
      framer.reset();
      expect(framer.add(ascii.encode('.END\r\n')), ['.END']);
    });
  });

  group('encodeEncCommand', () {
    test('terminates commands with CRLF', () {
      expect(ascii.decode(encodeEncCommand(EncCommands.brk)), '@BRK#\r\n');
      expect(
        ascii.decode(encodeEncCommand(EncCommands.list)),
        '@LST DATA #\r\n',
      );
      expect(
        ascii.decode(encodeEncCommand(EncCommands.readRoute('013'))),
        '@RD 013#\r\n',
      );
      expect(
        ascii.decode(encodeEncCommand(EncCommands.readFile('013.LOC'))),
        '@RBF DATA/013.LOC#\r\n',
      );
    });

    test('sends the block request without a line end, as the app does', () {
      expect(ascii.decode(encodeEncCommand(EncCommands.nextBlock)), '@DP#');
    });

    test('rejects a route number that is not three digits', () {
      expect(() => EncCommands.readRoute('13'), throwsArgumentError);
      expect(() => EncCommands.readRoute('01#'), throwsArgumentError);
    });

    test('rejects a file name that could escape the command', () {
      expect(() => EncCommands.readFile('013.T#'), throwsArgumentError);
      expect(() => EncCommands.readFile('../x'), throwsArgumentError);
      expect(() => EncCommands.readFile(''), throwsArgumentError);
    });
  });

  group('decodeEncBlock', () {
    test('decodes the payload and verifies the checksum', () {
      final bytes = List<int>.generate(72, (i) => (i * 7) & 0xFF);
      expect(decodeEncBlock(blockLine(bytes)), bytes);
    });

    test('accepts a lower-case checksum', () {
      final bytes = [1, 2, 3, 4, 5];
      final line = blockLine(bytes).toLowerCase().replaceFirst(
        ':${base64.encode(bytes).toLowerCase()}',
        ':${base64.encode(bytes)}',
      );
      expect(decodeEncBlock(line), bytes);
    });

    test('rejects a checksum that does not match', () {
      final bytes = [1, 2, 3];
      final bad = (crc16CcittFalse(bytes) ^ 1);
      expect(
        () => decodeEncBlock(blockLine(bytes, crc: bad)),
        throwsA(isA<EncProtocolException>()),
      );
    });

    test('accepts a block without a checksum', () {
      expect(decodeEncBlock(':AQID'), [1, 2, 3]);
    });

    test('rejects a line that is not a block', () {
      expect(() => decodeEncBlock('!FB'), throwsA(isA<EncProtocolException>()));
      expect(
        () => decodeEncBlock(':not base64!\n@0000'),
        throwsA(isA<EncProtocolException>()),
      );
      expect(
        () => decodeEncBlock(':AQID\n@XYZ1'),
        throwsA(isA<EncProtocolException>()),
      );
    });
  });

  group('parseEncListingLine', () {
    test('reads a name and a size', () {
      expect(parseEncListingLine('013.DAT 95904'), (
        name: '013.DAT',
        size: 95904,
      ));
      expect(parseEncListingLine('TEMP.LOC 240'), (
        name: 'TEMP.LOC',
        size: 240,
      ));
    });

    test('tolerates extra spaces', () {
      expect(parseEncListingLine('  028.DAT   0 '), (name: '028.DAT', size: 0));
    });

    test('returns null for anything else', () {
      expect(parseEncListingLine(''), isNull);
      expect(parseEncListingLine('LST:'), isNull);
      expect(parseEncListingLine('013.DAT'), isNull);
      expect(parseEncListingLine('013.DAT -5'), isNull);
      expect(parseEncListingLine('013.DAT x'), isNull);
    });
  });
}
