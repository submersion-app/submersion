import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/ssi_site_fetch_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_ssi_fill_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../support/fake_ssi_site_fetch.dart';

const _link =
    'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845';
const _at = GeoPoint(-3.8481, -32.4408);
const _place = PlaceLookup(country: 'Brazil', countryCode: 'BR');

final _site = SsiDiveSite(
  id: '107845',
  name: 'Laje Dois Irmãos',
  location: _at,
  pageUrl: Uri.parse(_link),
);

/// The sheet that reads a dive site from SSI's locator (issue #5659).
void main() {
  final l = AppLocalizationsEn();
  late FakeSsiSiteFetch ssi;
  late FakePlaceLookup places;
  SiteSsiFillPick? picked;
  var closed = 0;

  setUp(() {
    ssi = FakeSsiSiteFetch();
    places = FakePlaceLookup(_place);
    picked = null;
    closed = 0;
  });

  final field = find.byKey(const ValueKey('site-ssi-fill-field'));
  final submit = find.byKey(const ValueKey('site-ssi-fill-submit'));
  final retry = find.byKey(const ValueKey('site-ssi-fill-retry'));

  TextField box(WidgetTester tester) => tester.widget<TextField>(field);
  ButtonStyleButton fill(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(submit);

  Future<void> open(
    WidgetTester tester, {
    bool lookUpPlace = true,
    Size size = const Size(700, 1000),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...overrides,
          ssiSiteFetchServiceProvider.overrideWithValue(ssi),
          locationServiceProvider.overrideWithValue(places),
          placeNameLanguageProvider.overrideWithValue('de'),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await showSiteSsiFillSheet(
                context,
                lookUpPlace: lookUpPlace,
              );
              closed++;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Types [text] and presses Fill. The progress line never settles, so the
  /// frames are stepped through.
  Future<void> ask(WidgetTester tester, String text) async {
    await tester.enterText(field, text);
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();
  }

  Future<void> answer(
    WidgetTester tester,
    SsiSiteFetch result, {
    int index = 0,
  }) async {
    ssi.asked[index].answer.complete(result);
    await tester.pumpAndSettle();
  }

  testWidgets('opens on an empty box with Fill waiting for it', (tester) async {
    await open(tester);

    expect(find.text(l.diveSites_ssiFill_title), findsOneWidget);
    expect(find.text(l.diveSites_ssiFill_hint), findsOneWidget);
    expect(box(tester).autofocus, isTrue);
    expect(fill(tester).onPressed, isNull);
    expect(ssi.asked, isEmpty);

    await tester.enterText(field, '   ');
    await tester.pump();
    expect(fill(tester).onPressed, isNull);
  });

  testWidgets('refuses what names no SSI site without asking SSI', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, 'hello');

    expect(find.text(l.diveSites_ssiFill_notALink), findsOneWidget);
    expect(ssi.asked, isEmpty);

    await tester.enterText(field, 'hello there');
    await tester.pump();
    expect(find.text(l.diveSites_ssiFill_notALink), findsNothing);
  });

  testWidgets('Enter on what names no site keeps the box ready to correct', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(field, 'hello');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    expect(find.text(l.diveSites_ssiFill_notALink), findsOneWidget);
    expect(box(tester).focusNode!.hasFocus, isTrue);
    expect(ssi.asked, isEmpty);
  });

  testWidgets('Enter on an empty box leaves it ready to paste into', (
    tester,
  ) async {
    await open(tester);
    await tester.showKeyboard(field);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    expect(box(tester).focusNode!.hasFocus, isTrue);
    expect(find.text(l.diveSites_ssiFill_notALink), findsNothing);
    expect(ssi.asked, isEmpty);
  });

  testWidgets('asks SSI for the site a link names, and waits', (tester) async {
    await open(tester);
    await ask(tester, _link);

    expect(ssi.asked.single.id, '107845');
    expect(find.text(l.diveSites_ssiFill_reading), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(box(tester).enabled, isFalse);
    expect(fill(tester).onPressed, isNull);
  });

  testWidgets('Enter does what Fill does', (tester) async {
    await open(tester);
    await tester.enterText(field, ' 107845 ');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pump();

    expect(ssi.asked.single.id, '107845');
  });

  testWidgets('says when SSI has no such site, and stays', (tester) async {
    await open(tester);
    await ask(tester, '999');
    await answer(tester, const SsiSiteNotFound());

    expect(find.text(l.diveSites_ssiFill_notFound), findsOneWidget);
    expect(retry, findsNothing);
    expect(closed, 0);
    expect(box(tester).enabled, isTrue);
  });

  // A desktop text field selects its text as it takes the focus back, which
  // changes the box without changing what it says.
  testWidgets('keeps saying so on a desktop, where the box selects its text', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, '999');
    await answer(tester, const SsiSiteNotFound());

    expect(find.text(l.diveSites_ssiFill_notFound), findsOneWidget);
    expect(box(tester).focusNode!.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('moving the caret does not take the message away', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, 'hello');
    expect(find.text(l.diveSites_ssiFill_notALink), findsOneWidget);

    box(tester).controller!.selection = const TextSelection.collapsed(
      offset: 2,
    );
    await tester.pump();

    expect(find.text(l.diveSites_ssiFill_notALink), findsOneWidget);
  });

  testWidgets('says when the page could not be read, with Try again', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, '107845');
    await answer(tester, const SsiSiteFetchFailed());

    expect(find.text(l.diveSites_ssiFill_failed), findsOneWidget);
    expect(find.text(l.diveSites_ssiFill_notFound), findsNothing);
    expect(closed, 0);

    await tester.enterText(field, '64407');
    await tester.pump();
    await tester.tap(retry);
    await tester.pump();

    expect([for (final a in ssi.asked) a.id], ['107845', '64407']);
    expect(find.text(l.diveSites_ssiFill_reading), findsOneWidget);
  });

  testWidgets('Try again on an emptied box reads the same site again', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, _link);
    await answer(tester, const SsiSiteFetchFailed());

    await tester.enterText(field, '');
    await tester.pump();
    // That the page could not be read is not about the text, and stays.
    expect(find.text(l.diveSites_ssiFill_failed), findsOneWidget);
    await tester.tap(retry);
    await tester.pump();

    expect([for (final a in ssi.asked) a.id], ['107845', '107845']);
    expect(find.text(l.diveSites_ssiFill_reading), findsOneWidget);
  });

  testWidgets('a site found closes the sheet with its place', (tester) async {
    await open(tester);
    await ask(tester, _link);
    await answer(tester, SsiSiteFound(_site));

    expect(closed, 1);
    expect(picked?.site, _site);
    expect(picked?.place, _place);
    expect(places.asked.single, (
      latitude: _at.latitude,
      longitude: _at.longitude,
      language: 'de',
    ));
    expect(find.text(l.diveSites_ssiFill_title), findsNothing);
  });

  testWidgets('asks for no place the site would not take', (tester) async {
    await open(tester, lookUpPlace: false);
    await ask(tester, _link);
    await answer(tester, SsiSiteFound(_site));

    expect(picked?.site, _site);
    expect(picked?.place, isNull);
    expect(places.asked, isEmpty);
  });

  testWidgets('asks for no place of a site with no position', (tester) async {
    final unplaced = SsiDiveSite(
      id: '107845',
      name: 'Laje',
      pageUrl: Uri.parse(_link),
    );
    await open(tester);
    await ask(tester, _link);
    await answer(tester, SsiSiteFound(unplaced));

    expect(picked?.site, unplaced);
    expect(places.asked, isEmpty);
  });

  testWidgets('a place lookup that breaks does not stop the fill', (
    tester,
  ) async {
    places = FakePlaceLookup();
    await open(tester);
    await ask(tester, _link);
    await answer(tester, SsiSiteFound(_site));

    expect(closed, 1);
    expect(picked?.site, _site);
    expect(picked?.place, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a place lookup that fails in a way no one planned for does '
      'not hold the site either', (tester) async {
    places = FakePlaceLookup(null, null, StateError('The lookup broke'));
    await open(tester);
    await ask(tester, _link);
    ssi.asked.single.answer.complete(SsiSiteFound(_site));
    // Stepped: a sheet left reading never settles.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(tester.takeException(), isNull);
    expect(closed, 1);
    expect(picked?.site, _site);
    expect(picked?.place, isNull);
  });

  testWidgets('a place lookup that takes too long does not hold the site', (
    tester,
  ) async {
    places = FakePlaceLookup(_place, Completer<void>());
    await open(tester);
    await ask(tester, _link);
    ssi.asked.single.answer.complete(SsiSiteFound(_site));
    await tester.pump();

    await tester.pump(const Duration(seconds: 7));
    expect(closed, 0);
    expect(find.text(l.diveSites_ssiFill_reading), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(closed, 1);
    expect(picked?.site, _site);
    expect(picked?.place, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a site read while the sheet is closing does not close the page',
    (tester) async {
      await open(tester, lookUpPlace: false);
      await ask(tester, _link);

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // On its way out, and still there to hear the answer.
      expect(find.text(l.diveSites_ssiFill_title), findsOneWidget);
      ssi.asked.single.answer.complete(SsiSiteFound(_site));
      await tester.pumpAndSettle();

      expect(find.text('open'), findsOneWidget);
      expect(closed, 1);
      expect(picked, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a site read while another page covers the sheet still '
      'reaches the diver', (tester) async {
    await open(tester, lookUpPlace: false);
    await ask(tester, _link);
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(SiteSsiFillSheet)),
        builder: (_) => const AlertDialog(content: Text('Something else')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Something else'), findsOneWidget);

    ssi.asked.single.answer.complete(SsiSiteFound(_site));
    // Stepped: a sheet left reading never settles.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    // The page over it is not the one closed, and the sheet is not left
    // reading under it for good.
    expect(find.text('Something else'), findsOneWidget);
    expect(find.byType(SiteSsiFillSheet), findsNothing);
    expect(closed, 1);
    expect(picked?.site, _site);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a read that throws is a read that failed', (tester) async {
    await open(tester);
    await ask(tester, _link);
    ssi.asked.single.answer.completeError(StateError('The reader broke'));
    await tester.pumpAndSettle();

    expect(find.text(l.diveSites_ssiFill_failed), findsOneWidget);
    expect(retry, findsOneWidget);
    expect(box(tester).enabled, isTrue);
    expect(closed, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an answer after the sheet was closed changes nothing', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, _link);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(closed, 1);
    expect(picked, isNull);

    await answer(tester, SsiSiteFound(_site));

    expect(closed, 1);
    expect(picked, isNull);
    expect(places.asked, isEmpty);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Fill sits beside the box where both fit', (tester) async {
    await open(tester, size: const Size(390, 800));

    expect(
      tester.getCenter(submit).dy,
      moreOrLessEquals(tester.getCenter(field).dy, epsilon: 1),
    );
    expect(
      tester.getTopLeft(submit).dx,
      greaterThan(tester.getTopRight(field).dx),
    );
  });

  testWidgets('leaves room for the link at the largest text, in German', (
    tester,
  ) async {
    await open(
      tester,
      size: const Size(320, 640),
      textScale: 3,
      locale: const Locale('de'),
    );
    await tester.enterText(field, _link);
    await tester.pump();

    expect(tester.takeException(), isNull);
    // Fill has gone under the box, which keeps the sheet's width.
    expect(
      tester.getTopLeft(submit).dy,
      greaterThan(tester.getBottomLeft(field).dy),
    );
    expect(tester.getSize(field).width, greaterThan(200));
    expect(tester.getSize(submit).width, lessThanOrEqualTo(288));
  });

  testWidgets('a long link fits a narrow phone at a large text size', (
    tester,
  ) async {
    await open(tester, size: const Size(320, 640), textScale: 2);
    await tester.enterText(field, '$_link?${'x' * 200}');
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();
    await answer(tester, const SsiSiteFetchFailed());

    expect(find.text(l.diveSites_ssiFill_failed), findsOneWidget);
    expect(retry, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
