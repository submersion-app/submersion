import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_card_ids.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_contact_card_editor.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_cards.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// The WhatsApp number in the dive center Contact card (issue #5660).
void main() {
  DiveCenter center({String? phone, String? whatsapp}) => DiveCenter(
    id: 'dc1',
    name: 'Reef Divers',
    phone: phone,
    whatsapp: whatsapp,
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );

  const whatsapp = ValueKey('dive-center-edit-whatsapp');
  const phone = ValueKey('dive-center-edit-phone');
  const sameAsPhone = ValueKey('dive-center-whatsapp-same-as-phone');

  Future<EditSession<DiveCenter>> pump(
    WidgetTester tester,
    DiveCenter center, {
    String locale = 'en',
    Size size = const Size(700, 1200),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final session = EditSession(center);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      testApp(
        locale: Locale(locale),
        overrides: await getBaseOverrides(),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: DiveCenterContactCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('typing sets the number', (tester) async {
    final session = await pump(tester, center());
    await tester.enterText(find.byKey(whatsapp), '+62 812 3456 7890');
    expect(session.working.whatsapp, '+62 812 3456 7890');
    expect(session.working.phone, isNull);
  });

  testWidgets('numbers read left to right in Hebrew', (tester) async {
    await pump(
      tester,
      center(phone: '+62 361 555 0188', whatsapp: '+62 812 3456 7890'),
      locale: 'he',
    );
    for (final field in [phone, whatsapp]) {
      final text = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(field),
          matching: find.byType(EditableText),
        ),
      );
      expect(text.textDirection, TextDirection.ltr);
      // Still on the side the page starts from.
      expect(text.textAlign, TextAlign.right);
    }
  });

  for (final locale in ['he', 'ar']) {
    testWidgets('the texts around the numbers start on the right in $locale', (
      tester,
    ) async {
      await pump(tester, center(), locale: locale);
      final l10n = lookupAppLocalizations(Locale(locale));
      // Shown while the field is empty and focused.
      await tester.tap(find.byKey(phone));
      await tester.pumpAndSettle();
      for (final (field, text) in [
        (phone, l10n.diveCenters_hint_phone),
        (whatsapp, l10n.diveCenters_whatsapp_hint),
      ]) {
        final shown = find.descendant(
          of: find.byKey(field),
          matching: find.text(text),
        );
        final line = tester.renderObject<RenderParagraph>(
          find.descendant(of: shown, matching: find.byType(RichText)),
        );
        final boxes = line.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        );
        final right = boxes.map((b) => b.right).reduce(math.max);
        final edge = line.localToGlobal(Offset(right, 0)).dx;
        final middle = tester.getCenter(find.byKey(field)).dx;
        expect(edge, greaterThan(middle), reason: text);
      }
    });
  }

  testWidgets('Same as phone copies the phone number, once', (tester) async {
    final session = await pump(tester, center(phone: '+62 361 555 0188'));
    await tester.tap(find.byKey(sameAsPhone));
    await tester.pumpAndSettle();
    expect(session.working.whatsapp, '+62 361 555 0188');
    expect(session.working.phone, '+62 361 555 0188');
    expect(find.text('+62 361 555 0188'), findsNWidgets(2));
    expect(find.byKey(sameAsPhone), findsNothing);
  });

  testWidgets('Same as phone needs a phone number and no WhatsApp one', (
    tester,
  ) async {
    await pump(tester, center());
    expect(find.byKey(sameAsPhone), findsNothing);
    await tester.enterText(find.byKey(phone), '+62 361');
    await tester.pump();
    expect(find.byKey(sameAsPhone), findsOneWidget);
    await tester.enterText(find.byKey(whatsapp), '+62 812');
    await tester.pump();
    expect(find.byKey(sameAsPhone), findsNothing);
  });

  test('a number without a country code does not block the save', () {
    final session = EditSession(center())
      ..set(diveCenterWhatsappField, '0812 3456');
    addTearDown(session.dispose);
    expect(
      diveCenterEditCards[DiveCenterCardId.contact]!.isValid!(session),
      isTrue,
    );
  });

  test('a WhatsApp number alone fills the Contact card', () {
    final card = diveCenterEditCards[DiveCenterCardId.contact]!;
    expect(card.isEmpty(center()), isTrue);
    expect(card.isEmpty(center(whatsapp: '+62 812')), isFalse);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits a phone at twice the text size in $locale', (
      tester,
    ) async {
      final session = await pump(
        tester,
        center(phone: '+62 361 555 0188'),
        locale: locale.languageCode,
        size: const Size(320, 2400),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      // The button takes no room from the number.
      Size typing(Key field) => tester.getSize(
        find.descendant(
          of: find.byKey(field),
          matching: find.byType(EditableText),
        ),
      );
      expect(typing(whatsapp).width, typing(phone).width);
      final button = tester.getRect(find.byKey(sameAsPhone));
      expect(button.overlaps(tester.getRect(find.byKey(whatsapp))), isFalse);
      await tester.tap(find.byKey(sameAsPhone));
      expect(session.working.whatsapp, '+62 361 555 0188');
    });
  }
}
