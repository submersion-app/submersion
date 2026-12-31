import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_enum_labels_settings.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_database.dart';

void main() {
  test('the pause defaults to 10 minutes and copyWith carries it', () {
    const settings = AppSettings();
    expect(settings.checklistRecheckPause, ChecklistRecheckPause.min10);
    expect(
      settings
          .copyWith(checklistRecheckPause: ChecklistRecheckPause.off)
          .checklistRecheckPause,
      ChecklistRecheckPause.off,
    );
  });

  test('the conflict labeler names a stored minute count', () {
    final en = AppLocalizationsEn();
    expect(checklistRecheckPauseLabeler(en, '15'), '15 minutes');
    expect(checklistRecheckPauseLabeler(en, '7'), isNull);
  });

  group('DiverSettingsRepository checklist re-check persistence', () {
    late AppDatabase db;
    late DiverSettingsRepository repository;

    setUp(() async {
      db = await setUpTestDatabase();
      repository = DiverSettingsRepository();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'd1',
              name: 'Test Diver',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    test('new settings start at 10 minutes', () async {
      await repository.createSettingsForDiver('d1');
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.checklistRecheckPause, ChecklistRecheckPause.min10);
    });

    test('every choice round-trips', () async {
      await repository.createSettingsForDiver('d1');
      for (final t in ChecklistRecheckPause.values) {
        await repository.updateSettingsForDiver(
          'd1',
          AppSettings(checklistRecheckPause: t),
        );
        final loaded = await repository.getSettingsForDiver('d1');
        expect(loaded!.checklistRecheckPause, t);
      }
    });

    test('an out-of-range stored value reads as 10 minutes', () async {
      await repository.createSettingsForDiver('d1');
      await db.customStatement(
        'UPDATE diver_settings SET checklist_recheck_minutes = 7 '
        "WHERE diver_id = 'd1'",
      );
      final loaded = await repository.getSettingsForDiver('d1');
      expect(loaded!.checklistRecheckPause, ChecklistRecheckPause.min10);
    });
  });
}
