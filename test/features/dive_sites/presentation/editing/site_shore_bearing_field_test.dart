import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_access_card_editors.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'site_editor_harness.dart';

/// The bearing to shore on the Access card (issue #5686).
void main() {
  final l = AppLocalizationsEn();
  const site = DiveSite(id: 's1', name: 'Octopus Hole');

  Future<SiteEditorHarness> pump(WidgetTester tester, {DiveSite s = site}) =>
      pumpSiteEditor(
        tester,
        s,
        (session) => SiteAccessCardEditor(session: session),
      );

  final field = find.descendant(
    of: find.byKey(const ValueKey('site_access_edit_shoreBearing')),
    matching: find.byType(EditableText),
  );

  /// The row shows its value until it is tapped, then a text field.
  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text(l.diveSites_edit_access_shoreBearing_label));
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await open(tester);
    await tester.enterText(field, text);
    await tester.pump();
  }

  test('the field writes a bearing, north for 360, and none for null', () {
    const withBearing = DiveSite(id: 's1', name: 's', shoreBearingDeg: 90);
    expect(siteShoreBearingField.read(withBearing), 90);
    expect(siteShoreBearingField.write(site, 275).shoreBearingDeg, 275);
    expect(siteShoreBearingField.write(site, 360).shoreBearingDeg, 0);
    expect(
      siteShoreBearingField.write(withBearing, null).shoreBearingDeg,
      isNull,
    );
  });

  testWidgets('a typed bearing writes through', (tester) async {
    final h = await pump(tester);

    await type(tester, '275');

    expect(h.session.valueOf(siteShoreBearingField), 275);
    expect(siteShoreBearingIsValid(h.session), isTrue);
    expect(
      find.text(l.diveSites_edit_access_shoreBearing_validation),
      findsNothing,
    );
  });

  testWidgets('360 is north, stored as 0', (tester) async {
    final h = await pump(tester);

    await type(tester, '360');

    // Accepted as typed, and written to the site as north.
    final typed = h.session.valueOf(siteShoreBearingField);
    expect(typed, 360);
    expect(siteShoreBearingIsValid(h.session), isTrue);
    expect(siteShoreBearingField.write(site, typed).shoreBearingDeg, 0);
  });

  testWidgets('0 is a bearing, not an empty field', (tester) async {
    final h = await pump(tester);

    await type(tester, '0');

    expect(h.session.valueOf(siteShoreBearingField), 0);
  });

  testWidgets('clearing the field clears the bearing', (tester) async {
    final h = await pump(
      tester,
      s: const DiveSite(id: 's1', name: 'Octopus Hole', shoreBearingDeg: 275),
    );
    await open(tester);
    expect(tester.widget<EditableText>(field).controller.text, '275');

    await type(tester, '');

    expect(h.session.valueOf(siteShoreBearingField), isNull);
    expect(siteShoreBearingIsValid(h.session), isTrue);
  });

  testWidgets('a bearing past 360 is refused, with the reason', (tester) async {
    final h = await pump(tester);

    await type(tester, '361');

    expect(siteShoreBearingIsValid(h.session), isFalse);
    expect(
      find.text(l.diveSites_edit_access_shoreBearing_validation),
      findsOneWidget,
    );
  });

  testWidgets('says the bearing is magnetic', (tester) async {
    await pump(tester);

    expect(find.text(l.diveSites_edit_access_shoreBearing_label), findsOne);
    expect(find.text(l.diveSites_edit_access_shoreBearing_helper), findsOne);
  });

  testWidgets('takes whole numbers on a number keyboard', (tester) async {
    await pump(tester);
    await open(tester);

    expect(
      tester.widget<EditableText>(field).keyboardType,
      const TextInputType.numberWithOptions(),
    );
  });
}
