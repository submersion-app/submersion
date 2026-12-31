import 'package:flutter/material.dart' show InkWell;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dashboard/presentation/panels/coming_due_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/gear_service_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_whole_rows.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/features/firmware/domain/firmware_catalogue.dart';
import 'package:submersion/features/firmware/domain/firmware_status.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_status_providers.dart';

import 'panel_harness.dart';

/// Same-named gear in the Home panels (issue #5622): what tells an item
/// apart sits on a line of its own with the service due, so a long name
/// cannot cut it off.
void main() {
  const longName = 'Faber Steel HP100 Cylinder With A Long Name';

  ServiceClockStatus overdue() => ServiceClockStatus(
    schedule: ServiceSchedule(
      id: 's',
      equipmentId: 'e',
      serviceKindId: 'k',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
    kind: ServiceKind(
      id: 'k',
      name: 'Hydro',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
    anchor: DateTime(2025),
    dueDate: DateTime(2026),
    severity: ServiceClockSeverity.overdue,
    now: DateTime(2026, 6),
  );

  GearServiceBar bar(String id, List<GearMark> marks) => GearServiceBar(
    itemId: id,
    itemName: longName,
    marks: marks,
    status: overdue(),
    fraction: 1,
  );

  testWidgets('gear service rows put the marks on their own line', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const GearServicePanel(),
      width: 400,
      height: 260,
      overrides: [
        homeGearServiceProvider.overrideWith(
          (ref) async => [
            bar('a', const [GearSerialMark('FB-2019-004512')]),
            bar('b', const [GearSerialMark('FB-2019-004513')]),
          ],
        ),
        homeHasGearProvider.overrideWith((ref) async => true),
        firmwareUpdatesProvider.overrideWith((ref) async => const []),
      ],
    );
    expect(find.text(longName), findsNWidgets(2));
    expect(find.text('S/N FB-2019-004512'), findsOneWidget);
    expect(find.text('S/N FB-2019-004513'), findsOneWidget);
    expect(find.text(' · Hydro'), findsNWidgets(2));
    // The long name is cut, the line that tells the rows apart is not.
    final name = tester.renderObject<RenderParagraph>(
      find.text(longName).first,
    );
    final detail = tester.renderObject<RenderParagraph>(
      find.text('S/N FB-2019-004512'),
    );
    expect(name.didExceedMaxLines, isTrue);
    expect(detail.didExceedMaxLines, isFalse);
  });

  testWidgets('a row the panel cannot hold whole is left out, not cut', (
    tester,
  ) async {
    GearServiceBar plain(String id) => GearServiceBar(
      itemId: id,
      itemName: 'Reg $id',
      status: overdue(),
      fraction: 1,
    );
    await pumpPanel(
      tester,
      const GearServicePanel(),
      width: 1200,
      overrides: [
        homeGearServiceProvider.overrideWith(
          (ref) async => [
            // Two two-line rows and a one-line row leave the panel's edge
            // inside the fourth row, between its name and its mark.
            bar('a', const [GearSerialMark('FB-2019-004512')]),
            bar('b', const [GearSerialMark('FB-2019-004513')]),
            plain('1'),
            bar('c', const [GearSerialMark('FB-2019-004514')]),
          ],
        ),
        homeHasGearProvider.overrideWith((ref) async => true),
        firmwareUpdatesProvider.overrideWith((ref) async => const []),
      ],
    );
    final body = tester.getRect(
      find
          .descendant(
            of: find.byType(GearServicePanel),
            matching: find.byType(ClipRect),
          )
          .first,
    );
    Rect rectOf(Element e) {
      final box = e.renderObject! as RenderBox;
      return box.localToGlobal(Offset.zero) & box.size;
    }

    bool shown(Element e) => rectOf(e).bottom <= body.bottom + 0.5;
    // No line is cut through by the panel's edge.
    for (final text
        in find
            .descendant(
              of: find.byType(GearServicePanel),
              matching: find.byType(Text),
            )
            .evaluate()) {
      final r = rectOf(text);
      expect(
        r.bottom <= body.bottom + 0.5 || r.top >= body.bottom - 0.5,
        isTrue,
        reason: '${(text.widget as Text).data} is cut by the panel edge',
      );
    }
    // A same-named item's name never shows without the line that tells it
    // apart.
    final names = find.text(longName).evaluate();
    final details = find.textContaining('S/N').evaluate();
    expect(names.where(shown).length, details.where(shown).length);
    expect(find.text('Reg 1 · Hydro'), findsOneWidget);
  });

  testWidgets('firmware updates that fit still show beside long rows', (
    tester,
  ) async {
    FirmwareUpdateEntry update(String id) {
      final model = FirmwareModel(
        id: 'm-$id',
        manufacturer: 'Maker',
        model: 'Perdix $id',
        equipmentTypes: const {EquipmentType.computer},
        releases: const [
          FirmwareRelease(version: 'V95'),
          FirmwareRelease(version: 'old'),
        ],
      );
      return (
        item: EquipmentItem(
          id: id,
          name: 'Perdix $id',
          type: EquipmentType.computer,
        ),
        status: FirmwareUpdateAvailable(model, [model.releases.first]),
      );
    }

    await pumpPanel(
      tester,
      const GearServicePanel(),
      width: 1200,
      overrides: [
        homeGearServiceProvider.overrideWith(
          (ref) async => [
            bar('a', const [GearSerialMark('FB-2019-004512')]),
            bar('b', const [GearSerialMark('FB-2019-004513')]),
          ],
        ),
        homeHasGearProvider.overrideWith((ref) async => true),
        firmwareUpdatesProvider.overrideWith(
          (ref) async => [update('1'), update('2'), update('3'), update('4')],
        ),
      ],
    );
    final body = tester.getRect(
      find
          .descendant(
            of: find.byType(GearServicePanel),
            matching: find.byType(ClipRect),
          )
          .first,
    );
    // The first update fits under the two long rows, so it shows, even
    // though the whole list of updates does not.
    expect(
      tester.getRect(find.text('Perdix 1')).bottom,
      lessThanOrEqualTo(body.bottom + 0.5),
    );
    // And no line, the count of the rest included, is cut by the edge.
    for (final text
        in find
            .descendant(
              of: find.byType(GearServicePanel),
              matching: find.byType(Text),
            )
            .evaluate()) {
      final box = text.renderObject! as RenderBox;
      final r = box.localToGlobal(Offset.zero) & box.size;
      expect(
        r.bottom <= body.bottom + 0.5 || r.top >= body.bottom - 0.5,
        isTrue,
        reason: '${(text.widget as Text).data} is cut by the panel edge',
      );
    }
  });

  ComingDueItem gearDue(String id, String serial, int day) => ComingDueItem(
    kind: ComingDueKind.gear,
    id: id,
    name: 'HP100',
    marks: [GearSerialMark(serial)],
    serviceKind: 'Hydrostatic test',
    due: DateTime(2026, 12, day),
  );

  testWidgets('a short list keeps its own height, not the panel\'s room', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const ComingDuePanel(),
      width: 1200,
      overrides: [
        homeComingDueProvider.overrideWith(
          (ref) async => [
            ComingDueItem(
              kind: ComingDueKind.gear,
              id: 'r',
              name: 'Reg',
              serviceKind: 'Annual',
              due: DateTime(2026, 12, 2),
            ),
          ],
        ),
      ],
    );
    // One one-line row: the list is that row tall, so the panel and the
    // grid row it sits in can close up around it.
    final rows = tester.getSize(find.byType(HomeWholeRows));
    final row = tester.getSize(find.byType(InkWell).last);
    expect(rows.height, row.height);
  });

  testWidgets('Tab never lands on a row the panel left out', (tester) async {
    await pumpPanel(
      tester,
      const ComingDuePanel(),
      width: 1200,
      overrides: [
        homeComingDueProvider.overrideWith(
          (ref) async => [
            for (var i = 1; i <= 5; i++) gearDue('t$i', 'SN-$i', i),
          ],
        ),
      ],
    );
    await tester.pump();
    final body = tester.getRect(
      find
          .descendant(
            of: find.byType(ComingDuePanel),
            matching: find.byType(ClipRect),
          )
          .first,
    );
    // Five two-line rows do not all fit, so some are left out.
    expect(
      tester.getRect(find.textContaining('SN-5')).top,
      greaterThanOrEqualTo(body.bottom - 0.5),
    );
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused == null) continue;
      final box = focused.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final r = box.localToGlobal(Offset.zero) & box.size;
      expect(
        r.top < body.bottom - 0.5,
        isTrue,
        reason: 'Tab focused a row below the panel edge at $r',
      );
    }
  });

  testWidgets('a long serial stays whole; the service type goes first', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const ComingDuePanel(),
      width: 300,
      overrides: [
        homeComingDueProvider.overrideWith(
          (ref) async => [gearDue('a', 'FB-2019-0045127', 1)],
        ),
      ],
    );
    final serial = find.textContaining('FB-2019-0045127');
    expect(serial, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(serial).didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('a gear row with no marks keeps the service after the name', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const GearServicePanel(),
      overrides: [
        homeGearServiceProvider.overrideWith(
          (ref) async => [
            GearServiceBar(
              itemId: 'r',
              itemName: 'Reg',
              status: overdue(),
              fraction: 1,
            ),
          ],
        ),
        homeHasGearProvider.overrideWith((ref) async => true),
        firmwareUpdatesProvider.overrideWith((ref) async => const []),
      ],
    );
    expect(find.text('Reg · Hydro'), findsOneWidget);
  });

  testWidgets('coming due rows put the marks on their own line', (
    tester,
  ) async {
    await pumpPanel(
      tester,
      const ComingDuePanel(),
      width: 320,
      overrides: [
        homeComingDueProvider.overrideWith(
          (ref) async => [
            ComingDueItem(
              kind: ComingDueKind.gear,
              id: 'a',
              name: 'HP100',
              marks: const [GearIdentifierMark('P1')],
              serviceKind: 'Hydro',
              due: DateTime(2026, 12, 1),
            ),
            ComingDueItem(
              kind: ComingDueKind.gear,
              id: 'r',
              name: 'Reg',
              serviceKind: 'Annual',
              due: DateTime(2026, 12, 2),
            ),
          ],
        ),
      ],
    );
    expect(find.text('HP100'), findsOneWidget);
    expect(find.text('P1'), findsOneWidget);
    expect(find.text(' · Hydro'), findsOneWidget);
    expect(find.text('Reg · Annual'), findsOneWidget);
  });
}
