import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_badge_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/dense_equipment_list_tile.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

import '../../../../helpers/test_app.dart';
import '../../../../helpers/record_chevron_expectations.dart';

EquipmentItem _makeItem({
  String id = 'test-id',
  String name = 'Test Regulator',
  EquipmentType type = EquipmentType.regulator,
  EquipmentStatus status = EquipmentStatus.active,
  DateTime? lastServiceDate,
  int? serviceIntervalDays,
}) {
  return EquipmentItem(
    id: id,
    name: name,
    type: type,
    status: status,
    lastServiceDate: lastServiceDate,
    serviceIntervalDays: serviceIntervalDays,
  );
}

RollupClock _clock(EquipmentItem item, ServiceClockSeverity severity) {
  final t0 = DateTime(2026, 1, 1);
  return (
    ownerId: item.id,
    ownerName: item.name,
    status: ServiceClockStatus(
      schedule: ServiceSchedule(
        id: 's-${item.id}',
        equipmentId: item.id,
        serviceKindId: 'annual',
        createdAt: t0,
        updatedAt: t0,
      ),
      kind: ServiceKind(
        id: 'annual',
        name: 'Annual service',
        createdAt: t0,
        updatedAt: t0,
      ),
      anchor: t0,
      dueDate: DateTime.now().add(const Duration(days: 5)),
      severity: severity,
      now: DateTime.now(),
    ),
  );
}

