import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_detail_page.dart';
import 'package:submersion/features/equipment/presentation/providers/open_gear_sitting_provider.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_photos_section.dart';

import '../../../../helpers/test_database.dart';
import 'equipment_detail_page_unlock_harness.dart';

/// The gear item page tells a drop which sitting is open, and how to show
/// the Photos card for it (issue #5374).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
  });
  tearDown(tearDownTestDatabase);

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(EquipmentDetailPage)),
      );

  OpenGearSitting? openSitting(WidgetTester tester) => openGearSittingFor(
    containerOf(tester).read(openGearSittingsProvider),
    apex.id,
  );

  Future<void> settle(WidgetTester tester) async {
    // The page tells the drop slot after the frame's work.
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await settle(tester);
  }

  /// The Photos card open as its editor: the section given the sitting.
  final photosEditor = find.byWidgetPredicate(
    (w) => w is EquipmentPhotosSection && w.editing != null,
  );

  testWidgets('locked: the item, no sitting; unlocked: its sitting; '
      'Cancel: locked again', (tester) async {
    // The Cancel label is English.
    await pumpGearPage(tester, locale: const Locale('en'));
    await settle(tester);
    expect(openSitting(tester)?.equipmentId, apex.id);
    expect(openSitting(tester)?.session, isNull);

    await unlock(tester);
    final open = openSitting(tester);
    expect(open?.equipmentId, apex.id);
    expect(open?.session?.isDisposed, isFalse);

    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(containerOf(tester).read(openGearSittingsProvider), hasLength(1));
    expect(openSitting(tester)?.session, isNull);
  });

  testWidgets('showing the Photos card for a drop opens its editor', (
    tester,
  ) async {
    await pumpGearPage(tester);
    await unlock(tester);
    expect(photosEditor, findsNothing);

    openSitting(tester)!.showPhotosCard();
    await settle(tester);
    expect(photosEditor, findsOneWidget);
  });
}
