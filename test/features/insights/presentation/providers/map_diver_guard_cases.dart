import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

/// Polls until [read] gives [expected], or gives up: a refresh follows a
/// table tick or a provider rebuild, so it is never immediate.
Future<T> settleTo<T>(T Function() read, T expected) async {
  var value = read();
  for (var i = 0; i < 300 && value != expected; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    value = read();
  }
  return value;
}

Future<ProviderContainer> ringContainer(
  String diverId, [
  List<Object> overrides = const [],
]) async {
  final container = ProviderContainer(
    overrides: [...await getBaseOverrides(), ...overrides.cast()],
  );
  addTearDown(container.dispose);
  await container
      .read(currentDiverIdProvider.notifier)
      .setCurrentDiver(diverId);
  return container;
}

/// What every layer drawn around a site owes its diver, run for one
/// layer's providers: the data is the active diver's under the filter, and
/// after a switch nothing of the previous diver's is shown, whether the new
/// read is pending or has failed.
///
/// A read is either one provider whose result is stamped with its diver
/// ([raw]), or a family keyed by the diver, overridden by [keyedOverride].
///
/// [add] logs one dive for a diver and returns what [sitesOf] then lists for
/// it; by default a dive at a site of its own, by the site's id.
void runDiverGuardCases<T>(
  String name, {
  FutureProvider<T>? raw,
  Object Function(Future<T> Function(String? diverId) read)? keyedOverride,
  required Provider<AsyncValue<T>> shown,
  required T Function(String diverId) fixture,
  required Set<String> Function(T data) sitesOf,
  Future<String> Function(MapTestSeed seed, String diver, double? depth)? add,
  List<Object> overrides = const [],
}) {
  group(name, () {
    late MapTestSeed seed;
    setUp(() async => seed = MapTestSeed(await setUpTestDatabase()));
    tearDown(tearDownTestDatabase);

    Future<String> diveFor(String diver, {double? depth}) async {
      if (add != null) return add(seed, diver, depth);
      final at = await seed.site(diverId: diver);
      await seed.dive(
        siteId: at,
        diverId: diver,
        maxDepth: depth,
        currentDirection: 'north',
        windDirection: 'north',
      );
      return at;
    }

    test("shows the active diver's data under the filter", () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final deep = await diveFor(me, depth: 30);
      final shallow = await diveFor(me, depth: 10);
      await diveFor(other, depth: 30);
      final container = await ringContainer(me, overrides);
      final sub = container.listen(shown, (_, _) {});
      addTearDown(sub.close);
      String sites() {
        final data = container.read(shown).value;
        if (data == null) return '';
        return (sitesOf(data).toList()..sort()).join(',');
      }

      final both = ([deep, shallow]..sort()).join(',');
      expect(await settleTo(sites, both), both);

      container.read(insightsFilterProvider.notifier).state =
          const DiveFilterState(minDepth: 20);
      expect(await settleTo(sites, deep), deep);
    });

    test("never shows the previous diver's data after a switch", () async {
      final a = await seed.diver(name: 'A');
      final b = await seed.diver(name: 'B');
      final siteA = await diveFor(a);
      final siteB = await diveFor(b);
      final container = await ringContainer(a, overrides);
      final sub = container.listen(shown, (_, _) {});
      addTearDown(sub.close);
      String? sites() {
        final data = container.read(shown).value;
        return data == null ? null : sitesOf(data).join(',');
      }

      expect(await settleTo(sites, siteA), siteA);
      await container.read(currentDiverIdProvider.notifier).setCurrentDiver(b);
      final seen = <String?>[];
      for (var i = 0; i < 300; i++) {
        seen.add(sites());
        if (seen.last != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(seen.first, isNull);
      expect(seen.whereType<String>(), [siteB]);
    });

    test('shows the error, not the old data, when the read after a switch '
        'fails', () async {
      final a = await seed.diver(name: 'A');
      final b = await seed.diver(name: 'B');
      Future<T> read(String? diver) async {
        if (diver == b) throw StateError('read failed');
        return fixture(a);
      }

      final container = await ringContainer(a, [
        ...overrides,
        if (raw != null)
          raw.overrideWith((ref) => read(ref.watch(currentDiverIdProvider)))
        else
          keyedOverride!(read),
      ]);
      final sub = container.listen(shown, (_, _) {});
      addTearDown(sub.close);
      expect(
        await settleTo(() => container.read(shown).hasValue, true),
        isTrue,
      );
      await container.read(currentDiverIdProvider.notifier).setCurrentDiver(b);
      expect(
        await settleTo(() => container.read(shown).hasError, true),
        isTrue,
      );
      // A stamped read that failed still holds diver A's data.
      if (raw != null) expect(container.read(raw).value, isNotNull);
      expect(container.read(shown).value, isNull);
    });
  });
}
