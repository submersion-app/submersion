import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_move_weather_follow_up.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/site_weather_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

BulkConditionsResult _done(int count) => BulkConditionsResult(
  filled: count,
  unavailable: 0,
  unchanged: 0,
  total: count,
  cancelled: false,
);

SiteWeatherDive _dive(
  String id, {
  bool gap = false,
  bool fetched = false,
  bool fix = false,
}) => (
  id: id,
  hasOwnFix: fix,
  hasGap: gap,
  isFetched: fetched,
  weather: (
    windSpeed: null,
    windDirection: null,
    cloudCover: null,
    precipitation: null,
    humidity: null,
    weatherCode: null,
    weatherConditions: null,
  ),
);

class _Service extends Fake implements SiteWeatherService {
  List<SiteWeatherDive> dives = const [];
  Object? failWith;
  final asked = <(String, String?)>[];
  final replaced = <List<String>>[];
  final positions = <GeoPoint>[];

  /// The dives a run does not reach, one set per run; none once used up.
  final unreached = <Set<String>>[];

  @override
  Future<List<SiteWeatherDive>> divesAt(
    String siteId, {
    String? diverId,
  }) async {
    asked.add((siteId, diverId));
    final failure = failWith;
    if (failure != null) throw failure;
    return dives;
  }

  @override
  Future<BulkConditionsResult> replace(
    String siteId,
    List<SiteWeatherDive> dives, {
    required GeoPoint position,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    replaced.add([for (final dive in dives) dive.id]);
    positions.add(position);
    if (unreached.isEmpty) return _done(dives.length);
    final missed = unreached.removeAt(0);
    return BulkConditionsResult(
      filled: dives.length - missed.length,
      unavailable: 0,
      unreached: missed.length,
      unchanged: 0,
      total: dives.length,
      cancelled: false,
      retryIds: missed,
    );
  }
}

class _Conditions extends Fake implements BulkConditionsService {
  final runs = <Set<String>?>[];

  @override
  Future<int> countCandidates({String? diverId, Set<String>? diveIds}) async =>
      diveIds!.length;

