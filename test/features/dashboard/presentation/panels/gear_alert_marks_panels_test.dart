import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dashboard/presentation/panels/coming_due_panel.dart';
import 'package:submersion/features/dashboard/presentation/panels/gear_service_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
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
    expect(find.text('S/N FB-2019-004512 · Hydro'), findsOneWidget);
    expect(find.text('S/N FB-2019-004513 · Hydro'), findsOneWidget);
    // The long name is cut, the line that tells the rows apart is not.
    final name = tester.renderObject<RenderParagraph>(
      find.text(longName).first,
    );
    final detail = tester.renderObject<RenderParagraph>(
      find.text('S/N FB-2019-004512 · Hydro'),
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
    expect(find.text('P1 · Hydro'), findsOneWidget);
    expect(find.text('Reg · Annual'), findsOneWidget);
  });
}
