import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// Every character `String.trim` strips, read off it so that the SQL list
/// cannot fall behind.
final _whitespace = [
  for (var c = 1; c <= 0xFFFF; c++)
    if (String.fromCharCode(c).trim().isEmpty) c,
];

void main() {
  group('normalizeTransmitterSerial', () {
    test('keeps a real serial, trimmed', () {
      expect(normalizeTransmitterSerial(' 180777 '), '180777');
    });

    test('treats null, blank and whitespace as absent', () {
      expect(normalizeTransmitterSerial(null), isNull);
      expect(normalizeTransmitterSerial(''), isNull);
      expect(normalizeTransmitterSerial('   '), isNull);
    });

    test('treats the zero sentinel as absent, however it is padded', () {
      // libdivecomputer reports 0 for "no transmitter"; a file or peer that
      // stringifies that must not turn it into an identity two unrelated
      // tanks could share.
      expect(normalizeTransmitterSerial('0'), isNull);
      expect(normalizeTransmitterSerial('000'), isNull);
      expect(normalizeTransmitterSerial(' 0 '), isNull);
    });

    test('a number is the same serial with and without the leading zero '
        'its label prints (#3367)', () {
      // The diver reads 076287 off the transmitter; the computer reports the
      // number 76287.
      expect(normalizeTransmitterSerial('076287'), '76287');
      expect(normalizeTransmitterSerial(' 0076287 '), '76287');
      expect(normalizeTransmitterSerial('100200'), '100200');
    });

    test('keeps the zeros of a serial that is not a number', () {
      expect(normalizeTransmitterSerial('0A21F'), '0A21F');
    });
  });

  test('canonicalTransmitterSerialSql reads a stored serial as '
      'normalizeTransmitterSerial does', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    for (final raw in [
      '76287',
      '076287',
      ' 0076287 ',
      '100200',
      '0A21F',
      ' 7C0B19 ',
      '0',
      '000',
      '',
      '  ',
      '\t076287\t',
      '\r\n000\n',
      '\t',
      '\v0A21F\f',
      for (final c in _whitespace) ...[
        String.fromCharCodes([c, ...'076287'.codeUnits, c]),
        String.fromCharCode(c),
      ],
      // Not whitespace to trim(), so it stays, and so do the zeros.
      String.fromCharCodes([0x200B, ...'076287'.codeUnits]),
      null,
    ]) {
      final row = db.select(
        'SELECT ${canonicalTransmitterSerialSql('x.v')} AS s '
        'FROM (SELECT ? AS v) x',
        [raw],
      ).single;
      final sql = row['s'] as String?;
      // SQL leaves "no serial" as an empty string where the column is set.
      expect(
        sql == '' ? null : sql,
        normalizeTransmitterSerial(raw),
        reason: 'raw: ${raw?.codeUnits}',
      );
    }
  });
}
