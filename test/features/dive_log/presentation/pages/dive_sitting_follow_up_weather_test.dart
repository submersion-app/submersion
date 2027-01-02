import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_site_weather.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_sitting_follow_up.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/l10n_test_helpers.dart';

/// A saved sitting that moved a dive to a located site fetches the weather
/// there (#5427).
void main() {
  const here = GeoPoint(12.5, -68.25);
  const located = DiveSite(id: 'a', name: 'Reef A', location: here);
  const unlocated = DiveSite(id: 'c', name: 'Reef C');
  final dive = Dive(id: 'dive-1', dateTime: DateTime.utc(2026, 3, 1, 10));

  late List<(Dive, GeoPoint, bool)> fetches;
  late bool archiveAnswers;
  late bool fetchThrows;
  late int diveReads;

  setUp(() {
    fetches = [];
    archiveAnswers = true;
    fetchThrows = false;
    diveReads = 0;
  });

  Future<DiveSittingFollowUp> followUp(WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        unitFormatterProvider.overrideWithValue(
          const UnitFormatter(AppSettings()),
        ),
        diveGearRefreshProvider.overrideWithValue((_) {}),
        diveTideRecordProvider.overrideWithValue((_) async {}),
        diveSiteAltitudeFillProvider.overrideWithValue((_, _) async {}),
        diveWeatherFetchProvider.overrideWithValue((
          dive,
          location, {
          required replace,
        }) async {
          fetches.add((dive, location, replace));
          if (fetchThrows) throw StateError('offline');
          return archiveAnswers;
        }),
        diveProvider.overrideWith((ref, id) async {
          diveReads++;
          return null;
        }),
      ],
    );
    addTearDown(container.dispose);
    late DiveSittingFollowUp made;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                made = DiveSittingFollowUp.read(context, ref);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // The page shows the dive from this provider.
    container.listen(diveProvider(dive.id), (_, _) {}, fireImmediately: true);
    await tester.pump();
    return made;
  }

  Future<void> run(
    WidgetTester tester,
    DiveSittingFollowUp f, {
    required Dive before,
    required Dive after,
    Map<String, GeoPoint> sitesLocated = const {},
    bool replaceWeather = false,
    bool fetchSiteWeather = true,
  }) async {
    await f.run(
      before: before,
      after: after,
      tripDateStretches: const [],
      changedCardIds: const {},
      mediaAfterCommit: const [],
      sitesLocated: sitesLocated,
      replaceWeather: replaceWeather,
      fetchSiteWeather: fetchSiteWeather,
    );
    await tester.pump();
  }

  testWidgets('a dive given a located site has its gaps filled', (
    tester,
  ) async {
    final f = await followUp(tester);
    final after = dive.copyWith(site: located);
    await run(tester, f, before: dive, after: after);
    expect(fetches, hasLength(1));
    expect(fetches.single.$1.id, 'dive-1');
    expect(fetches.single.$2, here);
    expect(fetches.single.$3, isFalse);
  });

  testWidgets('a new dive leaves its weather to the create path', (
    tester,
  ) async {
    // NewDiveAfterCreate fetches a new dive's weather, and only when the
    // diver gave it none: a second fetch here would race it and fill gaps
    // in weather the diver typed.
    final f = await followUp(tester);
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
      fetchSiteWeather: false,
    );
    expect(fetches, isEmpty);
  });

  testWidgets('the diver asked to replace: the weather is replaced', (
    tester,
  ) async {
    final f = await followUp(tester);
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
      replaceWeather: true,
    );
    expect(fetches.single.$3, isTrue);
  });

  testWidgets('the location the save gave the site is the one fetched for', (
    tester,
  ) async {
    final f = await followUp(tester);
    final before = dive.copyWith(site: unlocated);
    await run(
      tester,
      f,
      before: before,
      after: before,
      sitesLocated: {'c': here},
    );
    expect(fetches.single.$2, here);
  });

  testWidgets('a site that did not move fetches nothing', (tester) async {
    final f = await followUp(tester);
    final same = dive.copyWith(site: located);
    await run(
      tester,
      f,
      before: same,
      after: same.copyWith(notes: 'x'),
    );
    expect(fetches, isEmpty);
  });

  testWidgets('a corrected time replaces the weather at the dive\'s own '
      'position', (tester) async {
    final f = await followUp(tester);
    final before = dive.copyWith(entryLocation: here);
    final after = before.copyWith(
      dateTime: dive.dateTime.add(const Duration(hours: 3)),
    );
    await run(tester, f, before: before, after: after, replaceWeather: true);
    final (fetchedDive, at, replace) = fetches.single;
    expect(fetchedDive.effectiveEntryTime, after.effectiveEntryTime);
    expect((at, replace), (here, true));
  });

  testWidgets('a replace the archive cannot answer is reported', (
    tester,
  ) async {
    archiveAnswers = false;
    final f = await followUp(tester);
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
      replaceWeather: true,
    );
    await tester.pump();
    expect(find.text('Weather data unavailable for this date'), findsOneWidget);
  });

  testWidgets('a fill the archive cannot answer is not reported', (
    tester,
  ) async {
    archiveAnswers = false;
    final f = await followUp(tester);
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
    );
    await tester.pump();
    expect(find.text('Weather data unavailable for this date'), findsNothing);
  });

  testWidgets('a fetch that throws is not a failed save', (tester) async {
    fetchThrows = true;
    final f = await followUp(tester);
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
      replaceWeather: true,
    );
    await tester.pump();
    expect(fetches, hasLength(1));
    expect(find.text('Weather data unavailable for this date'), findsOneWidget);
  });

  testWidgets('the dive is read again once the weather is written', (
    tester,
  ) async {
    final f = await followUp(tester);
    final readsBefore = diveReads;
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
    );
    await tester.pump();
    expect(diveReads, readsBefore + 1);
  });

  testWidgets('nothing written, the dive is not read again', (tester) async {
    archiveAnswers = false;
    final f = await followUp(tester);
    final readsBefore = diveReads;
    await run(
      tester,
      f,
      before: dive,
      after: dive.copyWith(site: located),
    );
    await tester.pump();
    expect(diveReads, readsBefore);
  });
}
