import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/backup/presentation/pages/restore_complete_page.dart';
import 'package:submersion/features/backup/presentation/providers/backup_operation_state.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5347: the Restore Complete screen names the file that was restored.
void main() {
  Future<void> pumpPage(
    WidgetTester tester, {
    RestoredBackup? restoredFrom,
    Size size = const Size(400, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // The page formats the backup's time with the diver's date format;
        // the real settings notifier needs a database this harness never opens.
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RestoreCompletePage(restoredFrom: restoredFrom),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String formatted(WidgetTester tester, DateTime time) {
    final context = tester.element(find.byType(RestoreCompletePage));
    return ProviderScope.containerOf(
      context,
    ).read(unitFormatterProvider).formatDateTime(time, l10n: context.l10n);
  }

  testWidgets('names the restored file and when the backup was made', (
    tester,
  ) async {
    final made = DateTime(2026, 12, 3, 9, 30);
    await pumpPage(
      tester,
      restoredFrom: RestoredBackup(
        fileName: 'submersion_backup_2026-12-03.db',
        madeAt: made,
      ),
    );

    expect(find.text('submersion_backup_2026-12-03.db'), findsOneWidget);
    expect(find.text(formatted(tester, made)), findsOneWidget);
    expect(find.text('Restore Complete'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('a file with no known time shows its name alone', (tester) async {
    await pumpPage(
      tester,
      restoredFrom: const RestoredBackup(fileName: 'browser backup.db'),
    );

    expect(find.text('browser backup.db'), findsOneWidget);
    expect(find.byKey(RestoreCompletePage.madeAtKey), findsNothing);
  });

  testWidgets('with nothing to name, the screen shows no file chip', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.byKey(RestoreCompletePage.fileChipKey), findsNothing);
    expect(find.text('Restore Complete'), findsOneWidget);
  });

  // The scroll view that keeps a long name from overflowing a short screen
  // must not pin the content to the top of a tall one.
  testWidgets('the content stays vertically centred on a tall screen', (
    tester,
  ) async {
    await pumpPage(
      tester,
      size: const Size(400, 1200),
      restoredFrom: const RestoredBackup(fileName: 'backup.db'),
    );

    final top = tester.getTopLeft(find.byIcon(Icons.check_circle_outline)).dy;
    final bottom = tester.getBottomLeft(find.text('Continue')).dy;
    final contentCentre = (top + bottom) / 2;
    expect(contentCentre, closeTo(600, 24));
  });

  testWidgets('a very long file name wraps inside a phone-width chip', (
    tester,
  ) async {
    const longName =
        'submersion_backup_2026-12-03_before_moving_to_the_new_phone_'
        'with_all_the_trip_photos_linked_and_every_computer_imported.db';
    await pumpPage(
      tester,
      size: const Size(320, 640),
      restoredFrom: RestoredBackup(
        fileName: longName,
        madeAt: DateTime(2026, 12, 3),
      ),
    );

    expect(tester.takeException(), isNull, reason: 'no overflow');
    final chip = tester.getRect(find.byKey(RestoreCompletePage.fileChipKey));
    expect(chip.width, lessThanOrEqualTo(320));
    expect(find.text(longName), findsOneWidget);
  });
}
