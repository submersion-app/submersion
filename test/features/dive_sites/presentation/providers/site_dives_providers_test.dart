import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

DiveSummary _summary(
  String id, {
  bool excluded = false,
  bool planned = false,
  bool draft = false,
  bool openDraft = false,
}) {
  final at = DateTime(2026, 1, 1);
  return DiveSummary(
    id: id,
    dateTime: at,
    sortTimestamp: at.millisecondsSinceEpoch,
    excludedFromStats: excluded,
    isPlanned: planned,
    isDraft: draft || openDraft,
    isOpenDraft: openDraft,
  );
}

void main() {
  group('overlayCandidates', () {
    test('leaves out excluded, planned and draft dives', () {
      final result = overlayCandidates([
        _summary('a'),
        _summary('excluded', excluded: true),
        _summary('planned', planned: true),
        _summary('draft', draft: true),
        _summary('open', openDraft: true),
        _summary('b'),
      ]);

      expect(result.map((s) => s.id), ['a', 'b']);
    });

    test('a planned newest dive is skipped, so the next dive leads', () {
      final result = overlayCandidates([
        _summary('plan', planned: true),
        _summary('logged'),
      ]);

      expect(result.first.id, 'logged');
    });

    test('keeps at most the newest 200 eligible dives, in order', () {
      final result = overlayCandidates([
        for (var i = 0; i < 250; i++) _summary('d$i'),
      ]);

      expect(result, hasLength(kSiteOverlayMaxDives));
      expect(result.first.id, 'd0');
      expect(result.last.id, 'd199');
    });
  });

  group('site dive providers', () {
    late db.AppDatabase database;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      await setUpTestDatabase();
      database = DatabaseService.instance.database;
      await database
          .into(database.divers)
          .insert(
            db.DiversCompanion.insert(
              id: 'me',
              name: 'Me',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      for (final id in ['site-1', 'site-2']) {
        await database
            .into(database.diveSites)
            .insert(
              db.DiveSitesCompanion.insert(
                id: id,
                name: id,
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }
    });

    tearDown(tearDownTestDatabase);

    ProviderContainer buildContainer() {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          safetyReviewDisabledRulesProvider.overrideWithValue(const {}),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> insertDive(
      String id, {
      String siteId = 'site-1',
      required DateTime at,
      bool excluded = false,
      bool planned = false,
    }) async {
      await database
          .into(database.dives)
          .insert(
            db.DivesCompanion.insert(
              id: id,
              diveDateTime: at.millisecondsSinceEpoch,
              createdAt: 0,
              updatedAt: 0,
              diverId: const Value('me'),
              siteId: Value(siteId),
              excludedFromStats: Value(excluded),
              isPlanned: Value(planned),
            ),
          );
    }

    test('the logbook count includes excluded and planned dives', () async {
      await insertDive('a', at: DateTime(2026, 1, 1));
      await insertDive('b', at: DateTime(2026, 1, 2), excluded: true);
      await insertDive('c', at: DateTime(2026, 1, 3), planned: true);
      await insertDive('other', siteId: 'site-2', at: DateTime(2026, 1, 4));

      final count = await buildContainer().read(
        siteLogbookDiveCountProvider('site-1').future,
      );

      expect(count, 3);
    });

    test(
      'summaries are the site\'s dives, newest first, up to the limit',
      () async {
        await insertDive('old', at: DateTime(2026, 1, 1));
        await insertDive('mid', at: DateTime(2026, 1, 2), excluded: true);
        await insertDive('new', at: DateTime(2026, 1, 3));
        await insertDive('other', siteId: 'site-2', at: DateTime(2026, 1, 4));

        final summaries = await buildContainer().read(
          siteDiveSummariesProvider((siteId: 'site-1', limit: 2)).future,
        );

        expect(summaries.map((s) => s.id), ['new', 'mid']);
      },
    );

    test('both providers let go of a site once nothing watches it', () async {
      await insertDive('a', at: DateTime(2026, 1, 1));
      final container = buildContainer();
      final summaries = siteDiveSummariesProvider((
        siteId: 'site-1',
        limit: kSiteOverlayMaxDives,
      ));
      final count = siteLogbookDiveCountProvider('site-1');

      final subs = [
        container.listen(summaries, (_, _) {}),
        container.listen(count, (_, _) {}),
      ];
      await container.read(summaries.future);
      await container.read(count.future);
      for (final sub in subs) {
        sub.close();
      }
      await Future<void>.delayed(Duration.zero);

      expect(container.exists(summaries), isFalse);
      expect(container.exists(count), isFalse);
    });
  });
}
