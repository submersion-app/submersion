import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_header_figures.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The usage figures in a gear item's header (issue #6209): dives, dive time
/// (issue #3550), trips and how long it has been owned, each under the rule
/// its Details row had.
void main() {
  const id = 'item';
  const dives = ValueKey('equipment-figure-dives');
  const diveTime = ValueKey('equipment-figure-diveTime');
  const trips = ValueKey('equipment-figure-trips');
  const ownedFor = ValueKey('equipment-figure-ownedFor');

  const mask = EquipmentItem(id: id, name: 'Mask', type: EquipmentType.mask);

  Future<void> pump(
    WidgetTester tester, {
    EquipmentItem item = mask,
    Future<int> Function(Ref ref)? diveCount,
    Future<int> Function(Ref ref)? seconds,
    Future<int> Function(Ref ref)? tripCount,
    Locale locale = const Locale('en'),
    double width = 600,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentDiveCountProvider(
            id,
          ).overrideWith(diveCount ?? (ref) async => 0),
          equipmentDiveTimeProvider(
            id,
          ).overrideWith(seconds ?? (ref) async => 0),
          equipmentTripCountProvider(
            id,
          ).overrideWith(tripCount ?? (ref) async => 0),
        ].cast(),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(body: EquipmentHeaderFigures(equipment: item)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inTile(Key tile, String text) =>
      find.descendant(of: find.byKey(tile), matching: find.text(text));

  testWidgets('dives and trips show a number over their label', (tester) async {
    await pump(
      tester,
      diveCount: (ref) async => 25,
      tripCount: (ref) async => 4,
    );

    expect(inTile(dives, '25'), findsOneWidget);
    expect(inTile(dives, 'Dives'), findsOneWidget);
    expect(inTile(trips, '4'), findsOneWidget);
    expect(inTile(trips, 'Trips'), findsOneWidget);
  });

  testWidgets('a large count is grouped for the locale', (tester) async {
    await pump(tester, diveCount: (ref) async => 15000);
    expect(inTile(dives, '15,000'), findsOneWidget);
  });

  testWidgets('a count above zero is a button that says what it opens', (
    tester,
  ) async {
    await pump(tester, diveCount: (ref) async => 3);

    expect(
      find.descendant(
        of: find.byKey(dives),
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(find.byKey(dives)),
      matchesSemantics(
        label: 'View dives using this equipment',
        value: '3 dives',
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    expect(tester.getSize(find.byKey(dives)).height, greaterThanOrEqualTo(48));
    // A single digit and a chevron are narrower than a finger, and the test
    // font's wide label hides that: the tile's own floor is what holds.
    final floor = tester.widget<ConstrainedBox>(
      find
          .descendant(
            of: find.byKey(dives),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(floor.constraints.minWidth, 48);
    expect(floor.constraints.minHeight, 48);
  });

  testWidgets('the chevron points onward in a right-to-left locale', (
    tester,
  ) async {
    await pump(tester, diveCount: (ref) async => 3, locale: const Locale('ar'));

    Finder icon(IconData data) =>
        find.descendant(of: find.byKey(dives), matching: find.byIcon(data));
    expect(icon(Icons.chevron_left), findsOneWidget);
    expect(icon(Icons.chevron_right), findsNothing);
  });

  testWidgets('a figure that opens nothing reads as one value and label', (
    tester,
  ) async {
    await pump(tester, seconds: (ref) async => 113040);

    expect(
      tester.getSemantics(find.byKey(diveTime)),
      matchesSemantics(label: '31.4 hours\nDive Time'),
    );
  });

  testWidgets('a zero count shows and opens nothing', (tester) async {
    await pump(tester);

    expect(inTile(dives, '0'), findsOneWidget);
    expect(inTile(trips, '0'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('a count still loading shows dots, a failed one no tile', (
    tester,
  ) async {
    final pending = Completer<int>();
    await pump(
      tester,
      diveCount: (ref) => pending.future,
      tripCount: (ref) async => throw StateError('no database'),
    );

    expect(inTile(dives, '...'), findsOneWidget);
    expect(find.byKey(trips), findsNothing);
    expect(find.textContaining('no database'), findsNothing);

    pending.complete(2);
    await tester.pumpAndSettle();
    expect(inTile(dives, '2'), findsOneWidget);
  });

  testWidgets('a figure that opens a list lines up with one that does not', (
    tester,
  ) async {
    await pump(
      tester,
      diveCount: (ref) async => 25,
      seconds: (ref) async => 69840,
    );

    expect(
      tester.getTopLeft(inTile(dives, 'Dives')).dy,
      tester.getTopLeft(inTile(diveTime, 'Dive Time')).dy,
    );
    expect(
      tester.getSize(find.byKey(dives)).height,
      tester.getSize(find.byKey(diveTime)).height,
    );
  });

  // As the rows these figures replaced did: a number is never shown, or
  // offered as a link, on the strength of a read that has since failed.
  testWidgets('a count whose later read fails is hidden', (tester) async {
    final failing = StateProvider<bool>((ref) => false);
    await pump(
      tester,
      diveCount: (ref) async {
        if (ref.watch(failing)) throw StateError('no database');
        return 3;
      },
      tripCount: (ref) async {
        if (ref.watch(failing)) throw StateError('no database');
        return 2;
      },
    );
    expect(inTile(dives, '3'), findsOneWidget);
    expect(inTile(trips, '2'), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(EquipmentHeaderFigures)),
    ).read(failing.notifier).state = true;
    await tester.pumpAndSettle();

    expect(find.byKey(dives), findsNothing);
    expect(find.byKey(trips), findsNothing);
    expect(find.textContaining('no database'), findsNothing);
  });

  // The Trips count reloads on every dive write (its filter reads the
  // dives) and keeps its number meanwhile; the Dives count shows that it
  // is being read again.
  testWidgets('through a reload Trips keeps its number and Dives shows dots', (
    tester,
  ) async {
    final version = StateProvider<int>((ref) => 0);
    Future<int> slow(Ref ref, int count) async {
      ref.watch(version);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return count;
    }

    await pump(
      tester,
      diveCount: (ref) => slow(ref, 3),
      tripCount: (ref) => slow(ref, 2),
    );
    expect(inTile(dives, '3'), findsOneWidget);
    expect(inTile(trips, '2'), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(EquipmentHeaderFigures)),
    ).read(version.notifier).state++;
    await tester.pump();

    expect(inTile(trips, '2'), findsOneWidget);
    expect(inTile(dives, '...'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(inTile(dives, '3'), findsOneWidget);
    expect(inTile(trips, '2'), findsOneWidget);
  });

  group('dive time', () {
    testWidgets('shows the total as hours with one decimal', (tester) async {
      await pump(tester, seconds: (ref) async => 113040);

      expect(inTile(diveTime, 'Dive Time'), findsOneWidget);
      expect(inTile(diveTime, '31.4 hours'), findsOneWidget);
    });

    testWidgets('keeps the decimal on a whole number of hours', (tester) async {
      await pump(tester, seconds: (ref) async => 7200);
      expect(inTile(diveTime, '2.0 hours'), findsOneWidget);
    });

    testWidgets('shows the number in the active locale', (tester) async {
      final previous = Intl.defaultLocale;
      Intl.defaultLocale = 'de';
      addTearDown(() => Intl.defaultLocale = previous);

      await pump(
        tester,
        seconds: (ref) async => 113040,
        locale: const Locale('de'),
      );

      expect(inTile(diveTime, 'Tauchzeit'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(diveTime),
          matching: find.textContaining('31,4'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('groups a large total as the dive count is grouped', (
      tester,
    ) async {
      await pump(
        tester,
        diveCount: (ref) async => 15000,
        seconds: (ref) async => 40500000,
      );

      expect(inTile(dives, '15,000'), findsOneWidget);
      expect(inTile(diveTime, '11,250.0 hours'), findsOneWidget);
    });

    testWidgets('draws no tile for a zero total', (tester) async {
      await pump(tester);
      expect(find.byKey(diveTime), findsNothing);
    });

    // Its own pump: a scope pumped again keeps the first read's state.
    testWidgets('draws no tile for a failed read', (tester) async {
      await pump(tester, seconds: (ref) async => throw StateError('gone'));

      expect(find.byKey(diveTime), findsNothing);
      expect(find.textContaining('gone'), findsNothing);
      // The other figures are still there.
      expect(find.byKey(dives), findsOneWidget);
    });

    testWidgets('appears once its read lands', (tester) async {
      final pending = Completer<int>();
      await pump(tester, seconds: (ref) => pending.future);
      expect(find.byKey(diveTime), findsNothing);

      pending.complete(3600);
      await tester.pumpAndSettle();
      expect(inTile(diveTime, '1.0 hours'), findsOneWidget);
    });
  });

  group('owned for', () {
    testWidgets('shows for owned gear with a purchase date', (tester) async {
      await pump(
        tester,
        item: mask.copyWith(
          purchaseDate: DateTime.now().subtract(const Duration(days: 800)),
        ),
      );

      expect(inTile(ownedFor, 'Owned For'), findsOneWidget);
      expect(inTile(ownedFor, '2 years, 2 months'), findsOneWidget);
    });

    testWidgets('is absent with no purchase date', (tester) async {
      await pump(tester);
      expect(find.byKey(ownedFor), findsNothing);
    });

    testWidgets('is absent for gear the diver does not own', (tester) async {
      await pump(
        tester,
        item: mask.copyWith(
          status: EquipmentStatus.rental,
          purchaseDate: DateTime(2020),
        ),
      );
      expect(find.byKey(ownedFor), findsNothing);
    });
  });

  group('a fill card', () {
    const card = EquipmentItem(
      id: id,
      name: 'Ten fills',
      type: EquipmentType.fillCard,
    );

    testWidgets('has no dive figures', (tester) async {
      await pump(
        tester,
        item: card.copyWith(purchaseDate: DateTime(2020)),
        diveCount: (ref) async => 9,
        seconds: (ref) async => 3600,
        tripCount: (ref) async => 2,
      );

      expect(find.byKey(dives), findsNothing);
      expect(find.byKey(diveTime), findsNothing);
      expect(find.byKey(trips), findsNothing);
      expect(find.byKey(ownedFor), findsOneWidget);
    });

    testWidgets('with nothing to show takes no room', (tester) async {
      await pump(tester, item: card);
      expect(tester.getSize(find.byType(EquipmentHeaderFigures)), Size.zero);
    });
  });

  // The page fades what it calculates while unlocked, with a word on the
  // faded block's edge: no block, no word.
  testWidgets('its frame is drawn only around tiles', (tester) async {
    const frame = ValueKey('frame');
    Widget framed(Widget child) => KeyedSubtree(key: frame, child: child);
    Future<void> pumpFramed(EquipmentItem item) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentDiveCountProvider(id).overrideWith((ref) async => 0),
          equipmentDiveTimeProvider(id).overrideWith((ref) async => 0),
          equipmentTripCountProvider(id).overrideWith((ref) async => 0),
        ].cast(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: EquipmentHeaderFigures(equipment: item, frame: framed),
          ),
        ),
      ),
    );

    await pumpFramed(mask);
    await tester.pumpAndSettle();
    expect(find.byKey(frame), findsOneWidget);

    await pumpFramed(
      const EquipmentItem(id: id, name: 'Fills', type: EquipmentType.fillCard),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(frame), findsNothing);
  });

  testWidgets('long values wrap on a narrow header', (tester) async {
    await pump(
      tester,
      item: mask.copyWith(
        purchaseDate: DateTime.now().subtract(const Duration(days: 4715)),
      ),
      diveCount: (ref) async => 15000,
      seconds: (ref) async => 36000000,
      tripCount: (ref) async => 1200,
      width: 320,
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(ownedFor), findsOneWidget);
    expect(
      tester.getRect(find.byType(EquipmentHeaderFigures)).right,
      lessThanOrEqualTo(320),
    );
  });
}