  @override
  Future<BulkConditionsResult> run({
    String? diverId,
    Set<String>? diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
    Duration? requestTimeout,
    String? operationId,
    Future<bool> Function(String diveId)? isWanted,
  }) async {
    runs.add(diveIds);
    return _done(diveIds!.length);
  }
}

/// Issue #6273: what the diver sees after saving a site's new coordinates.
void main() {
  final l = AppLocalizationsEn();
  const bare = DiveSite(id: 's1', name: 'Blue Hole');
  final located = bare.copyWith(location: const GeoPoint(46.5, 7.5));
  // About 780 m north of [located].
  final moved = bare.copyWith(location: const GeoPoint(46.507, 7.5));

  late _Service service;
  late _Conditions conditions;
  late SiteMoveWeatherFollowUp followUp;

  setUp(() {
    service = _Service();
    conditions = _Conditions();
  });

  Future<void> pump(
    WidgetTester tester, {
    SiteMatchSensitivity level = SiteMatchSensitivity.strict,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (_) =>
                MockSettingsNotifier(AppSettings(siteMatchSensitivity: level)),
          ),
          siteWeatherServiceProvider.overrideWithValue(service),
          bulkConditionsServiceProvider.overrideWithValue(conditions),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                followUp = SiteMoveWeatherFollowUp.of(context, ref);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> save(
    WidgetTester tester,
    DiveSite before,
    DiveSite after,
  ) async {
    unawaited(followUp.run(before: before, after: after, diverId: 'me'));
    await tester.pumpAndSettle();
  }

  testWidgets('first coordinates offer to fetch for the dives with a gap', (
    tester,
  ) async {
    service.dives = [
      _dive('a', gap: true),
      _dive('b'),
      _dive('c', gap: true),
      _dive('fix', gap: true, fix: true),
    ];
    await pump(tester);

    await save(tester, bare, located);

    expect(service.asked, [('s1', 'me')]);
    expect(find.text(l.importSummary_conditionsMissing(2)), findsOneWidget);
    expect(conditions.runs, isEmpty);

    await tester.tap(find.text(l.importSummary_fetchConditions));
    await tester.pumpAndSettle();

    expect(conditions.runs, [
      {'a', 'c'},
    ]);
    expect(
      find.text(l.diveLog_fetchConditions_summaryFilled(2)),
      findsOneWidget,
    );
  });

  testWidgets('first coordinates say nothing when no weather is missing', (
    tester,
  ) async {
    service.dives = [_dive('a'), _dive('b', fetched: true, fix: true)];
    await pump(tester);
    await save(tester, bare, located);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('coordinates removed and set again ask about the weather of the '
      'old position, then offer the rest', (tester) async {
    service.dives = [
      _dive('a', fetched: true, gap: true),
      _dive('b', gap: true),
    ];
    await pump(tester);

    await save(tester, bare, located);
    expect(
      find.text(l.diveSites_moveWeather_body(1, 'Blue Hole')),
      findsOneWidget,
    );
    await tester.tap(find.text(l.diveLog_edit_siteWeatherReplace_keep));
    await tester.pumpAndSettle();

    expect(service.replaced, isEmpty);
    expect(find.text(l.importSummary_conditionsMissing(1)), findsOneWidget);
  });

  testWidgets('a far move asks once and replaces the fetched weather', (
    tester,
  ) async {
    service.dives = [
      _dive('a', fetched: true),
      _dive('typed', gap: true),
      _dive('b', fetched: true, fix: true),
    ];
    await pump(tester);

    await save(tester, located, moved);

    expect(
      find.text(l.diveSites_moveWeather_body(2, 'Blue Hole')),
      findsOneWidget,
    );
    await tester.tap(find.text(l.diveLog_edit_siteWeatherReplace_replace));
    await tester.pumpAndSettle();

    expect(service.replaced, [
      ['a', 'b'],
    ]);
    expect(service.positions, [moved.location]);
    expect(
      find.text(l.diveLog_fetchConditions_summaryFilled(2)),
      findsOneWidget,
    );
  });

  testWidgets('Retry replaces the dives the run did not reach, at the same '
      'position', (tester) async {
    service
      ..dives = [for (final id in 'abc'.split('')) _dive(id, fetched: true)]
      ..unreached.add({'a', 'c'});
    await pump(tester);

    await save(tester, located, moved);
    await tester.tap(find.text(l.diveLog_edit_siteWeatherReplace_replace));
    await tester.pumpAndSettle();
    expect(
      find.text(l.diveLog_fetchConditions_summaryUnreached(2)),
      findsOneWidget,
    );
    await tester.tap(find.text(l.common_action_retry));
    await tester.pumpAndSettle();

    expect(service.replaced, [
      ['a', 'b', 'c'],
      ['a', 'c'],
    ]);
    expect(service.positions, [moved.location, moved.location]);
    expect(
      find.text(l.diveLog_fetchConditions_summaryFilled(2)),
      findsOneWidget,
    );
    expect(find.text(l.common_action_retry), findsNothing);
  });

  testWidgets('Keep, and dismissing the question, replace nothing', (
    tester,
  ) async {
    service.dives = [_dive('a', fetched: true)];
    await pump(tester);

    await save(tester, located, moved);
    await tester.tap(find.text(l.diveLog_edit_siteWeatherReplace_keep));
    await tester.pumpAndSettle();
    await save(tester, located, moved);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(service.replaced, isEmpty);
  });

  testWidgets('what is far follows the matching level', (tester) async {
    service.dives = [_dive('a', fetched: true)];
    await pump(tester, level: SiteMatchSensitivity.balanced);
    await save(tester, located, moved);
    expect(find.byType(AlertDialog), findsNothing);
    // A move that does not matter reads no dives at all.
    expect(service.asked, isEmpty);
  });

  testWidgets('a failure is not shown: the site is saved', (tester) async {
    service.failWith = StateError('locked');
    await pump(tester);
    await save(tester, bare, located);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
