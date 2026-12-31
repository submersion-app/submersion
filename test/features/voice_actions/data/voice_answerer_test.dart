import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart' hide Dive, DiveSite;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/voice_actions/data/voice_answerer.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_question.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  const me = 'me';
  const other = 'other';
  final now = DateTime.utc(2026, 12, 23, 12);

  Future<void> addDiver(String id, {bool isDefault = false}) => db
      .into(db.divers)
      .insert(
        DiversCompanion.insert(
          id: id,
          name: id,
          createdAt: 0,
          updatedAt: 0,
          isDefault: Value(isDefault),
        ),
      );

  Future<void> addDive(
    String id,
    DateTime entry, {
    String diver = me,
    double depth = 20,
    bool isDraft = false,
    bool isPlanned = false,
    bool excluded = false,
    DiveSite? site,
  }) => DiveRepository().createDive(
    Dive(
      id: id,
      diverId: diver,
      dateTime: entry,
      entryTime: entry,
      maxDepth: depth,
      runtime: isDraft ? null : const Duration(minutes: 42),
      isDraft: isDraft,
      isPlanned: isPlanned,
      excludedFromStats: excluded,
      site: site,
    ),
  );

  Future<VoiceAnswer> ask(VoiceQuestion question) =>
      VoiceAnswerer(nowWallClockUtc: () => now).answer(question);
  Future<String> lastDive() async => (await ask(VoiceQuestion.lastDive)).text;
  Future<String> count() async => (await ask(VoiceQuestion.divesThisYear)).text;

  DateTime daysAgo(int days) => now.subtract(Duration(days: days));

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  test('with no diver there are no dives', () async {
    for (final q in VoiceQuestion.values) {
      expect((await ask(q)).kind, VoiceAnswerKind.noDives);
    }
  });

  group('with a diver', () {
    setUp(() async {
      await addDiver(me, isDefault: true);
      await addDiver(other);
    });

    test('an empty logbook has no dives', () async {
      await addDive('theirs', daysAgo(1), diver: other);
      for (final q in VoiceQuestion.values) {
        final answer = await ask(q);
        expect(answer.kind, VoiceAnswerKind.noDives);
        expect(answer.text, "You haven't logged any dives yet.");
      }
    });

    test('names the newest dive of this diver', () async {
      final site = await SiteRepository().createSite(
        const DiveSite(id: 's', name: 'Blue Hole'),
      );
      await addDive('old', daysAgo(9), depth: 10);
      await addDive('new', daysAgo(3), depth: 18.3, site: site);
      await addDive('theirs', daysAgo(1), diver: other, depth: 30);
      final answer = await ask(VoiceQuestion.lastDive);
      expect(answer.kind, VoiceAnswerKind.answered);
      expect(answer.text, '3 days ago at Blue Hole, 18.3 m, 42 minutes.');
    });

    test('skips an undived plan and a dive in the future', () async {
      await addDive('real', daysAgo(3), depth: 11);
      await addDive('plan', daysAgo(1), depth: 40, isPlanned: true);
      await addDive('future', daysAgo(-2), depth: 50);
      expect(await lastDive(), contains('11.0 m'));
    });

    test('a draft is the last dive but not in the count', () async {
      await addDive('logged', daysAgo(5));
      await addDive('draft', daysAgo(1), depth: 12, isDraft: true);
      expect(await lastDive(), 'Yesterday, 12.0 m.');
      expect(await count(), "You've logged 1 dive this year.");
    });

    test('the count is the one Home shows', () async {
      await addDive('a', daysAgo(5));
      await addDive('b', daysAgo(4));
      await addDive('not counted', daysAgo(3), excluded: true);
      await addDive('last year', DateTime.utc(2025, 12, 31, 23, 50));
      final home = await InsightsRepository().getYearStats(2026, diverId: me);
      expect(home.diveCount, 2);
      expect(await count(), "You've logged 2 dives this year.");
    });

    test('dives only in an earlier year are not "no dives yet"', () async {
      await addDive('last year', DateTime.utc(2025, 12, 31, 23, 50));
      final answer = await ask(VoiceQuestion.divesThisYear);
      expect(answer.kind, VoiceAnswerKind.answered);
      expect(answer.text, "You haven't logged any dives this year.");
    });

    test('answers for the active diver, else the default one', () async {
      await addDive('mine', daysAgo(3), depth: 11);
      await addDive('theirs', daysAgo(3), depth: 22, diver: other);
      await DiverRepository().setActiveDiverIdInSettings(other);
      expect(await lastDive(), contains('22.0 m'));
      await DiverRepository().setActiveDiverIdInSettings('deleted');
      expect(await lastDive(), contains('11.0 m'));
    });

    test('uses the diver units, date format and language', () async {
      await DiverSettingsRepository().createSettingsForDiver(
        me,
        settings: const AppSettings(
          depthUnit: DepthUnit.feet,
          dateFormat: DateFormatPreference.yyyymmdd,
          locale: 'de',
        ),
      );
      await addDive('d', DateTime.utc(2026, 10, 1, 9), depth: 18.3);
      expect(await lastDive(), 'Am 2026-10-01, 60,0 ft, 42 Minuten.');
      expect(await count(), 'Du hast dieses Jahr 1 Tauchgang erfasst.');
    });

    test('writes a month name in the diver language', () async {
      await DiverSettingsRepository().createSettingsForDiver(
        me,
        settings: const AppSettings(locale: 'de'),
      );
      await addDive('d', DateTime.utc(2026, 10, 1, 9));
      expect(await lastDive(), contains('Okt'));
    });

    test('a failed read is an error, never "no dives"', () async {
      await addDive('d', daysAgo(1));
      await db.customStatement('ALTER TABLE dives RENAME TO gone');
      for (final q in VoiceQuestion.values) {
        await expectLater(ask(q), throwsA(anything));
      }
    });
  });
}
