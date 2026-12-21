import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_surface_interval_hydration.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../../../helpers/test_database.dart';

/// The PDF logbook prints a dive's surface interval as the dive page shows
/// it: the stored value, else the gap from the previous dive (issue #5999
/// follow-up).
void main() {
  final first = DateTime.utc(2026, 3, 1, 9);
  final second = DateTime.utc(2026, 3, 1, 14);

  setUp(() async {
    await setUpTestDatabase();
    await DiveRepository().createDive(
      Dive(
        id: 'd1',
        dateTime: first,
        entryTime: first,
        exitTime: first.add(const Duration(hours: 1)),
      ),
    );
    await DiveRepository().createDive(
      Dive(id: 'd2', dateTime: second, entryTime: second),
    );
  });

  tearDown(tearDownTestDatabase);

  test('fills the gap from the previous dive, in order', () async {
    final dives = [
      Dive(id: 'd2', dateTime: second, entryTime: second),
      Dive(id: 'd1', dateTime: first, entryTime: first),
    ];

    final hydrated = await hydrateSurfaceIntervals(dives);

    expect(hydrated.map((d) => d.id), ['d2', 'd1']);
    expect(hydrated[0].surfaceInterval, const Duration(hours: 4));
    // The first dive has no previous dive.
    expect(hydrated[1].surfaceInterval, isNull);
  });

  test('keeps an interval a dive already carries', () async {
    final dives = [
      Dive(
        id: 'd2',
        dateTime: second,
        entryTime: second,
        surfaceInterval: const Duration(minutes: 45),
      ),
    ];

    final hydrated = await hydrateSurfaceIntervals(dives);

    expect(hydrated.single.surfaceInterval, const Duration(minutes: 45));
  });

  test('only the templates that print the interval ask for it', () {
    expect(
      {
        for (final t in PdfTemplate.values)
          if (t.printsSurfaceInterval) t,
      },
      {PdfTemplate.detailed, PdfTemplate.nauiStyle},
    );
  });
}
