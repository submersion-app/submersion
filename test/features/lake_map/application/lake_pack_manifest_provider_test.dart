import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

import '../presentation/lake_map_fixtures.dart';

/// Coverage that starts as [kept] and becomes [fetched] once a fetch of the
/// published release runs; counts the fetches asked for.
class _Coverage extends LakeCoverageNotifier {
  _Coverage({this.kept, this.fetched});

  final LakeLocator? kept;
  final LakeLocator? fetched;
  int due = 0;
  int waited = 0;

  @override
  Future<LakeLocator?> build() async => kept;

  @override
  void refreshIfDue({bool retryNow = false}) => due++;

  @override
  Future<void> refresh({bool retryNow = false}) async {
    waited++;
    state = AsyncData(fetched);
  }

  /// A release a background fetch brought.
  void publish(LakeLocator? locator) => state = AsyncData(locator);
}

void main() {
  ProviderContainer container(_Coverage coverage) {
    final c = ProviderContainer(
      overrides: [lakeLocatorProvider.overrideWith(() => coverage)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('known coverage answers at once and lets a due fetch start', () async {
    final manifest = lakeManifest();
    final coverage = _Coverage(kept: lakeLocator(manifest));
    final c = container(coverage);
    expect(await c.read(lakePackManifestProvider.future), manifest);
    expect(coverage.waited, 0, reason: 'nothing waits on the pack host');
    // From the build, and again for the read's own listener: refreshIfDue
    // starts at most one fetch however often it is asked.
    expect(coverage.due, isPositive);
  });

  test('without coverage it waits for the fetch, so a screen shows its '
      'loading state rather than no lakes', () async {
    final manifest = lakeManifest();
    final coverage = _Coverage(fetched: lakeLocator(manifest));
    final c = container(coverage);
    expect(await c.read(lakePackManifestProvider.future), manifest);
    expect(coverage.waited, 1);
  });

  test('a release fetched later reaches the lake screens', () async {
    final coverage = _Coverage(kept: lakeLocator(lakeManifest()));
    final c = container(coverage);
    c.listen(lakePackManifestProvider, (_, _) {});
    await c.read(lakePackManifestProvider.future);
    final newer = lakeManifest(waters: [lakeWater(id: 'ch-new')]);
    coverage.publish(lakeLocator(newer));
    expect(await c.read(lakePackManifestProvider.future), newer);
  });

  test('a screen opened later asks again, so a failed first fetch does not '
      'leave the lakes unknown for the session', () async {
    final coverage = _Coverage();
    final c = container(coverage);
    expect(await c.read(lakePackManifestProvider.future), isNull);
    expect(coverage.waited, 1);
    final asked = coverage.due;
    // The lake list opens again: the provider is kept, so only the new
    // listener can start the fetch.
    final sub = c.listen(lakePackManifestProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(Duration.zero);
    expect(coverage.due, greaterThan(asked));
    // The release it brings reaches the screen.
    final manifest = lakeManifest();
    coverage.publish(lakeLocator(manifest));
    expect(await c.read(lakePackManifestProvider.future), manifest);
  });

  test('nothing known and nothing published is null', () async {
    final c = container(_Coverage());
    expect(await c.read(lakePackManifestProvider.future), isNull);
  });
}
