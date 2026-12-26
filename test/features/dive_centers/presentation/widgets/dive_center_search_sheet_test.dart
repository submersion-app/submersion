import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';
import 'package:submersion/features/dive_centers/presentation/providers/osm_place_search_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_search_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/recording_url_launcher.dart';
import '../../../../helpers/test_app.dart';
import '../../support/fake_osm_place_search.dart';

const _shop = OsmPlace(
  name: 'Pro Dive Cairns',
  isDiveBusiness: true,
  street: 'Shields Street',
  city: 'Cairns City',
  country: 'Australia',
  phone: '+61 7 4031 5255',
  whatsapp: '+61 400 000 000',
  website: 'https://prodive.example',
  openingHours: 'Mo-Su 08:00-17:00',
);
const _hotel = OsmPlace(
  name: 'Pro Dive Hotel',
  isDiveBusiness: false,
  city: 'Cairns',
);

/// The sheet of places found for a dive center (issue #4663).
void main() {
  final l = AppLocalizationsEn();
  late FakeOsmPlaceSearch search;
  OsmPlace? picked;
  var closed = false;

  setUp(() {
    search = FakeOsmPlaceSearch();
    picked = null;
    closed = false;
  });

  final field = find.byKey(const ValueKey('dive-center-search-field'));
  final submit = find.byKey(const ValueKey('dive-center-search-submit'));
  final retry = find.byKey(const ValueKey('dive-center-search-retry'));

  String boxText(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!.text;

  Future<void> open(
    WidgetTester tester, {
    String? city,
    String? country,
    Size size = const Size(700, 1000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          osmPlaceSearchServiceProvider.overrideWithValue(search),
          placeNameLanguageProvider.overrideWithValue('de'),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showDiveCenterSearchSheet(
                context,
                name: 'Pro Dive',
                city: city,
                country: country,
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    // The spinner never settles, so the sheet's entrance is stepped through.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> answer(
    WidgetTester tester,
    int index,
    OsmPlaceSearch result,
  ) async {
    search.asked[index].answer.complete(result);
    await tester.pumpAndSettle();
  }

  Future<void> found(
    WidgetTester tester,
    List<OsmPlace> places, {
    int index = 0,
  }) => answer(
    tester,
    index,
    OsmPlacesFound(query: search.asked[index].query, places: places),
  );

  testWidgets('opens searching for the name, city and country', (tester) async {
    await open(tester, city: 'Cairns', country: 'Australia');

    expect(search.asked.single.query, 'Pro Dive, Cairns, Australia');
    expect(search.asked.single.fallbackQuery, 'Pro Dive');
    expect(search.asked.single.languageCode, 'de');
    expect(boxText(tester), 'Pro Dive, Cairns, Australia');
    expect(find.text(l.diveCenters_search_searching), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('with no city or country searches the name with no fallback', (
    tester,
  ) async {
    await open(tester, city: ' ');

    expect(search.asked.single.query, 'Pro Dive');
    expect(search.asked.single.fallbackQuery, isNull);
  });

  testWidgets('shows each match under its heading with what it has', (
    tester,
  ) async {
    await open(tester);
    await found(tester, [_shop, _hotel]);

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final order = [
      top(l.diveCenters_search_diveBusinesses),
      top('Pro Dive Cairns'),
      top('Shields Street, Cairns City, Australia'),
      top('Phone · WhatsApp · Website · Opening hours'),
      top(l.diveCenters_search_otherPlaces),
      top('Pro Dive Hotel'),
      top('Cairns'),
    ];
    expect(order, [...order]..sort());
    expect(find.text(l.diveCenters_search_searching), findsNothing);
  });

  testWidgets('a heading with no rows is not shown', (tester) async {
    await open(tester);
    await found(tester, [_hotel]);

    expect(find.text(l.diveCenters_search_diveBusinesses), findsNothing);
    expect(find.text(l.diveCenters_search_otherPlaces), findsOneWidget);
  });

  testWidgets('after a fallback the box shows the name alone', (tester) async {
    await open(tester, city: 'Cairns');
    await answer(
      tester,
      0,
      const OsmPlacesFound(query: 'Pro Dive', places: [_shop]),
    );

    expect(boxText(tester), 'Pro Dive');
  });

  testWidgets('a fallback leaves alone what was typed meanwhile', (
    tester,
  ) async {
    await open(tester, city: 'Cairns');
    await tester.enterText(field, 'Reef Teach');
    await answer(
      tester,
      0,
      const OsmPlacesFound(query: 'Pro Dive', places: [_shop]),
    );

    expect(boxText(tester), 'Reef Teach');
  });

  testWidgets('typing does not search; Enter and the button do', (
    tester,
  ) async {
    await open(tester);
    await found(tester, []);

    await tester.enterText(field, 'Reef Teach');
    await tester.pumpAndSettle();
    expect(search.asked, hasLength(1));

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(search.asked, hasLength(2));
    expect(search.asked.last.query, 'Reef Teach');
    expect(search.asked.last.fallbackQuery, isNull);
    await found(tester, [], index: 1);

    await tester.enterText(field, ' Tusa ');
    await tester.tap(submit);
    await tester.pump();
    expect(search.asked.last.query, 'Tusa');
    expect(search.asked, hasLength(3));
  });

  testWidgets('a blank box, and a search already running, ask nothing', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(submit);
    await tester.pump();
    expect(search.asked, hasLength(1));

    await found(tester, []);
    await tester.enterText(field, '  ');
    await tester.tap(submit);
    await tester.pump();
    expect(search.asked, hasLength(1));
  });

  testWidgets('no matches says so and what to try', (tester) async {
    await open(tester);
    await found(tester, []);

    expect(find.text(l.diveCenters_search_noMatches), findsOneWidget);
    expect(find.text(l.diveCenters_search_noMatchesHint), findsOneWidget);
    expect(find.text(l.diveCenters_search_failed), findsNothing);
  });

  testWidgets('a failure says so and Try again repeats the search', (
    tester,
  ) async {
    await open(tester, city: 'Cairns');
    await answer(tester, 0, const OsmPlaceSearchFailed());

    expect(find.text(l.diveCenters_search_failed), findsOneWidget);
    expect(find.text(l.diveCenters_search_noMatches), findsNothing);

    await tester.tap(retry);
    await tester.pump();
    expect(search.asked, hasLength(2));
    expect(search.asked.last.query, 'Pro Dive, Cairns');
    expect(search.asked.last.fallbackQuery, 'Pro Dive');
  });

  testWidgets('Try again searches for what the box says by then', (
    tester,
  ) async {
    await open(tester);
    await answer(tester, 0, const OsmPlaceSearchFailed());

    await tester.enterText(field, 'Reef Teach');
    await tester.tap(retry);
    await tester.pump();
    expect(search.asked.last.query, 'Reef Teach');
    await answer(tester, 1, const OsmPlaceSearchFailed());

    // Nothing to search for: the last search again.
    await tester.enterText(field, ' ');
    await tester.tap(retry);
    await tester.pump();
    expect(search.asked, hasLength(3));
    expect(search.asked.last.query, 'Reef Teach');
  });

  testWidgets('only the newest search shows', (tester) async {
    await open(tester);
    await tester.enterText(field, 'Hotel');
    await tester.tap(submit);
    await tester.pump();

    await found(tester, [_hotel], index: 1);
    await found(tester, [_shop]);

    expect(find.text('Pro Dive Hotel'), findsOneWidget);
    expect(find.text('Pro Dive Cairns'), findsNothing);
  });

  testWidgets('closing while searching is quiet', (tester) async {
    await open(tester);
    Navigator.of(tester.element(field)).pop();
    await tester.pumpAndSettle();
    await found(tester, [_shop]);

    expect(tester.takeException(), isNull);
    expect(closed, isTrue);
    expect(picked, isNull);
  });

  testWidgets('picking a match returns it', (tester) async {
    await open(tester);
    await found(tester, [_shop, _hotel]);
    await tester.tap(find.text('Pro Dive Hotel'));
    await tester.pumpAndSettle();

    expect(picked, _hotel);
    expect(field, findsNothing);
  });

  testWidgets('the credit opens the copyright page', (tester) async {
    final launcher = useRecordingUrlLauncher();
    await open(tester);
    await found(tester, []);
    await tester.tap(find.text('© OpenStreetMap contributors'));
    await tester.pump();

    expect(launcher.launched, ['https://www.openstreetmap.org/copyright']);
  });

  testWidgets('its end stays clear of the navigation bar', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    await open(tester);
    await found(tester, [_shop]);

    final credit = find.widgetWithText(
      TextButton,
      '© OpenStreetMap contributors',
    );
    expect(tester.getBottomLeft(credit).dy, lessThanOrEqualTo(1000 - 48));
  });

  testWidgets('twenty long results fit a phone', (tester) async {
    await open(tester, size: const Size(360, 640), textScale: 1.3);
    await found(tester, [
      for (var i = 0; i < 20; i++)
        OsmPlace(
          name: 'International Technical and Recreational Diving Academy $i',
          isDiveBusiness: i < 10,
          street: 'Boulevard de la Plage de la Republique 1234',
          city: 'Saint-Remy-en-Bouzemont-Saint-Genest-et-Isson',
          stateProvince: "Provence-Alpes-Cote d'Azur",
          country: 'France',
          phone: '1',
          email: 'a@b.example',
          website: 'c.example',
          openingHours: '24/7',
        ),
    ]);
    expect(tester.takeException(), isNull);

    final last = find.textContaining('Academy 19');
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(picked?.name, endsWith('Academy 19'));
  });
}
