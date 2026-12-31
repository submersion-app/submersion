import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_header_card_editor.dart';
import 'package:submersion/features/dive_centers/presentation/providers/osm_place_search_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_logo_field.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/l10n/arb/app_localizations_fr.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../support/fake_osm_place_search.dart';

DiveCenter _center({Uint8List? logo, bool closed = false}) => DiveCenter(
  id: 'dc1',
  name: 'Reef Divers',
  logo: logo,
  isPermanentlyClosed: closed,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

/// Finds the same town centre for any address.
class _TownCentre extends Fake implements LocationService {
  @override
  Future<LocationResult?> forwardGeocode(String address) async =>
      const LocationResult(latitude: -16.9, longitude: 145.7);
}

/// The header editor of [center] in a sitting, in [locale].
Future<EditSession<DiveCenter>> _pumpEditor(
  WidgetTester tester,
  DiveCenter center, {
  Locale locale = const Locale('en'),
  FakeOsmPlaceSearch? search,
  LocationService? locations,
}) async {
  tester.view.physicalSize = const Size(700, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = EditSession(center);
  addTearDown(session.dispose);
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...overrides,
        if (search != null)
          osmPlaceSearchServiceProvider.overrideWithValue(search),
        if (locations != null)
          locationServiceProvider.overrideWithValue(locations),
      ],
      locale: locale,
      child: Scaffold(
        body: SingleChildScrollView(
          child: DiveCenterHeaderCardEditor(session: session),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

/// The dive centre header block's editor (issue #4527, phase 3).
void main() {
  final l = AppLocalizationsEn();
  final fr = AppLocalizationsFr();
  final logo = Uint8List.fromList(
    img.encodeJpg(img.Image(width: 4, height: 4), quality: 80),
  );

  testWidgets('the rating stars are named in the diver\'s language', (
    tester,
  ) async {
    await _pumpEditor(tester, _center(), locale: const Locale('de'));

    final de = AppLocalizationsDe();
    expect(find.byTooltip(de.diveSites_edit_rating_starTooltip(1)), findsOne);
    expect(find.byTooltip(de.diveSites_edit_rating_starTooltip(3)), findsOne);
    expect(find.byTooltip('3 stars'), findsNothing);
  });

  testWidgets('a stored logo shows in the editor', (tester) async {
    await _pumpEditor(tester, _center(logo: logo));

    final avatar = tester.widget<DiveCenterAvatar>(
      find.descendant(
        of: find.byType(DiveCenterLogoField),
        matching: find.byType(DiveCenterAvatar),
      ),
    );
    expect(avatar.logo, logo);
  });

  testWidgets('with no logo the editor shows the store icon', (tester) async {
    await _pumpEditor(tester, _center());

    expect(
      find.descendant(
        of: find.byType(DiveCenterLogoField),
        matching: find.byIcon(Icons.store),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Remove Photo clears the logo in the sitting, with no contacts '
      'offered', (tester) async {
    final session = await _pumpEditor(tester, _center(logo: logo));

    await tester.tap(find.bySemanticsLabel(l.diveCenters_field_logo));
    await tester.pumpAndSettle();
    // A shop is not in the address book.
    expect(find.text(l.profilePhoto_source_contacts), findsNothing);
    await tester.tap(find.text(l.profilePhoto_action_remove));
    await tester.pumpAndSettle();

    expect(session.valueOf(diveCenterLogoField), isNull);
    expect(session.changedCardIds, {'header'});
  });

  // Issue #5156: the address fields sat flush against each other, so each
  // outlined field's floating label ("Code postal") landed on the border of
  // the field above it.
  testWidgets('the address fields leave room for each floating label', (
    tester,
  ) async {
    await _pumpEditor(
      tester,
      _center().copyWith(
        street: '1 Quai',
        city: 'Marseille',
        stateProvince: 'PACA',
        postalCode: '13001',
        country: 'France',
      ),
      locale: const Locale('fr'),
    );

    final hint = tester.getRect(
      find.text(fr.diveCenters_hint_addressDescription),
    );
    final rects = [
      for (final label in [
        fr.diveCenters_field_street,
        fr.diveCenters_field_city,
        fr.diveCenters_field_stateProvince,
        fr.diveCenters_field_postalCode,
        fr.diveCenters_field_country,
      ])
        tester.getRect(
          find.ancestor(of: find.text(label), matching: find.byType(TextField)),
        ),
    ];

    expect(rects.first.top - hint.bottom, greaterThanOrEqualTo(Spacing.s8));
    for (var i = 1; i < rects.length; i++) {
      expect(
        rects[i].top - rects[i - 1].bottom,
        greaterThanOrEqualTo(Spacing.s16),
        reason: 'address field $i is too close to the one above it',
      );
    }
  });

  testWidgets('a closed centre opens with the switch on and its hint', (
    tester,
  ) async {
    await _pumpEditor(tester, _center(closed: true));

    final closed = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('dive-center-edit-closed')),
    );
    expect(closed.value, isTrue);
    expect(find.text(l.diveCenters_hint_permanentlyClosed), findsOneWidget);
  });

  group('Search for details', () {
    const place = OsmPlace(
      name: 'Reef Divers Cairns',
      isDiveBusiness: true,
      city: 'Cairns',
      country: 'Australia',
      latitude: -16.92,
      longitude: 145.77,
      phone: '123',
    );
    final button = find.byKey(const ValueKey('dive-center-edit-search'));
    final name = find.byKey(const ValueKey('dive-center-edit-name'));
    final city = find.byKey(const ValueKey('dive-center-edit-city'));

    String text(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).controller!.text;

    /// Opens the sheet, answers it with [found] and picks that.
    Future<void> pick(
      WidgetTester tester,
      FakeOsmPlaceSearch search,
      OsmPlace found,
    ) async {
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      search.asked.last.answer.complete(
        OsmPlacesFound(query: search.asked.last.query, places: [found]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(found.name));
      await tester.pumpAndSettle();
    }

    testWidgets('is off while the name is blank', (tester) async {
      await _pumpEditor(tester, _center(), search: FakeOsmPlaceSearch());
      bool enabled() => tester.widget<OutlinedButton>(button).enabled;
      expect(enabled(), isTrue);

      await tester.enterText(name, '  ');
      await tester.pump();
      expect(enabled(), isFalse);
    });

    testWidgets('searches what is typed, fills the fields and says how many', (
      tester,
    ) async {
      final search = FakeOsmPlaceSearch();
      final session = await _pumpEditor(
        tester,
        _center().copyWith(country: 'Australia'),
        search: search,
      );
      await tester.enterText(name, 'Reef');

      await pick(tester, search, place);

      expect(search.asked.single.query, 'Reef, Australia');
      // The keyboard would come back up over what was filled.
      expect(tester.testTextInput.isVisible, isFalse);
      expect(text(tester, city), 'Cairns');
      expect(text(tester, name), 'Reef');
      expect(session.working.phone, '123');
      expect(find.text(l.diveCenters_search_filled(3)), findsOneWidget);
    });

    testWidgets("the message's Undo empties them", (tester) async {
      final search = FakeOsmPlaceSearch();
      final session = await _pumpEditor(tester, _center(), search: search);
      await pick(tester, search, place);

      await tester.tap(find.text(l.diveCenters_search_undo));
      await tester.pumpAndSettle();

      expect(text(tester, city), isEmpty);
      expect(session.isDirty, isFalse);
    });

    testWidgets('a match with nothing new says so with no Undo', (
      tester,
    ) async {
      final search = FakeOsmPlaceSearch();
      await _pumpEditor(tester, _center(), search: search);
      await pick(
        tester,
        search,
        const OsmPlace(name: 'Bare', isDiveBusiness: true),
      );

      expect(find.text(l.diveCenters_search_nothingToFill), findsOneWidget);
      expect(find.text(l.diveCenters_search_undo), findsNothing);
    });

    testWidgets('closing the sheet without a pick says nothing', (
      tester,
    ) async {
      final search = FakeOsmPlaceSearch();
      final session = await _pumpEditor(tester, _center(), search: search);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(session.isDirty, isFalse);
    });

    testWidgets("the automatic lookup's coordinates give way to a match", (
      tester,
    ) async {
      final search = FakeOsmPlaceSearch();
      final session = await _pumpEditor(
        tester,
        _center(),
        search: search,
        locations: _TownCentre(),
      );
      await tester.enterText(city, 'Cairns');
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(session.valueOf(diveCenterCoordinatesField), (
        latitude: -16.9,
        longitude: 145.7,
      ));

      await pick(tester, search, place);

      expect(session.valueOf(diveCenterCoordinatesField), (
        latitude: -16.92,
        longitude: 145.77,
      ));
    });
  });
}
