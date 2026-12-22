import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/presentation/localizations/week_start_material_localizations.dart';
import 'package:submersion/features/backup/domain/backup_calendar_days.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_calendar_month.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

BackupRecord _rec(DateTime t, {bool pinned = false}) => BackupRecord(
  id: '${t.microsecondsSinceEpoch}',
  filename: 'f.db',
  timestamp: t,
  sizeBytes: 1,
  location: BackupLocation.local,
  pinned: pinned,
);

/// November 2026: 1 backup on the 2nd, 2 (one pinned) on the 19th, 12 on
/// the 25th.
Map<DateTime, BackupDay> _days() => groupBackupsByDay([
  _rec(DateTime(2026, 11, 2, 2)),
  _rec(DateTime(2026, 11, 19, 2)),
  _rec(DateTime(2026, 11, 19, 18), pinned: true),
  for (var h = 0; h < 12; h++) _rec(DateTime(2026, 11, 25, h)),
]);

Finder _cell(int day) =>
    find.byKey(BackupCalendarMonth.dayKey(DateTime(2026, 11, day)));

Future<void> _pump(
  WidgetTester tester, {
  int firstWeekday = DateTime.monday,
  DateTime? selected,
  ValueChanged<DateTime>? onSelect,
  VoidCallback? onPrevious,
  VoidCallback? onNext,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: [
          WeekStartMaterialLocalizationsDelegate(firstWeekday),
          ...AppLocalizations.localizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: BackupCalendarMonth(
            month: DateTime(2026, 11),
            days: _days(),
            selected: selected,
            onSelect: onSelect ?? (_) {},
            onPrevious: onPrevious,
            onNext: onNext,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('header names the month', (tester) async {
    await _pump(tester);
    expect(find.text('Nov 2026'), findsOneWidget);
  });

  testWidgets('weekday headers follow the week start', (tester) async {
    await _pump(tester);
    final monday = find.byKey(BackupCalendarMonth.weekdayKey(0));
    expect(
      find.descendant(of: monday, matching: find.text('M')),
      findsOneWidget,
    );
    // 1 November 2026 is a Sunday: the last column of a Monday week.
    expect(
      tester.getCenter(_cell(1)).dx,
      closeTo(
        tester.getCenter(find.byKey(BackupCalendarMonth.weekdayKey(6))).dx,
        1,
      ),
    );

    await _pump(tester, firstWeekday: DateTime.sunday);
    final sunday = find.byKey(BackupCalendarMonth.weekdayKey(0));
    expect(
      find.descendant(of: sunday, matching: find.text('S')),
      findsOneWidget,
    );
    expect(
      tester.getCenter(_cell(1)).dx,
      closeTo(tester.getCenter(sunday).dx, 1),
    );
  });

  testWidgets('a backup day shows its count from 2 and caps at 9+', (
    tester,
  ) async {
    await _pump(tester);
    // Day 2 has one backup: only its day number.
    expect(
      find.descendant(of: _cell(2), matching: find.byType(Text)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _cell(19), matching: find.text('2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _cell(25), matching: find.text('9+')),
      findsOneWidget,
    );
  });

  testWidgets('a pinned day shows a pin; others do not', (tester) async {
    await _pump(tester);
    expect(
      find.descendant(of: _cell(19), matching: find.byIcon(Icons.push_pin)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _cell(25), matching: find.byIcon(Icons.push_pin)),
      findsNothing,
    );
  });

  testWidgets('tapping a backup day selects it; an empty day does nothing', (
    tester,
  ) async {
    final tapped = <DateTime>[];
    await _pump(tester, onSelect: tapped.add);
    await tester.tap(_cell(19));
    await tester.tap(_cell(21));
    expect(tapped, [DateTime(2026, 11, 19)]);
  });

  testWidgets('semantics say date, count and pinned, and mark selection', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, selected: DateTime(2026, 11, 19));
    final pinned = find.bySemanticsLabel(RegExp(r'2 backups, pinned$'));
    expect(pinned, findsOneWidget);
    expect(
      tester.getSemantics(pinned),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
    expect(find.bySemanticsLabel(RegExp(r'12 backups$')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a null arrow callback disables that arrow', (tester) async {
    var next = 0;
    await _pump(tester, onNext: () => next++);
    final previous = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.chevron_left),
    );
    expect(previous.onPressed, isNull);
    expect(previous.tooltip, 'Previous month');
    await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_right));
    expect(next, 1);
  });

  testWidgets('day cells cap the text scale so marks never collide', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    final number = tester.element(
      find.descendant(of: _cell(25), matching: find.text('25')),
    );
    expect(
      MediaQuery.textScalerOf(number).scale(10),
      lessThanOrEqualTo(10 * BackupCalendarMonth.maxCellTextScale),
    );
  });

  testWidgets('a pinned label keeps the locale separator', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, locale: const Locale('ja'));
    final label = tester
        .getSemantics(find.bySemanticsLabel(RegExp('\u30d4\u30f3\u7559\u3081')))
        .label;
    // The date itself may hold a comma; the separator before "pinned" must
    // be the locale's own, and the word the one the Pin action uses.
    expect(label, isNot(contains(', \u30d4\u30f3\u7559\u3081')));
    expect(label, contains('\u3001\u30d4\u30f3\u7559\u3081'));
    handle.dispose();
  });

  testWidgets('a day without a backup is not a screen reader stop', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(find.bySemanticsLabel('21'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'1 backup$')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the month title announces itself when it changes', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Nov 2026')),
      isSemantics(isLiveRegion: true),
    );
    handle.dispose();
  });

  testWidgets('right to left puts the pin at the start, the count at the end', (
    tester,
  ) async {
    await _pump(tester, locale: const Locale('he'));
    final cell = tester.getCenter(_cell(19));
    final pin = tester.getCenter(
      find.descendant(of: _cell(19), matching: find.byIcon(Icons.push_pin)),
    );
    final count = tester.getCenter(
      find.descendant(of: _cell(19), matching: find.text('2')),
    );
    expect(pin.dx, greaterThan(cell.dx));
    expect(count.dx, lessThan(cell.dx));
  });
}
