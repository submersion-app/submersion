import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_card_map.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

TripMapPoint _site(String id, double lat, double lon) => TripMapPoint(
  tripId: 'T',
  latitude: lat,
  longitude: lon,
  kind: TripMapPointKind.diveSite,
  label: id,
  siteId: id,
);

Future<void> _pump(WidgetTester tester, List<TripMapPoint> points) async {
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(child: TripCardMap(points: points, upcoming: false)),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// The small map on a trip card (issue #5886).
void main() {
  testWidgets('a card map draws a dot per pin point at its fixed size', (
    tester,
  ) async {
    await _pump(tester, [
      _site('a', 12.1, -68.2),
      _site('a', 12.1, -68.2),
      _site('b', 12.2, -68.3),
    ]);

    expect(find.byType(TripMapDot), findsNWidgets(2));
    expect(
      tester.getSize(find.byType(TripCardMap)),
      const Size.square(TripCardMap.size),
    );
  });

  testWidgets('a card map takes no taps and adds nothing for screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, [_site('a', 12.1, -68.2)]);

    expect(
      find.descendant(
        of: find.byType(TripCardMap),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );
    final node = tester.getSemantics(find.byType(TripCardMap));
    expect(node.label, isEmpty);
    expect(node.childrenCount, 0);
    semantics.dispose();
  });

  testWidgets('with no tiles it shows its dots and no spinner', (tester) async {
    // No tile server answers in a widget test: the card stands for a phone
    // offline that has never seen this region.
    await _pump(tester, [_site('a', 12.1, -68.2)]);

    expect(find.byType(TripMapDot), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a card map never pans or zooms', (tester) async {
    await _pump(tester, [_site('a', 12.1, -68.2)]);

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.interactionOptions.flags, InteractiveFlag.none);
  });

  // Review finding (issue #5886): a card that stays on screen while its trip
  // gains a place far away frames the new set.
  testWidgets('a card map frames its places again when they change', (
    tester,
  ) async {
    final places = ValueNotifier([_site('bonaire', 12.1, -68.2)]);
    addTearDown(places.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder<List<TripMapPoint>>(
                valueListenable: places,
                builder: (_, points, _) =>
                    TripCardMap(points: points, upcoming: false),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    places.value = [_site('fiji', -17.7, 178.0)];
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
    expect(camera.center.longitude, closeTo(178.0, 1));
  });
}