void main() {
  group('DenseEquipmentListTile service label', () {
    for (final (severity, expected) in [
      (ServiceClockSeverity.overdue, StatusColors.light.alert.accent),
      (ServiceClockSeverity.dueSoon, StatusColors.light.warn.accent),
    ]) {
      testWidgets('a ${severity.name} clock uses the status accent', (
        tester,
      ) async {
        final item = _makeItem();
        await tester.pumpWidget(
          testApp(
            overrides: [
              equipmentRollupClockProvider.overrideWith(
                (ref) async => {item.id: _clock(item, severity)},
              ),
            ],
            child: DenseEquipmentListTile(item: item, onTap: () {}),
          ),
        );
        await tester.pumpAndSettle();

        // The label now carries its severity wording too ("Annual service
        // overdue"), so match on the kind rather than the whole string; this
        // test is about the colour, which the wording tests do not cover.
        final label = tester.widget<Text>(
          find.textContaining('Annual service'),
        );
        expect(label.style?.color, expected);
      });
    }
  });

  testWidgets('the service label stays right-aligned in its column', (
    tester,
  ) async {
    // The 80px status column right-aligns every other state (finding,
    // retired) and the type column beside it. The label wraps in that
    // width, so each LINE must align right, not just the text box (#2260).
    final item = _makeItem();
    await tester.pumpWidget(
      testApp(
        overrides: [
          equipmentRollupClockProvider.overrideWith(
            (ref) async => {
              item.id: _clock(item, ServiceClockSeverity.overdue),
            },
          ),
        ],
        child: DenseEquipmentListTile(item: item, onTap: () {}),
      ),
    );
    await tester.pumpAndSettle();
    final label = tester.widget<Text>(find.textContaining('Annual service'));
    expect(label.textAlign, TextAlign.right);
  });

  group('DenseEquipmentListTile', () {
    testWidgets('a screen reader hears the condition badge', (tester) async {
      // The badge is text and colour on screen. The row's Semantics label
      // folds its children's text in, so a screen reader hears the badge
      // after the name; this pins that, since hiding the status from
      // semantics would leave the reader with the name alone.
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        testApp(
          overrides: [
            conditionBadgeProvider.overrideWith(
              (ref) async => {
                'test-id': (
                  severity: ConditionSeverity.significant,
                  rule: ConditionRuleId.cellCurrentLimited,
                ),
              },
            ),
          ],
          child: DenseEquipmentListTile(item: _makeItem(), onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();
      final row = tester.getSemantics(find.byType(DenseEquipmentListTile));
      final heard = <String>[];
      void collect(SemanticsNode n) {
        final d = n.getSemanticsData();
        heard
          ..add(d.label)
          ..add(d.value);
        n.visitChildren((c) {
          collect(c);
          return true;
        });
      }

      collect(row);
      final said = heard.where((s) => s.isNotEmpty).join(' | ');
      expect(said, contains('Test Regulator'));
      expect(said, contains('Cell current-limited at high ppO2'));
      semantics.dispose();
    });

    testWidgets('renders name and type label', (tester) async {
      await tester.pumpWidget(
        testApp(
          child: DenseEquipmentListTile(
            item: _makeItem(name: 'My BCD', type: EquipmentType.bcd),
          ),
        ),
      );

      expect(find.text('My BCD'), findsOneWidget);
      expect(find.text('BCD'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('ignores the legacy interval: no badge without a clock', (
      tester,
    ) async {
      // Under the unified model the service badge comes only from the ledger.
      // A legacy-overdue item with no ledger clock shows no badge at all.
      final pastDate = DateTime.now().subtract(const Duration(days: 400));
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: DenseEquipmentListTile(
            item: _makeItem(
              name: 'Old Regulator',
              lastServiceDate: pastDate,
              serviceIntervalDays: 365,
            ),
          ),
        ),
      );

      expect(find.text('Service Due'), findsNothing);
      expect(find.textContaining('Service in'), findsNothing);
    });

    testWidgets('shows non-active status when no service info', (tester) async {
      await tester.pumpWidget(
        testApp(
          child: DenseEquipmentListTile(
            item: _makeItem(
              name: 'Retired Gear',
              status: EquipmentStatus.retired,
            ),
          ),
        ),
      );

      expect(find.text('Retired Gear'), findsOneWidget);
      expect(find.text('Retired'), findsOneWidget);
    });

    testWidgets(
      'shows no service status for active item with no service info',
      (tester) async {
        await tester.pumpWidget(
          testApp(child: DenseEquipmentListTile(item: _makeItem())),
        );

        expect(find.text('Test Regulator'), findsOneWidget);
        // No service status text should appear
        expect(find.text('Service Due'), findsNothing);
      },
    );

    testWidgets('applies selection highlight when isSelected is true', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          child: DenseEquipmentListTile(item: _makeItem(), isSelected: true),
        ),
      );

      final decoratedBox = tester.widget<DecoratedBox>(
        find.byType(DecoratedBox),
      );
      final decoration = decoratedBox.decoration as BoxDecoration;
      expect(decoration.color, isNotNull);
    });

    testWidgets('no selection highlight when isSelected is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          child: DenseEquipmentListTile(item: _makeItem(), isSelected: false),
        ),
      );

      final decoratedBox = tester.widget<DecoratedBox>(
        find.byType(DecoratedBox),
      );
      final decoration = decoratedBox.decoration as BoxDecoration;
      expect(decoration.color, isNull);
    });

    testWidgets('calls onTap when tapped', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        testApp(
          child: DenseEquipmentListTile(
            item: _makeItem(),
            onTap: () => tapped = true,
          ),
        ),
      );

      await tester.tap(find.byType(InkWell));
      expect(tapped, isTrue);
    });
  });

  testWidgets('chevron ends one row padding from the edge (#4639)', (
    tester,
  ) async {
    final item = _makeItem();
    await tester.pumpWidget(
      testApp(
        overrides: [
          equipmentRollupClockProvider.overrideWith((ref) async => {}),
        ],
        child: DenseEquipmentListTile(item: item, onTap: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expectChevronAtEndPadding(
      tester,
      bounds: tester.getRect(find.byType(DenseEquipmentListTile)),
      padding: kRecordRowDenseHorizontalPadding,
    );
  });

  group('owner icon on shared gear (issue #2046)', () {
    final t = DateTime(2026, 1, 1);
    final divers = [
      Diver(id: 'me', name: 'Eric', createdAt: t, updatedAt: t),
      Diver(id: 'wife', name: 'Dana', createdAt: t, updatedAt: t),
    ];
    const hers = EquipmentItem(
      id: 'spare',
      name: 'Spare regulator',
      type: EquipmentType.regulator,
      diverId: 'wife',
    );
    const mine = EquipmentItem(
      id: 'mine',
      name: 'My regulator',
      type: EquipmentType.regulator,
      diverId: 'me',
    );
    const icon = ValueKey('equipment-owner-icon-wife');

    Future<void> pump(
      WidgetTester tester,
      EquipmentItem item, {
      List<Diver>? profiles,
    }) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            allDiversProvider.overrideWith((ref) async => profiles ?? divers),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          ],
          child: DenseEquipmentListTile(item: item, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('marks another profile\'s gear right after the name', (
      tester,
    ) async {
      await pump(tester, hers);
      expect(find.byKey(icon), findsOneWidget);
      final name = tester.getRect(find.text('Spare regulator'));
      final mark = tester.getRect(find.byKey(icon));
      expect(mark.left, greaterThanOrEqualTo(name.right));
      expect(mark.right, lessThan(tester.getRect(find.text('Regulator')).left));
      expect(mark.center.dy, inInclusiveRange(name.top, name.bottom));
    });

    testWidgets('names the owner to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, hers);
      expect(find.bySemanticsLabel(RegExp('Owned by Dana')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('leaves the diver\'s own gear unmarked', (tester) async {
      await pump(tester, mine);
      expect(
        find.byKey(const ValueKey('equipment-owner-icon-me')),
        findsNothing,
      );
    });

    testWidgets('marks nothing with a single profile', (tester) async {
      await pump(tester, hers, profiles: divers.take(1).toList());
      expect(find.byKey(icon), findsNothing);
    });
  });

  testWidgets('gear not owned shows no finding left on it (#3326)', (
    tester,
  ) async {
    Future<Set<String>> texts(EquipmentStatus status) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        testApp(
          overrides: [
            conditionBadgeProvider.overrideWith(
              (ref) async => {
                'test-id': (
                  severity: ConditionSeverity.significant,
                  rule: ConditionRuleId.values.first,
                ),
              },
            ),
          ],
          child: DenseEquipmentListTile(
            item: _makeItem(status: status),
            onTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      return {
        for (final t in tester.widgetList<Text>(find.byType(Text))) ?t.data,
      };
    }

    final owned = await texts(EquipmentStatus.active);
    final rental = await texts(EquipmentStatus.rental);
    // The finding's label is the one text the two rows do not share.
    expect(owned.difference(rental), hasLength(1));
  });

  testWidgets('gear not owned says so over a due part, kept or not (#3326)', (
    tester,
  ) async {
    for (final isActive in [false, true]) {
      final item = _makeItem(
        status: EquipmentStatus.rental,
      ).copyWith(isActive: isActive);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        testApp(
          overrides: [
            equipmentRollupClockProvider.overrideWith(
              (ref) async => {
                item.id: _clock(item, ServiceClockSeverity.overdue),
              },
            ),
          ],
          locale: const Locale('en'),
          child: DenseEquipmentListTile(item: item, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not owned'), findsOneWidget, reason: '$isActive');
    }
  });
}
