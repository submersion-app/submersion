import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_chips.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final t0 = DateTime(2026, 1, 1);
  var seq = 0;
  EquipmentComponent edge(String parent, String child) => EquipmentComponent(
    id: 'c${seq++}',
    parentEquipmentId: parent,
    componentEquipmentId: child,
    createdAt: t0,
    updatedAt: t0,
  );
  const reg = EquipmentItem(
    id: 'reg',
    name: 'Cold water reg',
    type: EquipmentType.regulator,
  );
  const yoke = EquipmentItem(
    id: 'yoke',
    name: 'Travel reg',
    type: EquipmentType.regulator,
  );
  const hose = EquipmentItem(
    id: 'hose',
    name: 'Long hose',
    type: EquipmentType.hose,
  );
  // A twin set retired once its tanks went to sidemount (#5745). Legacy
  // rows reach the active list with a retired status, so it is listed.
  const twin = EquipmentItem(
    id: 'twin',
    name: 'Steel twin 10l',
    type: EquipmentType.tank,
    status: EquipmentStatus.retired,
  );
  const left = EquipmentItem(
    id: 'left',
    name: 'Sidemount left',
    type: EquipmentType.tank,
  );

  Widget build(
    String itemId,
    List<EquipmentComponent> edges, {
    int? partCount,
    String? hideParentId,
  }) => ProviderScope(
    overrides: [
      equipmentComponentsIndexProvider.overrideWith(
        (ref) async => ComponentsIndex.fromRows(edges),
      ),
      activeEquipmentProvider.overrideWith(
        (ref) async => [reg, yoke, hose, twin, left],
      ),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: AssemblyChips(
          itemId: itemId,
          partCount: partCount,
          hideParentId: hideParentId,
        ),
      ),
    ),
  );

  testWidgets('an assembly shows its component count', (tester) async {
    await tester.pumpWidget(
      build('reg', [edge('reg', 'hose'), edge('reg', 'yoke')]),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 components'), findsOneWidget);
  });

  testWidgets('a part of one assembly names it', (tester) async {
    await tester.pumpWidget(build('hose', [edge('reg', 'hose')]));
    await tester.pumpAndSettle();
    expect(find.text('Part of Cold water reg'), findsOneWidget);
  });

  testWidgets('a part of two assemblies shows the count', (tester) async {
    await tester.pumpWidget(
      build('hose', [edge('reg', 'hose'), edge('yoke', 'hose')]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Part of 2 assemblies'), findsOneWidget);
  });

  testWidgets('an unrelated item renders nothing', (tester) async {
    await tester.pumpWidget(build('yoke', [edge('reg', 'hose')]));
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsNothing);
  });

  group('assembly view (#5071)', () {
    testWidgets('a part count replaces the component count', (tester) async {
      await tester.pumpWidget(
        build('reg', [edge('reg', 'hose'), edge('reg', 'yoke')], partCount: 5),
      );
      await tester.pumpAndSettle();
      expect(find.text('5 parts'), findsOneWidget);
    });

    testWidgets('the chip naming the row above is left out', (tester) async {
      final edges = [edge('reg', 'hose')];
      await tester.pumpWidget(build('hose', edges, hideParentId: 'reg'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Part of'), findsNothing);
      expect(
        AssemblyChips.showsAny(
          ComponentsIndex.fromRows(edges),
          'hose',
          hideParentId: 'reg',
        ),
        isFalse,
      );
    });

    testWidgets('a part keeps the chip for its other assembly', (tester) async {
      await tester.pumpWidget(
        build('hose', [
          edge('reg', 'hose'),
          edge('yoke', 'hose'),
        ], hideParentId: 'reg'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Part of Travel reg'), findsOneWidget);
    });
  });

  group('a retired assembly (#5745)', () {
    final edges = [edge('twin', 'left')];

    testWidgets('a part still in service names no retired set', (tester) async {
      await tester.pumpWidget(build('left', edges));
      await tester.pumpAndSettle();
      expect(find.textContaining('Part of'), findsNothing);
    });

    testWidgets('the retired set counts no part still in service', (
      tester,
    ) async {
      await tester.pumpWidget(build('twin', edges));
      await tester.pumpAndSettle();
      expect(find.textContaining('component'), findsNothing);
    });
  });
}
