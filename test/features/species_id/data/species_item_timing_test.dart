import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/services/species_item_timing.dart';

/// Per-step timing of one item in the debug log (issue #5406).
void main() {
  test('without a log that keeps debug lines, nothing is timed', () async {
    SpeciesItemTiming? seen;
    final result = await SpeciesItemTiming.run('m1', () async {
      seen = SpeciesItemTiming.current;
      return 7;
    }, outcome: () => 'done');
    expect(result, 7);
    expect(seen, isNull);
  });

  test('outside an item there is no timing to add a step to', () {
    expect(SpeciesItemTiming.current, isNull);
    expect(LoggerService.keeps(LogLevel.debug), isFalse);
  });

  group('with a log that keeps debug lines', () {
    late Directory dir;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('species_item_timing_test_');
      final files = LogFileService(logDirectory: dir.path);
      await files.initialize();
      LoggerService.setFileService(files);
    });

    tearDown(() async {
      await LoggerService.flushPendingWrites();
      LoggerService.setFileService(null);
      dir.deleteSync(recursive: true);
    });

    test('logs one line per item with its steps, '
        'also those taken deeper in its work', () async {
      final lines = <String>[];
      final sub = LoggerService.logStream.listen((e) => lines.add(e.message));
      addTearDown(sub.cancel);

      Future<void> engine() async => SpeciesItemTiming.current?.step('decode');

      await SpeciesItemTiming.run('m1', () async {
        SpeciesItemTiming.current!.step('resolve');
        await engine();
        SpeciesItemTiming.current!.step('resolve');
      }, outcome: () => 'done');
      await Future<void>.delayed(Duration.zero);

      final line = lines.singleWhere((l) => l.startsWith('timing m1'));
      expect(line, contains('timing m1 done total='));
      expect(line, contains(' decode='));
      // A step taken twice adds up into one.
      expect(RegExp('resolve=').allMatches(line), hasLength(1));
      expect(line, contains(' rest='));
      expect(SpeciesItemTiming.current, isNull);
    });
  });
}
