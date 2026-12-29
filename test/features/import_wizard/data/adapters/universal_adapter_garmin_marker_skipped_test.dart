import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/picked_import_file.dart';
import 'package:submersion/features/universal_import/data/parsers/uddf_import_parser.dart';
import 'package:submersion/features/universal_import/data/services/garmin_activity_marker.dart';
import 'package:submersion/features/universal_import/data/services/garmin_device_importer.dart';
import 'package:submersion/features/universal_import/data/services/garmin_download_history.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_providers.dart';

import '../../../../helpers/test_database.dart';
import 'wizard_import_harness.dart';

const _diverId = 'diver-1';
const _path = '/watch/GARMIN/Activity/2026-03-15-09-00-00.fit';
final _now = DateTime(2026);

Diver _diver() =>
    Diver(id: _diverId, name: 'Test Diver', createdAt: _now, updatedAt: _now);

const _marker = GarminActivityMarker(name: '2026-03-15-09-00-00.fit');

String _uddf() => '''<?xml version="1.0" encoding="UTF-8" ?>
<uddf xmlns="http://www.streit.cc/uddf/3.2/" version="3.2.1">
  <profiledata><repetitiongroup id="rg-1">
    <dive id="d-1">
      <informationbeforedive>
        <datetime>2026-03-15T09:00:00</datetime>
      </informationbeforedive>
      <informationafterdive>
        <greatestdepth>18</greatestdepth>
        <diveduration>2400</diveduration>
      </informationafterdive>
      <samples><waypoint><divetime>0</divetime><depth>0</depth></waypoint></samples>
    </dive>
  </repetitiongroup></profiledata>
</uddf>''';

class _RecordingHistory implements GarminDownloadHistory {
  final saved = <GarminActivityMarker>[];

  @override
  Future<GarminActivityMarker?> markerFor({
    String? computerId,
    String? serialNumber,
  }) async => null;

  @override
  Future<String?> serialOf(String computerId) async => null;

  @override
  Future<bool> save(
    GarminActivityMarker marker, {
    String? computerId,
    String? watchSerial,
    Iterable<String> fitSerials = const [],
  }) async {
    saved.add(marker);
    return true;
  }
}

/// Issue #5820: a Garmin watch download whose activities were all skipped
/// left the review's Import disabled, so the import never ran and the
/// watch's marker never moved on. Every later download offered the whole
/// watch again. The bundle now says it saves a download position, and an
/// import of nothing still saves it.
void main() {
  Future<ImportPayload> parse() =>
      UddfImportParser().parse(Uint8List.fromList(utf8.encode(_uddf())));

  const file = PickedImportFile(
    name: '2026-03-15-09-00-00.fit',
    path: _path,
    detection: DetectionResult(format: ImportFormat.fit, confidence: 1),
    status: ImportFileStatus.parsed,
  );

  testWidgets('a Garmin download with nothing selected saves its marker', (
    tester,
  ) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    await tester.runAsync(() => DiverRepository().createDiver(_diver()));
    final payload = (await tester.runAsync(parse))!;
    final history = _RecordingHistory();

    late ImportBundle reviewed;
    final result = await importThroughWizard(
      tester,
      payload: payload,
      diver: _diver(),
      selectNothing: true,
      onReview: (bundle) => reviewed = bundle,
      state: (state) => state.copyWith(
        files: const [file],
        garminPendingMarker: const GarminPendingMarker(
          marker: _marker,
          paths: {_path},
        ),
      ),
      overrides: [garminDownloadHistoryProvider.overrideWithValue(history)],
    );

    expect(reviewed.source.savesDownloadPosition, isTrue);
    expect(result.errorMessage, isNull);
    expect(result.importedDiveIds, isEmpty);
    expect(history.saved, [_marker]);
  });

  testWidgets('says whether the dives came from the watch (issue #5967)', (
    tester,
  ) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    await tester.runAsync(() => DiverRepository().createDiver(_diver()));
    final payload = (await tester.runAsync(parse))!;

    Future<bool> fromDevice({required Set<String> garminPaths}) async =>
        (await importThroughWizard(
          tester,
          payload: payload,
          diver: _diver(),
          selectNothing: true,
          state: (state) =>
              state.copyWith(files: const [file], garminDivePaths: garminPaths),
        )).fromDeviceDownload;

    expect(await fromDevice(garminPaths: {_path}), isTrue);
    expect(await fromDevice(garminPaths: {}), isFalse);
  });

  testWidgets('a file import saves no download position', (tester) async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    await tester.runAsync(() => DiverRepository().createDiver(_diver()));
    final payload = (await tester.runAsync(parse))!;

    late ImportBundle reviewed;
    await importThroughWizard(
      tester,
      payload: payload,
      diver: _diver(),
      selectNothing: true,
      onReview: (bundle) => reviewed = bundle,
    );

    expect(reviewed.source.savesDownloadPosition, isFalse);
  });
}
