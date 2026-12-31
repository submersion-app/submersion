import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_details_editor.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_status_change.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The date a retired, sold or lost item left the diver's hands, set in
/// the Details card (issue #5588).
void main() {
  final gone = DateTime(2010, 2, 1);
  const key = EquipmentAttrKeys.ownershipEndDate;

  EquipmentAttribute endOn(DateTime date) => EquipmentAttribute.curated(
    equipmentId: 'g1',
    key: key,
    valueNum: date.millisecondsSinceEpoch.toDouble(),
  );

  group('Details editor', () {
    const regulator = EquipmentItem(
      id: 'g1',
      name: 'Apex',
      type: EquipmentType.regulator,
    );

    setUp(() async {
      await setUpTestDatabase();
      addTearDown(SyncCoordinator.reset);
    });
    tearDown(tearDownTestDatabase);

    Future<EditSession<EquipmentItem>> pumpEditor(
      WidgetTester tester,
      EquipmentItem item,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2600);
      addTearDown(tester.view.reset);
      final session = EditSession(item);
      addTearDown(session.dispose);
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            activeEquipmentProvider.overrideWith(
              (ref) => Future.value(const <EquipmentItem>[]),
            ),
            equipmentDiveCountProvider(item.id).overrideWith((ref) async => 3),
            equipmentTripCountProvider(item.id).overrideWith((ref) async => 1),
          ].cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: GearItemDetailsEditor(session: session),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return session;
    }

    final endField = find.byKey(const ValueKey('gear-edit-ownership-end'));

    Future<void> pickStatus(WidgetTester tester, String label) async {
      await tester.tap(find.byKey(const ValueKey('gear-edit-status')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('gear in hand shows no end date', (tester) async {
      await pumpEditor(tester, regulator);
      expect(endField, findsNothing);
    });

    testWidgets('retiring it offers today, labelled by the status', (
      tester,
    ) async {
      final session = await pumpEditor(tester, regulator);

      await pickStatus(tester, 'Retired');

      expect(endField, findsOneWidget);
      expect(find.text('Retired on'), findsOneWidget);
      expect(session.working.ownershipEndDate, isNotNull);
      final now = DateTime.now();
      expect(
        session.working.ownershipEndDate,
        DateTime(now.year, now.month, now.day),
      );

      await pickStatus(tester, 'Sold');
      expect(find.text('Sold on'), findsOneWidget);

      await pickStatus(tester, 'Lost');
      expect(find.text('Lost on'), findsOneWidget);
    });

    testWidgets('bringing it back clears the date', (tester) async {
      final retired = regulator.copyWith(
        status: EquipmentStatus.retired,
        isActive: false,
        attributes: [endOn(gone)],
      );
      final session = await pumpEditor(tester, retired);
      expect(endField, findsOneWidget);

      await pickStatus(tester, 'Active');

      expect(endField, findsNothing);
      expect(session.working.ownershipEndDate, isNull);
    });

    testWidgets('opening an undated gone item changes nothing', (tester) async {
      final sold = regulator.copyWith(
        status: EquipmentStatus.sold,
        isActive: false,
      );
      final session = await pumpEditor(tester, sold);

      expect(endField, findsOneWidget);
      expect(session.working.ownershipEndDate, isNull);
      expect(session.isDirty, isFalse);
    });

    testWidgets('the date can be cleared', (tester) async {
      final lost = regulator.copyWith(
        status: EquipmentStatus.lost,
        attributes: [endOn(gone)],
      );
      final session = await pumpEditor(tester, lost);

      await tester.tap(
        find.descendant(of: endField, matching: find.byIcon(Icons.clear)),
      );
      await tester.pumpAndSettle();

      expect(session.working.ownershipEndDate, isNull);
    });

    testWidgets('an inactive Lost row reads Lost on, as on its page', (
      tester,
    ) async {
      final lost = regulator.copyWith(
        status: EquipmentStatus.lost,
        isActive: false,
        attributes: [endOn(gone)],
      );
      await pumpEditor(tester, lost);

      expect(find.text('Lost on'), findsOneWidget);
      expect(find.text('Retired on'), findsNothing);
    });

    testWidgets('picking the status already set changes nothing', (
      tester,
    ) async {
      final sold = regulator.copyWith(
        status: EquipmentStatus.sold,
        isActive: false,
      );
      final session = await pumpEditor(tester, sold);

      await pickStatus(tester, 'Sold');

      expect(session.working.ownershipEndDate, isNull);
      expect(session.isDirty, isFalse);
    });

    testWidgets('a cleared date stays cleared through a status change', (
      tester,
    ) async {
      final retired = regulator.copyWith(
        status: EquipmentStatus.retired,
        isActive: false,
        attributes: [endOn(gone)],
      );
      final session = await pumpEditor(tester, retired);

      await tester.tap(
        find.descendant(of: endField, matching: find.byIcon(Icons.clear)),
      );
      await tester.pumpAndSettle();
      await pickStatus(tester, 'Sold');

      expect(session.working.ownershipEndDate, isNull);
    });

    testWidgets('a stale date on owned gear gives way to today', (
      tester,
    ) async {
      final stale = regulator.copyWith(attributes: [endOn(gone)]);
      final session = await pumpEditor(tester, stale);

      await pickStatus(tester, 'Retired');

      final now = DateTime.now();
      expect(
        session.working.ownershipEndDate,
        DateTime(now.year, now.month, now.day),
      );
    });

    testWidgets('changing the status and back keeps the stored date', (
      tester,
    ) async {
      final retired = regulator.copyWith(
        status: EquipmentStatus.retired,
        isActive: false,
        attributes: [endOn(gone)],
      );
      final session = await pumpEditor(tester, retired);

      await pickStatus(tester, 'Active');
      await pickStatus(tester, 'Retired');

      expect(session.working.ownershipEndDate, gone);
    });

    group('the date follows the status (issue #6254)', () {
      DateTime today() {
        final now = DateTime.now();
        return DateTime(now.year, now.month, now.day);
      }

      EditSession<EquipmentItem> sitting(
        EquipmentStatus status, {
        DateTime? end,
      }) {
        final session = EditSession(
          regulator.copyWith(
            status: status,
            isActive: status == EquipmentStatus.active,
            attributes: [if (end != null) endOn(end)],
          ),
        );
        addTearDown(session.dispose);
        return session;
      }

      test('Retired gear sold now is dated today, and back again', () {
        final session = sitting(EquipmentStatus.retired, end: gone);

        setGearStatus(session, EquipmentStatus.sold);
        expect(session.working.ownershipEndDate, today());

        setGearStatus(session, EquipmentStatus.retired);
        expect(session.working.ownershipEndDate, gone);
        expect(session.isDirty, isFalse);
      });

      test('Retired gear brought back, then sold, is dated today', () {
        final session = sitting(EquipmentStatus.retired, end: gone);
        setGearStatus(session, EquipmentStatus.active);
        setGearStatus(session, EquipmentStatus.sold);
        expect(session.working.ownershipEndDate, today());
      });

      test('Sold gear changed and changed back keeps its date', () {
        final session = sitting(EquipmentStatus.sold, end: gone);
        for (final via in [EquipmentStatus.retired, EquipmentStatus.active]) {
          setGearStatus(session, via);
          setGearStatus(session, EquipmentStatus.sold);
          expect(session.working.ownershipEndDate, gone, reason: via.name);
        }
      });

      test('passing through Sold keeps the date it was gone on', () {
        final session = sitting(EquipmentStatus.retired, end: gone);
        setGearStatus(session, EquipmentStatus.sold);
        setGearStatus(session, EquipmentStatus.lost);
        expect(session.working.ownershipEndDate, gone);
      });

      test('clearing the day it sold keeps the day it was retired', () {
        for (final after in [EquipmentStatus.retired, EquipmentStatus.lost]) {
          final session = sitting(EquipmentStatus.retired, end: gone);
          setGearStatus(session, EquipmentStatus.sold);
          setGearOwnershipEnd(session, null);
          setGearStatus(session, after);
          expect(session.working.ownershipEndDate, gone, reason: after.name);
        }
      });

      test('a cleared day it sold stays cleared on the way back to Sold', () {
        for (final via in [
          EquipmentStatus.retired,
          EquipmentStatus.lost,
          EquipmentStatus.active,
        ]) {
          final session = sitting(EquipmentStatus.retired, end: gone);
          setGearStatus(session, EquipmentStatus.sold);
          setGearOwnershipEnd(session, null);
          setGearStatus(session, via);
          setGearStatus(session, EquipmentStatus.sold);
          expect(session.working.ownershipEndDate, isNull, reason: via.name);

          // The clear was of the day it sold, not the day it was retired.
          setGearStatus(session, EquipmentStatus.retired);
          expect(session.working.ownershipEndDate, gone, reason: via.name);
        }
      });

      test('a date picked after that clear is kept', () {
        final session = sitting(EquipmentStatus.retired, end: gone);
        final picked = DateTime(2024, 6, 2);
        setGearStatus(session, EquipmentStatus.sold);
        setGearOwnershipEnd(session, null);
        setGearStatus(session, EquipmentStatus.retired);
        setGearStatus(session, EquipmentStatus.sold);
        setGearOwnershipEnd(session, endOn(picked));

        setGearStatus(session, EquipmentStatus.retired);
        setGearStatus(session, EquipmentStatus.sold);
        expect(session.working.ownershipEndDate, picked);
      });

      test('clearing the day it was retired keeps the day it sold', () {
        for (final via in [EquipmentStatus.retired, EquipmentStatus.lost]) {
          final session = sitting(EquipmentStatus.sold, end: gone);
          setGearStatus(session, via);
          setGearOwnershipEnd(session, null);
          setGearStatus(session, EquipmentStatus.sold);
          expect(session.working.ownershipEndDate, gone, reason: via.name);
          expect(session.isDirty, isFalse, reason: via.name);

          // The clear still stands for the status it was made under.
          setGearStatus(session, via);
          expect(session.working.ownershipEndDate, isNull, reason: via.name);
        }
      });

      group('a date synced in while another status is set', () {
        final corrected = DateTime(2010, 2, 5);
        EquipmentItem storedAs(EquipmentStatus status, {DateTime? end}) =>
            regulator.copyWith(
              status: status,
              isActive: status == EquipmentStatus.active,
              attributes: [if (end != null) endOn(end)],
            );

        test('is the one the status comes back to', () {
          for (final (was, via) in [
            (EquipmentStatus.sold, EquipmentStatus.retired),
            (EquipmentStatus.sold, EquipmentStatus.active),
            (EquipmentStatus.retired, EquipmentStatus.sold),
          ]) {
            final reason = '${was.name} via ${via.name}';
            final session = sitting(was, end: gone);
            setGearStatus(session, via);
            session.rebase(storedAs(was, end: corrected));
            setGearStatus(session, was);
            expect(session.working.ownershipEndDate, corrected, reason: reason);
            expect(session.isDirty, isFalse, reason: reason);
          }
        });

        test('goes on from Sold to a third status', () {
          final session = sitting(EquipmentStatus.retired, end: gone);
          setGearStatus(session, EquipmentStatus.sold);
          session.rebase(storedAs(EquipmentStatus.retired, end: corrected));
          setGearStatus(session, EquipmentStatus.lost);
          expect(session.working.ownershipEndDate, corrected);
        });

        test('does not replace one typed here', () {
          final typed = DateTime(2020, 5, 4);
          final session = sitting(EquipmentStatus.sold, end: gone);
          setGearOwnershipEnd(session, endOn(typed));
          setGearStatus(session, EquipmentStatus.retired);
          session.rebase(storedAs(EquipmentStatus.sold, end: corrected));
          setGearStatus(session, EquipmentStatus.sold);
          expect(session.working.ownershipEndDate, typed);
        });

        test('gear brought back elsewhere is dated today when sold again', () {
          final session = sitting(EquipmentStatus.sold, end: gone);
          setGearStatus(session, EquipmentStatus.active);
          session.rebase(storedAs(EquipmentStatus.active));
          setGearStatus(session, EquipmentStatus.sold);
          expect(session.working.ownershipEndDate, today());
        });
      });

      test('a date cleared before Sold stays cleared after it', () {
        final session = sitting(EquipmentStatus.retired, end: gone);
        setGearOwnershipEnd(session, null);
        setGearStatus(session, EquipmentStatus.sold);
        setGearStatus(session, EquipmentStatus.retired);
        expect(session.working.ownershipEndDate, isNull);
      });

      test('undated Retired gear stays undated through Sold', () {
        final session = sitting(EquipmentStatus.retired);
        setGearStatus(session, EquipmentStatus.sold);
        setGearStatus(session, EquipmentStatus.retired);
        expect(session.working.ownershipEndDate, isNull);
        expect(session.isDirty, isFalse);
      });

      test('undated gear changed and changed back stays undated', () {
        for (final (was, via) in [
          (EquipmentStatus.sold, EquipmentStatus.retired),
          (EquipmentStatus.sold, EquipmentStatus.active),
          (EquipmentStatus.retired, EquipmentStatus.active),
        ]) {
          final session = sitting(was);
          setGearStatus(session, via);
          setGearStatus(session, was);
          final reason = '${was.name} via ${via.name}';
          expect(session.working.ownershipEndDate, isNull, reason: reason);
          expect(session.isDirty, isFalse, reason: reason);
        }
      });

      test('owned gear passed through Sold is dated today', () {
        final session = sitting(EquipmentStatus.active);
        setGearStatus(session, EquipmentStatus.sold);
        setGearStatus(session, EquipmentStatus.lost);
        expect(session.working.ownershipEndDate, today());
      });

      test('a date typed in the sitting comes back', () {
        final session = sitting(EquipmentStatus.active);
        final typed = DateTime(2020, 5, 4);
        setGearStatus(session, EquipmentStatus.sold);
        setGearOwnershipEnd(session, endOn(typed));

        setGearStatus(session, EquipmentStatus.active);
        expect(session.working.ownershipEndDate, isNull);
        setGearStatus(session, EquipmentStatus.sold);
        expect(session.working.ownershipEndDate, typed);
      });

      test('a date typed and then cleared does not come back', () {
        final session = sitting(EquipmentStatus.active);
        setGearStatus(session, EquipmentStatus.sold);
        setGearOwnershipEnd(session, endOn(DateTime(2020, 5, 4)));
        setGearStatus(session, EquipmentStatus.active);
        setGearStatus(session, EquipmentStatus.sold);
        setGearOwnershipEnd(session, null);

        setGearStatus(session, EquipmentStatus.retired);
        setGearOwnershipEnd(session, endOn(DateTime(2021)));
        setGearStatus(session, EquipmentStatus.sold);
        expect(session.working.ownershipEndDate, isNull);
      });
    });

    testWidgets('Owned For runs to the end date', (tester) async {
      final retired = regulator.copyWith(
        status: EquipmentStatus.retired,
        isActive: false,
        purchaseDate: DateTime(2004, 2, 1),
        attributes: [endOn(gone)],
      );
      await pumpEditor(tester, retired);

      expect(find.text('Owned For'), findsOneWidget);
      expect(find.textContaining('6 years'), findsOneWidget);
    });

    testWidgets('Owned For is hidden for gone gear without an end', (
      tester,
    ) async {
      final retired = regulator.copyWith(
        status: EquipmentStatus.retired,
        isActive: false,
        purchaseDate: DateTime(2004, 2, 1),
      );
      await pumpEditor(tester, retired);

      expect(find.text('Owned For'), findsNothing);
    });
  });
}
