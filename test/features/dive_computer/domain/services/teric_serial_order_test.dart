import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/dive_computer/domain/services/teric_serial_order.dart';

import 'teric_log_fixture.dart';

void main() {
  group('tericSerialCorrections', () {
    test('a log of version 16 or newer maps each reversed serial to the '
        'order printed on the transmitter', () {
      // 18 07 77 is the transmitter labelled 180777 (issue #5782); the old
      // parser reported it as 770718.
      expect(tericSerialCorrections(tericTestLog(logVersion: 16)), {
        '770718': '180777',
        '830122': '220183',
      });
      expect(tericSerialCorrections(tericTestLog(logVersion: 17)), {
        '770718': '180777',
        '830122': '220183',
      });
    });

    test('an older Teric log keeps the reversal, so nothing is corrected', () {
      expect(tericSerialCorrections(tericTestLog(logVersion: 15)), isEmpty);
    });

    test('a log from another Shearwater was never reversed', () {
      // Model 10 is the Petrel 3.
      expect(
        tericSerialCorrections(tericTestLog(logVersion: 17, model: 10)),
        isEmpty,
      );
    });

    test('an empty slot and a serial that reads the same reversed are '
        'skipped', () {
      expect(
        tericSerialCorrections(
          tericTestLog(
            logVersion: 17,
            serial0: const [0x00, 0x00, 0x00],
            serial1: const [0x12, 0x34, 0x12],
          ),
        ),
        isEmpty,
      );
    });

    test('a reversed value that is another transmitter of the same log is '
        'not corrected', () {
      // 12 34 56 and 56 34 12 both on one dive: either one's reversal names
      // the other, so rewriting would corrupt a correct serial.
      expect(
        tericSerialCorrections(
          tericTestLog(
            logVersion: 17,
            serial0: const [0x12, 0x34, 0x56],
            serial1: const [0x56, 0x34, 0x12],
          ),
        ),
        isEmpty,
      );
    });

    test('a leading zero pair is dropped as the stored integer drops it', () {
      // 01 23 45 is the integer 12345, which the old parser reversed to
      // 452301; both print without a leading zero, as libdc's integer does.
      expect(
        tericSerialCorrections(
          tericTestLog(
            logVersion: 17,
            serial0: const [0x01, 0x23, 0x45],
            serial1: const [0x00, 0x00, 0x00],
          ),
        ),
        {'452301': '12345'},
      );
    });

    test('the third and fourth transmitters come from opening records 6 '
        'and 7', () {
      expect(
        tericSerialCorrections(
          tericTestLog(
            logVersion: 17,
            serial0: const [0x00, 0x00, 0x00],
            serial1: const [0x00, 0x00, 0x00],
            opening6Serial: const [0x31, 0x41, 0x59],
            opening7Serial: const [0x26, 0x53, 0x58],
          ),
        ),
        {'594131': '314159', '585326': '265358'},
      );
    });

    test('bytes that are not a Petrel Native Format log give nothing', () {
      expect(tericSerialCorrections(Uint8List(0)), isEmpty);
      expect(tericSerialCorrections(Uint8List.fromList([0xFF, 0xFF])), isEmpty);
      expect(tericSerialCorrections(Uint8List(40)), isEmpty);
    });

    test('agrees with the native parser on the Petrel 3 fixture made a '
        'Teric', () {
      // The fixture the native test turns into a Teric (see
      // packages/libdivecomputer_plugin/test/native/test_tank_transmitter_serial.c):
      // its serials are 123086 and 109623, which the old parser reversed to
      // 863012 and 239610.
      final bytes = File(
        p.join(
          'packages',
          'libdivecomputer_plugin',
          'test',
          'native',
          'fixtures',
          'petrel3_ccr_o2_cells.bin',
        ),
      ).readAsBytesSync();
      final teric = Uint8List.fromList(bytes)..[22285] = 8;
      expect(tericSerialCorrections(teric), {
        '863012': '123086',
        '239610': '109623',
      });
    });
  });
}
