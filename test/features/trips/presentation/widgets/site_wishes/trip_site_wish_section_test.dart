import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/presentation/providers/trip_day_picker_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_site_wish_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/site_wishes/trip_site_wish_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

final _t0 = DateTime(2026, 12, 1);

TripSiteWish _wish(String id, String siteId, {DateTime? checkedOffAt}) =>
    TripSiteWish(
      id: id,
      tripId: 't1',
      siteId: siteId,
      checkedOffAt: checkedOffAt,
      createdAt: _t0.add(Duration(minutes: id.codeUnitAt(0))),
      updatedAt: _t0,
    );

const _sites = {
  'kri': DiveSite(id: 'kri', name: 'Cape Kri', country: 'Indonesia'),
  'blue': DiveSite(id: 'blue', name: 'Blue Magic'),
  'melissa': DiveSite(id: 'melissa', name: "Melissa's Garden"),
  'sardines': DiveSite(id: 'sardines', name: 'Sardines Reef'),
};

Future<void> _pump(
  WidgetTester tester, {
  required List<TripSiteWish> wishes,
  List<Dive> dives = const [],
  Set<String> undived = const {},
  double width = 400,
  Trip? trip,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        tripSiteWishesProvider('t1').overrideWith((ref) async => wishes),
        divesForTripProvider('t1').overrideWith((ref) async => dives),
        tripUndivedPlanIdsProvider('t1').overrideWith((ref) async => undived),
        if (trip != null)
          tripByIdProvider('t1').overrideWith((ref) async => trip),
        for (final site in _sites.values)
          siteProvider(site.id).overrideWith((ref) async => site),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: TripSiteWishSection(tripId: 't1')),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty list says what it is for', (tester) async {
    await _pump(tester, wishes: const []);
    expect(find.text('Sites to dive'), findsOneWidget);
    expect(
      find.textContaining('Add the sites you hope to dive'),
      findsOneWidget,
    );
  });

  testWidgets('each wish shows its state as an icon and a word', (
    tester,
  ) async {
    final planned = Dive(
      id: 'p',
      dateTime: DateTime(2026, 12, 3, 9),
      site: _sites['blue'],
      isPlanned: true,
    );
    final logged = Dive(
      id: 'd',
      dateTime: DateTime(2026, 12, 4, 9),
      site: _sites['kri'],
    );
    await _pump(
      tester,
      wishes: [
        _wish('a', 'kri'),
        _wish('b', 'blue'),
        _wish('c', 'melissa'),
        _wish('d', 'sardines', checkedOffAt: _t0),
      ],
      dives: [planned, logged],
      undived: const {'p'},
    );

    expect(find.text('2 of 4 done'), findsOneWidget);
    expect(find.textContaining('Dived on'), findsOneWidget);
    expect(find.textContaining('Planned for'), findsOneWidget);
    expect(find.text('Not planned yet'), findsOneWidget);
    expect(find.text('Checked off'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.byIcon(Icons.event_outlined), findsOneWidget);
    expect(find.text('Cape Kri'), findsOneWidget);
    expect(find.text('Indonesia'), findsOneWidget);

    // The open wishes lead, the done ones follow.
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Blue Magic'), lessThan(top('Cape Kri')));
    expect(top("Melissa's Garden"), lessThan(top('Sardines Reef')));
  });

  testWidgets('outside a trip page it only reads', (tester) async {
    await _pump(tester, wishes: [_wish('a', 'kri')]);
    expect(find.byKey(const Key('trip-site-wish-add')), findsNothing);
    final box = tester.widget<Checkbox>(
      find.byKey(const Key('trip-site-wish-check-a')),
    );
    expect(box.onChanged, isNull);

    await tester.tap(find.byKey(const Key('trip-site-wish-menu-a')));
    await tester.pumpAndSettle();
    expect(find.text('Log a dive here in advance'), findsOneWidget);
    expect(find.text('Remove from list'), findsNothing);
  });

  testWidgets('a site dived many times on a long list fits a phone', (
    tester,
  ) async {
    final dives = [
      for (var i = 0; i < 12; i++)
        Dive(
          id: 'd$i',
          dateTime: DateTime(2026, 12, 2 + i),
          site: _sites['kri'],
        ),
    ];
    await _pump(
      tester,
      width: 320,
      wishes: [
        for (var i = 0; i < 30; i++) _wish(String.fromCharCode(65 + i), 'kri'),
      ],
      dives: dives,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Dived 12 times'), findsWidgets);
  });

  group('Plan dive (issue #5287)', () {
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(
        find.byWidgetPredicate((w) => w is PopupMenuButton).first,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a trip not dated yet offers no Plan dive', (tester) async {
      await _pump(
        tester,
        wishes: [_wish('a', 'kri')],
        trip: Trip(
          id: 't1',
          name: 'Raja Ampat',
          createdAt: _t0,
          updatedAt: _t0,
        ),
      );
      await openMenu(tester);
      expect(find.text('Log a dive here in advance'), findsNothing);
    });

    testWidgets('a dated trip offers Plan dive', (tester) async {
      await _pump(
        tester,
        wishes: [_wish('a', 'kri')],
        trip: Trip(
          id: 't1',
          name: 'Raja Ampat',
          startDate: DateTime(2027, 3, 3),
          endDate: DateTime(2027, 3, 10),
          createdAt: _t0,
          updatedAt: _t0,
        ),
      );
      await openMenu(tester);
      expect(find.text('Log a dive here in advance'), findsOneWidget);
    });
  });
}
