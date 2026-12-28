import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_hours_view.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import 'dive_center_detail_page_unlock_harness.dart';

/// Opening hours on the dive center page (issue #4667).
void main() {
  final l = AppLocalizationsEn();
  final title = l.diveCenters_section_openingHours;

  final evenings = OpeningHours(
    schedules: [
      OpeningSchedule(
        days: {
          for (final day in [
            DateTime.monday,
            DateTime.wednesday,
            DateTime.friday,
          ])
            day: DayHours.ranges(const [TimeRange(1020, 1200)]),
          DateTime.saturday: DayHours.ranges(const [TimeRange(600, 840)]),
        },
      ),
    ],
  );

  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  EditSession<DiveCenter> sessionOf(WidgetTester tester) =>
      RecordEditScope.maybeOf<DiveCenter>(
        tester.element(find.byType(RecordCardFrame<DiveCenter>).first),
      )!.session!;

  final inStrip = find.descendant(
    of: find.byType(AddStrip),
    matching: find.text(title),
  );

  testWidgets('a center with hours shows its week', (tester) async {
    await pumpDiveCenterPage(
      tester,
      center: reefDivers.copyWith(openingHours: evenings),
    );

    expect(find.text(title), findsOneWidget);
    expect(find.byType(OpeningHoursView), findsOneWidget);
    expect(find.text('5:00 PM–8:00 PM'), findsNWidgets(3));
    expect(find.text('10:00 AM–2:00 PM'), findsOneWidget);
  });

  testWidgets('a center with no hours shows no section, and offers it once '
      'unlocked', (tester) async {
    await pumpDiveCenterPage(tester);
    expect(find.text(title), findsNothing);

    await unlock(tester);
    expect(inStrip, findsOneWidget);
  });

  // Hours from a newer version can hold nothing this one shows.
  testWidgets('hours with nothing to show leave no section', (tester) async {
    await pumpDiveCenterPage(
      tester,
      center: reefDivers.copyWith(openingHours: OpeningHours.empty),
    );
    expect(find.text(title), findsNothing);
  });

  testWidgets('hours added from the strip are saved under their own card, '
      'the fill hours untouched', (tester) async {
    final harness = await pumpDiveCenterPage(
      tester,
      center: reefDivers.copyWith(fillOpensAt: 480, fillClosesAt: 1020),
    );
    await unlock(tester);
    await tester.ensureVisible(inStrip);
    await tester.tap(inStrip);
    await tester.pumpAndSettle();
    await tapKey(tester, 'hours_add_schedule');
    await tapKey(tester, 'hours_day_0_6_hours');

    await save(tester);

    final call = harness.save.calls.single;
    expect(call.cards, {'openingHours'});
    expect(
      call.after.openingHours!.schedules.single
          .dayHours(DateTime.saturday)
          .ranges,
      const [TimeRange(480, 720)],
    );
    expect(call.after.fillOpensAt, 480);
    expect(call.after.fillClosesAt, 1020);
  });

  testWidgets('hours that close before they open stop a Save', (tester) async {
    final harness = await pumpDiveCenterPage(
      tester,
      center: reefDivers.copyWith(openingHours: evenings),
    );
    await unlock(tester);
    sessionOf(tester).set(
      diveCenterOpeningHoursField,
      OpeningHours(
        schedules: [
          OpeningSchedule(
            days: {
              DateTime.monday: DayHours.ranges(const [TimeRange(900, 600)]),
            },
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await save(tester);

    expect(harness.save.calls, isEmpty);
    expect(find.text(l.recordEdit_fixInvalid), findsOneWidget);
  });

  testWidgets('removing the last schedule stores no hours', (tester) async {
    final harness = await pumpDiveCenterPage(
      tester,
      center: reefDivers.copyWith(openingHours: evenings),
    );
    await unlock(tester);
    final pencil = find.byTooltip(l.recordEdit_editCardTooltip(title));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();
    await tapKey(tester, 'hours_schedule_0_delete');

    await save(tester);

    expect(harness.save.calls.single.after.openingHours, isNull);
  });
}
