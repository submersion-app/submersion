import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_calendar_month.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_calendar_view.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

BackupRecord _rec(String id, DateTime t) => BackupRecord(
  id: id,
  filename: '$id.db',
  timestamp: t,
  sizeBytes: 1,
  location: BackupLocation.local,
);

Widget _app(List<BackupRecord> history) => ProviderScope(
  overrides: [settingsProvider.overrideWith((ref) => MockSettingsNotifier())],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        child: BackupCalendarView(
          history: history,
          rowBuilder: (record) => Text('row ${record.id}'),
        ),
      ),
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  List<BackupRecord> history, {
  double width = 400,
}) async {
  tester.view.physicalSize = Size(width, 1600) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(history));
  await tester.pumpAndSettle();
}

Finder _day(int y, int m, int d) =>
    find.byKey(BackupCalendarMonth.dayKey(DateTime(y, m, d)));

IconButton _arrow(WidgetTester tester, IconData icon) =>
    tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

void main() {
  testWidgets('opens on the newest backup day', (tester) async {
    await _pump(tester, [
      _rec('dec5', DateTime(2026, 12, 5, 2)),
      _rec('nov30', DateTime(2026, 11, 30, 2)),
    ]);

    expect(find.text('Dec 2026'), findsOneWidget);
    expect(find.textContaining('1 backup'), findsOneWidget);
    expect(find.text('row dec5'), findsOneWidget);
    expect(find.text('row nov30'), findsNothing);
  });

  testWidgets('tapping another day lists its backups newest first', (
    tester,
  ) async {
    await _pump(tester, [
      _rec('dec5', DateTime(2026, 12, 5, 2)),
      _rec('dec3-early', DateTime(2026, 12, 3, 2)),
      _rec('dec3-late', DateTime(2026, 12, 3, 18, 42)),
    ]);

    await tester.tap(_day(2026, 12, 3));
    await tester.pumpAndSettle();

    expect(find.text('row dec5'), findsNothing);
    expect(
      tester.getTopLeft(find.text('row dec3-late')).dy,
      lessThan(tester.getTopLeft(find.text('row dec3-early')).dy),
    );
  });

  testWidgets('arrows stop at the oldest and newest backup months', (
    tester,
  ) async {
    await _pump(tester, [
      _rec('new', DateTime(2026, 12, 5, 2)),
      _rec('old', DateTime(2024, 8, 12, 10)),
    ]);

    expect(_arrow(tester, Icons.chevron_right).onPressed, isNull);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text('Nov 2026'), findsOneWidget);
    expect(find.textContaining('row '), findsNothing);

    for (var i = 0; i < 27; i++) {
      await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_left));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Aug 2024'), findsOneWidget);
    expect(_arrow(tester, Icons.chevron_left).onPressed, isNull);
    expect(_arrow(tester, Icons.chevron_right).onPressed, isNotNull);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text('Sep 2024'), findsOneWidget);
    expect(_arrow(tester, Icons.chevron_left).onPressed, isNotNull);
  });

  testWidgets('the heading shows the exact count', (tester) async {
    await _pump(tester, [
      for (var h = 0; h < 12; h++) _rec('h$h', DateTime(2026, 11, 25, h)),
    ]);
    expect(find.textContaining('12 backups'), findsOneWidget);
  });

  testWidgets('selection follows a history reload', (tester) async {
    final nov18 = _rec('nov18', DateTime(2026, 11, 18, 23, 30));
    final nov30 = _rec('nov30', DateTime(2026, 11, 30, 2));
    final dec5 = _rec('dec5', DateTime(2026, 12, 5, 2));
    await _pump(tester, [dec5, nov30, nov18]);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_left));
    await tester.pumpAndSettle();
    await tester.tap(_day(2026, 11, 18));
    await tester.pumpAndSettle();
    expect(find.text('row nov18'), findsOneWidget);

    // Its only backup deleted: the newest backup day left in November.
    await tester.pumpWidget(_app([dec5, nov30]));
    await tester.pumpAndSettle();
    expect(find.text('Nov 2026'), findsOneWidget);
    expect(find.text('row nov30'), findsOneWidget);

    // November emptied: the newest backup overall.
    await tester.pumpWidget(_app([dec5]));
    await tester.pumpAndSettle();
    expect(find.text('Dec 2026'), findsOneWidget);
    expect(find.text('row dec5'), findsOneWidget);
  });

  testWidgets('a reload keeps a month the diver paged to', (tester) async {
    final dec5 = _rec('dec5', DateTime(2026, 12, 5, 2));
    final nov18 = _rec('nov18', DateTime(2026, 11, 18, 2));
    final sep10 = _rec('sep10', DateTime(2026, 9, 10, 2));
    await _pump(tester, [dec5, nov18, sep10]);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_left));
    await tester.pumpAndSettle();
    await tester.tap(_day(2026, 11, 18));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text('Oct 2026'), findsOneWidget);

    // Retention prunes the selected day while the diver looks at October.
    await tester.pumpWidget(_app([dec5, sep10]));
    await tester.pumpAndSettle();
    expect(find.text('Oct 2026'), findsOneWidget);
  });

  testWidgets('a wide layout puts the day beside the month', (tester) async {
    final history = [_rec('dec5', DateTime(2026, 12, 5, 2))];

    await _pump(tester, history, width: 1000);
    expect(
      tester.getTopLeft(find.text('row dec5')).dx,
      greaterThan(tester.getTopRight(find.byType(BackupCalendarMonth)).dx),
    );

    await _pump(tester, history);
    expect(
      tester.getTopLeft(find.text('row dec5')).dy,
      greaterThan(tester.getBottomLeft(find.byType(BackupCalendarMonth)).dy),
    );
  });
}
