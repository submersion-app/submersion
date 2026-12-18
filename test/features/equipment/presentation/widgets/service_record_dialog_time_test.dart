import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_record_dialog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5851: a service on a clock that counts dives or hours can state
/// its time of day, so the clock knows which of that day's dives came after.
void main() {
  final t0 = DateTime(2026, 1, 1);
  const timeField = Key('service-record-time');
  const clearTime = Key('service-record-time-clear');

  ServiceKind repack({double? hours = 3, int? days}) => ServiceKind(
    id: 'scrubber-repack',
    name: 'Scrubber repack',
    defaultIntervalHours: hours,
    defaultIntervalDays: days,
    createdAt: t0,
    updatedAt: t0,
  );

  Future<void> pumpDialog(
    WidgetTester tester, {
    required ServiceKind kind,
    ServiceRecord? existingRecord,
    ServiceSchedule? heldClock,
    Future<void> Function(ServiceRecord)? onSave,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          serviceKindsProvider.overrideWith((ref) async => [kind]),
          allServiceKindsByIdProvider.overrideWith(
            (ref) async => {kind.id: kind},
          ),
          serviceSchedulesForEquipmentProvider('e1').overrideWith(
            (ref) async => [
              ServiceSchedule(
                id: 's1',
                equipmentId: 'e1',
                serviceKindId: kind.id,
                createdAt: t0,
                updatedAt: t0,
              ),
            ],
          ),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ServiceRecordDialog(
              equipmentId: 'e1',
              serviceKindId: kind.id,
              existingRecord: existingRecord,
              heldClock: heldClock,
              onSave: onSave ?? (record) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder timeText(String text) =>
      find.descendant(of: find.byKey(timeField), matching: find.text(text));

  ServiceRecord existing(DateTime serviceDate, {int? timeMinutes}) =>
      ServiceRecord(
        id: 'r1',
        equipmentId: 'e1',
        serviceCategory: ServiceCategory.other,
        serviceKindId: 'scrubber-repack',
        serviceDate: serviceDate,
        serviceTimeMinutes: timeMinutes,
        createdAt: t0,
        updatedAt: t0,
      );

  testWidgets('a new service on an hours clock saves the current minute', (
    tester,
  ) async {
    ServiceRecord? saved;
    final before = DateTime.now();
    await pumpDialog(tester, kind: repack(), onSave: (r) async => saved = r);
    expect(find.byKey(timeField), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    final after = DateTime.now();

    final date = saved!.serviceDate;
    // The day the dialog opened; a run across midnight may save either.
    expect(
      DateUtils.isSameDay(date, before) || DateUtils.isSameDay(date, after),
      isTrue,
    );
    expect(date, DateTime(date.year, date.month, date.day));
    expect([
      before.hour * 60 + before.minute,
      after.hour * 60 + after.minute,
    ], contains(saved!.serviceTimeMinutes));
  });

  testWidgets('a cleared time saves a date only', (tester) async {
    ServiceRecord? saved;
    await pumpDialog(tester, kind: repack(), onSave: (r) async => saved = r);
    await tester.tap(find.byKey(clearTime));
    await tester.pumpAndSettle();
    expect(timeText('Not set'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(saved!.serviceDate, DateTime(now.year, now.month, now.day));
    expect(saved!.serviceTimeMinutes, isNull);
  });

  testWidgets('a clock that counts only days offers no time and saves a '
      'date only', (tester) async {
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(hours: null, days: 365),
      onSave: (r) async => saved = r,
    );
    expect(find.byKey(timeField), findsNothing);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(saved!.serviceDate, DateTime(now.year, now.month, now.day));
    expect(saved!.serviceTimeMinutes, isNull);
  });

  testWidgets('editing a service with a stated time shows it and keeps it', (
    tester,
  ) async {
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(),
      existingRecord: existing(DateTime(2026, 6, 10), timeMinutes: 750),
      onSave: (r) async => saved = r,
    );
    expect(
      find.descendant(
        of: find.byKey(timeField),
        matching: find.textContaining('12:30'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved!.serviceDate, DateTime(2026, 6, 10));
    expect(saved!.serviceTimeMinutes, 750);
  });

  testWidgets('editing a record whose clock no longer counts usage keeps '
      'its stored time', (tester) async {
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(hours: null, days: 365),
      existingRecord: existing(DateTime(2026, 6, 10), timeMinutes: 750),
      onSave: (r) async => saved = r,
    );
    expect(find.byKey(timeField), findsNothing);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved!.serviceTimeMinutes, 750);
  });

  testWidgets('a clock held unsaved with an hours interval offers the time', (
    tester,
  ) async {
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(hours: null, days: 365),
      heldClock: ServiceSchedule(
        id: 's1',
        equipmentId: 'e1',
        serviceKindId: 'scrubber-repack',
        intervalHours: 3,
        createdAt: t0,
        updatedAt: t0,
      ),
      onSave: (r) async => saved = r,
    );
    expect(find.byKey(timeField), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved!.serviceTimeMinutes, isNotNull);
  });

  testWidgets('a time inside the stored date (older builds saved the '
      'moment of entry) reads as not set', (tester) async {
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(),
      existingRecord: existing(DateTime(2026, 6, 10, 18, 42, 7, 123)),
      onSave: (r) async => saved = r,
    );
    expect(timeText('Not set'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved!.serviceDate, DateTime(2026, 6, 10));
    expect(saved!.serviceTimeMinutes, isNull);
  });

  testWidgets('changing the date of a record with a stated time keeps the '
      'time', (tester) async {
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(),
      existingRecord: existing(DateTime(2026, 6, 10), timeMinutes: 750),
      onSave: (r) async => saved = r,
    );
    await tester.tap(find.byIcon(Icons.calendar_today));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved!.serviceDate, DateTime(2026, 6, 9));
    expect(saved!.serviceTimeMinutes, 750);
  });

  testWidgets('a time picked in the picker is saved', (tester) async {
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    ServiceRecord? saved;
    await pumpDialog(
      tester,
      kind: repack(),
      existingRecord: existing(DateTime(2026, 6, 10)),
      onSave: (r) async => saved = r,
    );
    await tester.tap(find.byKey(timeField));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '14');
    await tester.enterText(fields.at(1), '05');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(saved!.serviceTimeMinutes, 14 * 60 + 5);
  });
}
