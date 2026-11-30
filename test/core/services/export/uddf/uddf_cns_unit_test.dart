import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/export/uddf/uddf_cns_unit.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:xml/xml.dart';

/// A UDDF file with one dive per entry of [dives], each dive's waypoints
/// carrying the given `<cns>` texts in order.
String _uddfWithCns(List<List<String>> dives) {
  final buffer = StringBuffer()
    ..writeln('<uddf version="3.2.3">')
    ..writeln('  <profiledata>')
    ..writeln('    <repetitiongroup>');
  for (var d = 0; d < dives.length; d++) {
    buffer
      ..writeln('      <dive id="dive-$d">')
      ..writeln('        <informationbeforedive>')
      ..writeln(
        '          <datetime>2026-11-${'${d + 1}'.padLeft(2, '0')}T10:00:00Z'
        '</datetime>',
      )
      ..writeln('        </informationbeforedive>')
      ..writeln('        <samples>');
    final readings = dives[d];
    for (var i = 0; i < readings.length; i++) {
      buffer
        ..writeln('          <waypoint>')
        ..writeln('            <depth>${i == 0 ? 0 : 30}</depth>')
        ..writeln('            <divetime>${i * 60}</divetime>')
        ..writeln('            <cns>${readings[i]}</cns>')
        ..writeln('          </waypoint>');
    }
    buffer
      ..writeln('        </samples>')
      ..writeln('      </dive>');
  }
  buffer
    ..writeln('    </repetitiongroup>')
    ..writeln('  </profiledata>')
    ..writeln('</uddf>');
  return buffer.toString();
}

List<Object?> _profileCns(Map<String, dynamic> dive) =>
    (dive['profile'] as List<Map<String, dynamic>>)
        .map((p) => p['cns'])
        .toList();

void main() {
  group('uddfCnsPercentPerUnit', () {
    double scaleOf(List<List<String>> dives) =>
        uddfCnsPercentPerUnit(XmlDocument.parse(_uddfWithCns(dives)));

    test('reads 0 to 1 readings with a fractional part as fractions', () {
      expect(
        scaleOf([
          ['0', '0.04', '0.1'],
        ]),
        100,
      );
    });

    test('keeps whole-number readings as percents, even 0 and 1 only', () {
      // A Shearwater Cloud export of a short shallow dive.
      expect(
        scaleOf([
          ['0', '0', '1', '1'],
        ]),
        1,
      );
    });

    test('keeps the whole file as percents when any reading is above 1', () {
      // The first dive alone looks like fractions; the second shows the
      // writer uses percents, so both are percents.
      expect(
        scaleOf([
          ['0.2', '0.5'],
          ['3.5', '8.0'],
        ]),
        1,
      );
    });

    test('is 1 for a file with no waypoint CNS', () {
      expect(
        uddfCnsPercentPerUnit(XmlDocument.parse('<uddf version="3.2.3"/>')),
        1,
      );
    });

    test('ignores a <cns> outside a waypoint', () {
      // Submersion's own data-source extension writes the dive's CNS as a
      // percent in an element of the same name.
      final document = XmlDocument.parse('''
<uddf version="3.2.3">
  <applicationdata><submersion><cns>12.5</cns></submersion></applicationdata>
  <profiledata><repetitiongroup><dive id="d"><samples>
    <waypoint><depth>0</depth><divetime>0</divetime><cns>0.02</cns></waypoint>
    <waypoint><depth>30</depth><divetime>60</divetime><cns>0.05</cns></waypoint>
  </samples></dive></repetitiongroup></profiledata>
</uddf>''');
      expect(uddfCnsPercentPerUnit(document), 100);
    });

    test('skips a negative reading, so a sentinel cannot decide the unit', () {
      expect(
        scaleOf([
          ['0.02', '-1', '0.1'],
        ]),
        100,
      );
    });

    test('skips unreadable and non-finite readings', () {
      expect(
        scaleOf([
          ['', 'abc', 'NaN', '0.03', '0.08'],
        ]),
        100,
      );
    });
  });

  group('UddfFullImportService waypoint CNS (#5216)', () {
    final service = UddfFullImportService();

    test('imports a file that writes CNS as fractions in percent, as the UDDF '
        'spec example does', () async {
      final result = await service.importAllDataFromUddf(
        _uddfWithCns([
          ['0', '0.04', '0.1'],
        ]),
      );
      final dive = result.dives.single;

      expect(_profileCns(dive), [0.0, 4.0, 10.0]);
      expect(dive['cnsEnd'], 10.0);
    });

    test('stores a scaled fraction without float noise', () async {
      // 0.29 * 100 is 28.999999999999996 in binary floating point.
      final result = await service.importAllDataFromUddf(
        _uddfWithCns([
          ['0.07', '0.29'],
        ]),
      );

      expect(_profileCns(result.dives.single), [7.0, 29.0]);
      expect(result.dives.single['cnsEnd'], 29.0);
    });

    test('imports Shearwater Cloud whole-number percents unchanged', () async {
      final result = await service.importAllDataFromUddf(
        _uddfWithCns([
          ['0', '1', '1'],
          ['5', '12'],
        ]),
      );

      expect(_profileCns(result.dives[0]), [0.0, 1.0, 1.0]);
      expect(result.dives[0]['cnsEnd'], 1.0);
      expect(_profileCns(result.dives[1]), [5.0, 12.0]);
      expect(result.dives[1]['cnsEnd'], 12.0);
    });

    test('keeps a decimal percent writer\'s low dive as percents when another '
        'dive in the file goes above 1', () async {
      final result = await service.importAllDataFromUddf(
        _uddfWithCns([
          ['0.2', '0.5'],
          ['3.5', '8.0'],
        ]),
      );

      expect(_profileCns(result.dives[0]), [0.2, 0.5]);
      expect(result.dives[0]['cnsEnd'], 0.5);
    });

    test('drops a non-finite CNS reading', () async {
      final result = await service.importAllDataFromUddf(
        _uddfWithCns([
          ['5', 'NaN', '12'],
        ]),
      );

      expect(_profileCns(result.dives.single), [5.0, null, 12.0]);
      expect(result.dives.single['cnsEnd'], 12.0);
    });

    test('drops a negative CNS reading', () async {
      final result = await service.importAllDataFromUddf(
        _uddfWithCns([
          ['0.02', '-1', '0.1'],
        ]),
      );

      expect(_profileCns(result.dives.single), [2.0, null, 10.0]);
      expect(result.dives.single['cnsEnd'], 10.0);
    });

    test(
      'reads a real Shearwater Cloud export\'s percents unchanged',
      () async {
        final content = File(
          p.join('test', 'dives', 'issue_71_perdix_single_tank.uddf'),
        ).readAsStringSync();

        final result = await service.importAllDataFromUddf(content);
        final readings = _profileCns(
          result.dives.single,
        ).whereType<double>().toList();

        // The file logs CNS from 1% up to 13% in whole percents.
        expect(readings, isNotEmpty);
        expect(readings.first, 1.0);
        expect(result.dives.single['cnsEnd'], 13.0);
      },
    );
  });
}
