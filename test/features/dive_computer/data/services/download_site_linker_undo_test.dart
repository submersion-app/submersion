import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';

import '../../../../helpers/test_database.dart';

/// Undo of a download's automatic site links (issue #5967) against the real
/// change log, which the linker's own test stands in for.
void main() {
  const point = GeoPoint(46.5, 7.5);
  late DiveRepository dives;
  late SiteRepository sites;

  setUp(() async {
    await setUpTestDatabase();
    dives = DiveRepository();
    sites = SiteRepository();
    await sites.createSite(
      const DiveSite(
        id: 'reef',
        name: 'Reef',
        location: point,
        waterType: WaterType.fresh,
      ),
    );
    await sites.createSite(const DiveSite(id: 'jetty', name: 'Jetty'));
    for (final id in ['d1', 'd2']) {
      await dives.createDive(
        Dive(
          id: id,
          dateTime: DateTime.utc(2026, 7, 1, 13),
          exitLocation: point,
          waterType: WaterType.salt,
        ),
      );
    }
  });

  tearDown(tearDownTestDatabase);

  DownloadSiteLinker linker({ChangeLogRunner? changeLog}) => DownloadSiteLinker(
    settings: () => (enabled: true, usePhone: false, radiusMeters: 100),
    settingsFor: (_) async =>
        (enabled: true, usePhone: false, radiusMeters: 100.0),
    settingsLoaded: () async {},
    assignerFor: (radius, fix) => DownloadSiteAssigner.fromRepositories(
      diveRepository: dives,
      siteRepository: sites,
      radiusMeters: radius,
      phoneFix: fix,
    ),
    recordPhonePoints: (_) {},
    changeLog: changeLog,
  );

  const imported = UnifiedImportResult(
    importedCounts: {},
    consolidatedCount: 0,
    skippedCount: 0,
    importedDiveIds: ['d1', 'd2'],
  );

  test('takes back the site and the water type it replaced', () async {
    final l = linker();
    final result = await l.link(imported);
    expect(result.linked, hasLength(2));
    // The dive reads the site's water type, so its own is cleared.
    expect((await dives.getDiveById('d1'))!.waterType, isNull);

    await l.undo(result.linked);

    for (final id in ['d1', 'd2']) {
      final dive = (await dives.getDiveById(id))!;
      expect(dive.site, isNull);
      expect(dive.waterType, WaterType.salt);
    }
  });

  test('keeps the site a diver chose after the download', () async {
    final l = linker();
    final result = await l.link(imported);
    await dives.setSite('d1', 'jetty');

    await l.undo(result.linked);

    expect((await dives.getDiveById('d1'))!.site?.id, 'jetty');
    expect((await dives.getDiveById('d2'))!.site, isNull);
  });

  test('unlinks the dives when the log holds nothing of the link', () async {
    // Nothing is filed under the link's operation, as while the change log
    // is suppressed.
    final l = linker(changeLog: <T>(_, _, body) => body());
    final result = await l.link(imported);
    expect((await dives.getDiveById('d1'))!.site?.id, 'reef');

    await l.undo(result.linked);

    expect((await dives.getDiveById('d1'))!.site, isNull);
    expect((await dives.getDiveById('d2'))!.site, isNull);
  });
}
