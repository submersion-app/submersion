import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_autofill.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_cards.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_card_ids.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_map_card_editor.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/location_picker_map.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// The dive centre Map card's editor (issue #4527, phase 3).
void main() {
  DiveCenter centre() => DiveCenter(
    id: 'dc1',
    name: 'Reef Divers',
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );

  testWidgets('pick from map sets the coordinates', (tester) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(centre());
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(
              session: session,
              pickLocation: (context, initial) async => const PickedLocation(
                latitude: 28.5,
                longitude: 34.5,
                place: PlaceLookup.empty(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dive-center-edit-pick-map')));
    await tester.pumpAndSettle();

    expect(session.valueOf(diveCenterCoordinatesField), (
      latitude: 28.5,
      longitude: 34.5,
    ));
    expect(session.changedCardIds, {'map'});
  });

  test('out of range coordinates are invalid', () {
    final session = EditSession(centre())
      ..set(diveCenterCoordinatesField, (latitude: 91.0, longitude: 0.0));
    final card = diveCenterEditCards[DiveCenterCardId.map]!;
    expect(card.isValid!(session), isFalse);
    session.set(diveCenterCoordinatesField, (latitude: 45.0, longitude: 0.0));
    expect(card.isValid!(session), isTrue);
    session.dispose();
  });

  testWidgets('an unreadable longitude names the longitude', (tester) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(centre());
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '28.5');
    await tester.enterText(fields.at(1), 'abc');
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    // Said once, under the field, as the site card says it.
    expect(find.text(l.common_coordinates_invalidLongitude), findsOneWidget);
    expect(find.text(l.common_coordinates_invalidLatitude), findsNothing);
    expect(session.isDirty, isFalse);
  });

  testWidgets('half a position says once which half is missing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(centre());
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '28.5');
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    expect(find.text(l.common_coordinates_longitudeRequired), findsOneWidget);
    expect(find.text(l.common_coordinates_invalidLongitude), findsNothing);
    expect(session.isDirty, isFalse);
  });

  testWidgets('unreadable text marks the Map card invalid for the page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = RecordEditController<DiveCenter>(onSave: (_) async {})
      ..unlock(centre());
    addTearDown(controller.dispose);
    final session = controller.session!;
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: RecordEditScope<DiveCenter>(
          controller: controller,
          child: Scaffold(
            body: SingleChildScrollView(
              child: DiveCenterMapCardEditor(session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.invalidCardIds, isEmpty);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '28.5');
    await tester.enterText(fields.at(1), 'abc');
    await tester.pumpAndSettle();

    expect(controller.invalidCardIds, {'map'});

    await tester.enterText(fields.at(1), '34.5');
    await tester.pumpAndSettle();
    expect(controller.invalidCardIds, isEmpty);
  });

  testWidgets('a lookup for an address changed meanwhile sets nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(
      DiveCenter(
        id: 'dc1',
        name: 'Reef Divers',
        city: 'Dahab',
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(session.dispose);
    final locations = _SlowLocations();
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          locationServiceProvider.overrideWithValue(locations),
        ],
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    await tester.tap(find.text(l.diveCenters_action_lookupFromAddress));
    await tester.pump();
    session.set(diveCenterCityField, 'Sharm');

    locations.answer.complete();
    await tester.pumpAndSettle();
    expect(session.isSettled, isTrue);
    expect(session.valueOf(diveCenterCoordinatesField), isNull);
  });

  group('a match from Search for details', () {
    const place = OsmPlace(
      name: 'Reef Divers',
      isDiveBusiness: true,
      latitude: 28.5,
      longitude: 34.5,
    );
    const matched = (latitude: 28.5, longitude: 34.5);

    Future<EditSession<DiveCenter>> pump(
      WidgetTester tester, {
      LocationService? locations,
      DiveCenterLocationPicker? pickLocation,
    }) async {
      tester.view.physicalSize = const Size(700, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = EditSession(centre().copyWith(city: 'Dahab'));
      addTearDown(session.dispose);
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            if (locations != null)
              locationServiceProvider.overrideWithValue(locations),
          ],
          child: SingleChildScrollView(
            child: pickLocation == null
                ? DiveCenterMapCardEditor(session: session)
                : DiveCenterMapCardEditor(
                    session: session,
                    pickLocation: pickLocation,
                  ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return session;
    }

    testWidgets('leaves a half-typed latitude alone', (tester) async {
      final session = await pump(tester);
      final latitude = find.byType(TextField).at(0);
      await tester.enterText(latitude, '48.1');
      await tester.pump();

      fillDiveCenterFrom(session, place);
      await tester.pump();

      expect(session.valueOf(diveCenterCoordinatesField), isNull);
      expect(tester.widget<TextField>(latitude).controller!.text, '48.1');
    });

    testWidgets('leaves a longitude being retyped over a looked-up place', (
      tester,
    ) async {
      final session = await pump(tester);
      // OpenStreetMap gives seven decimals and the card shows six.
      const lookedUp = (latitude: 28.1234567, longitude: 34.7654321);
      rememberAddressCoordinates(session, lookedUp);
      session.set(diveCenterCoordinatesField, lookedUp);
      await tester.pumpAndSettle();
      final longitude = find.byType(TextField).at(1);
      await tester.enterText(longitude, '');
      await tester.pump();

      fillDiveCenterFrom(
        session,
        const OsmPlace(
          name: 'Reef Divers',
          isDiveBusiness: true,
          street: 'Lagoon Road',
          latitude: 28.5,
          longitude: 34.5,
        ),
      );
      await tester.pumpAndSettle();

      expect(session.valueOf(diveCenterStreetField), 'Lagoon Road');
      expect(session.valueOf(diveCenterCoordinatesField), lookedUp);
      expect(tester.widget<TextField>(longitude).controller!.text, isEmpty);
    });

    testWidgets('replaces a looked-up place shown again over that text', (
      tester,
    ) async {
      final locations = _SlowLocations()..answer.complete();
      final session = await pump(tester, locations: locations);
      final lookUp = find.text(
        AppLocalizationsEn().diveCenters_action_lookupFromAddress,
      );
      await tester.tap(lookUp);
      await tester.pumpAndSettle();
      final longitude = find.byType(TextField).at(1);
      await tester.enterText(longitude, '');
      await tester.pump();
      await tester.tap(lookUp);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(longitude).controller!.text, '2.000000');

      fillDiveCenterFrom(session, place);

      expect(session.valueOf(diveCenterCoordinatesField), matched);
    });

    testWidgets('leaves a looked-up place the diver confirmed on the map', (
      tester,
    ) async {
      final locations = _SlowLocations()..answer.complete();
      final session = await pump(
        tester,
        locations: locations,
        pickLocation: (_, initial) async => PickedLocation(
          latitude: initial!.latitude,
          longitude: initial.longitude,
          place: const PlaceLookup.empty(),
        ),
      );
      await tester.tap(
        find.text(AppLocalizationsEn().diveCenters_action_lookupFromAddress),
      );
      await tester.pumpAndSettle();
      final lookedUp = session.valueOf(diveCenterCoordinatesField);
      expect(lookedUp, isNotNull);
      await tester.tap(find.byKey(const ValueKey('dive-center-edit-pick-map')));
      await tester.pumpAndSettle();

      fillDiveCenterFrom(session, place);

      expect(session.valueOf(diveCenterCoordinatesField), lookedUp);
    });

    testWidgets('taken back keeps a longitude being retyped', (tester) async {
      final session = await pump(tester);
      final fill = fillDiveCenterFrom(session, place);
      await tester.pumpAndSettle();
      final longitude = find.byType(TextField).at(1);
      await tester.enterText(longitude, '');
      await tester.pump();

      fill.undo();
      await tester.pumpAndSettle();

      expect(session.valueOf(diveCenterCoordinatesField), matched);
      expect(tester.widget<TextField>(longitude).controller!.text, isEmpty);
      final latitude = find.byType(TextField).at(0);
      expect(tester.widget<TextField>(latitude).controller!.text, '28.500000');
    });

    testWidgets('fills them once that latitude is cleared', (tester) async {
      final session = await pump(tester);
      final latitude = find.byType(TextField).at(0);
      await tester.enterText(latitude, '48.1');
      await tester.enterText(latitude, '');
      await tester.pump();

      fillDiveCenterFrom(session, place);

      expect(session.valueOf(diveCenterCoordinatesField), matched);
    });

    testWidgets('fills them once the card with that text has closed', (
      tester,
    ) async {
      final session = await pump(tester);
      await tester.enterText(find.byType(TextField).at(0), '48.1');
      await tester.pumpWidget(const SizedBox());

      fillDiveCenterFrom(session, place);

      expect(session.valueOf(diveCenterCoordinatesField), matched);
    });

    testWidgets('replaces what the card looked up from the address', (
      tester,
    ) async {
      final locations = _SlowLocations()..answer.complete();
      final session = await pump(tester, locations: locations);
      await tester.tap(
        find.text(AppLocalizationsEn().diveCenters_action_lookupFromAddress),
      );
      await tester.pumpAndSettle();
      expect(session.valueOf(diveCenterCoordinatesField), isNotNull);

      fillDiveCenterFrom(session, place);

      expect(session.valueOf(diveCenterCoordinatesField), matched);
    });
  });

  testWidgets('a pick clears the error left by unreadable text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(centre());
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(
              session: session,
              pickLocation: (context, initial) async => const PickedLocation(
                latitude: 28.5,
                longitude: 34.5,
                place: PlaceLookup.empty(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '1');
    await tester.enterText(fields.at(1), 'abc');
    await tester.pumpAndSettle();
    final l = AppLocalizationsEn();
    expect(find.text(l.common_coordinates_invalidLongitude), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dive-center-edit-pick-map')));
    await tester.pumpAndSettle();

    expect(find.text(l.common_coordinates_invalidLongitude), findsNothing);
  });

  testWidgets('Save waits for a lookup asked for on the card', (tester) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(
      DiveCenter(
        id: 'dc1',
        name: 'Reef Divers',
        city: 'Dahab',
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(session.dispose);
    final locations = _SlowLocations();
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          locationServiceProvider.overrideWithValue(locations),
        ],
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    await tester.tap(find.text(l.diveCenters_action_lookupFromAddress));
    await tester.pump();
    expect(session.isSettled, isFalse);

    locations.answer.complete();
    await tester.pumpAndSettle();
    expect(session.isSettled, isTrue);
    expect(session.valueOf(diveCenterCoordinatesField), (
      latitude: 1.0,
      longitude: 2.0,
    ));
  });

  testWidgets('a lookup that throws says it found nothing', (tester) async {
    tester.view.physicalSize = const Size(700, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditSession(
      DiveCenter(
        id: 'dc1',
        name: 'Reef Divers',
        city: 'Dahab',
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
    );
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          locationServiceProvider.overrideWithValue(_ThrowingLocations()),
        ],
        child: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterMapCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l = AppLocalizationsEn();
    await tester.tap(find.text(l.diveCenters_action_lookupFromAddress));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(l.diveCenters_error_geocodeFailed), findsOneWidget);
  });

  group('Use my location', () {
    Future<EditSession<DiveCenter>> pumpWith(
      WidgetTester tester,
      LocationService locations,
    ) async {
      tester.view.physicalSize = const Size(700, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = EditSession(centre());
      addTearDown(session.dispose);
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...overrides,
            locationServiceProvider.overrideWithValue(locations),
          ],
          child: Scaffold(
            body: SingleChildScrollView(
              child: DiveCenterMapCardEditor(session: session),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return session;
    }

    final l = AppLocalizationsEn();

    testWidgets('sets the coordinates where the diver is', (tester) async {
      final session = await pumpWith(
        tester,
        _HereLocations(const LocationResult(latitude: 28.5, longitude: 34.5)),
      );

      await tester.tap(find.text(l.diveCenters_action_useMyLocation));
      await tester.pumpAndSettle();

      expect(session.valueOf(diveCenterCoordinatesField), (
        latitude: 28.5,
        longitude: 34.5,
      ));
    });

    testWidgets('no position says so and sets nothing', (tester) async {
      final session = await pumpWith(tester, _HereLocations(null));

      await tester.tap(find.text(l.diveCenters_action_useMyLocation));
      await tester.pumpAndSettle();

      expect(session.isDirty, isFalse);
      expect(
        find.text(l.diveCenters_error_locationUnavailable),
        findsOneWidget,
      );
    });

    testWidgets('a position that throws says so as one not found', (
      tester,
    ) async {
      final session = await pumpWith(tester, _HereLocations(null, fail: true));

      await tester.tap(find.text(l.diveCenters_action_useMyLocation));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(session.isDirty, isFalse);
      expect(
        find.text(l.diveCenters_error_locationUnavailable),
        findsOneWidget,
      );
    });
  });
}

class _HereLocations extends Fake implements LocationService {
  _HereLocations(this.here, {this.fail = false});

  final LocationResult? here;
  final bool fail;

  @override
  Future<LocationResult?> getCurrentLocation({
    bool includeGeocoding = true,
    Duration timeout = const Duration(seconds: 15),
    String languageCode = LocationService.defaultLanguageCode,
  }) async {
    if (fail) throw StateError('no fix');
    return here;
  }
}

class _ThrowingLocations extends Fake implements LocationService {
  @override
  Future<LocationResult?> forwardGeocode(String address) async =>
      throw StateError('offline');
}

class _SlowLocations extends Fake implements LocationService {
  final answer = Completer<void>();

  @override
  Future<LocationResult?> forwardGeocode(String address) async {
    await answer.future;
    return const LocationResult(latitude: 1, longitude: 2);
  }
}
