import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/utils/bidi_isolate.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_sites/presentation/helpers/site_link_launcher.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_database.dart';
import 'dive_center_detail_page_unlock_harness.dart';

/// The WhatsApp number on the dive center page (issue #5660).
void main() {
  final l = AppLocalizationsEn();

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  final tile = find.ancestor(
    of: find.byIcon(MdiIcons.whatsapp),
    matching: find.byType(InkWell),
  );

  Future<List<Uri>> pump(
    WidgetTester tester, {
    String? phone,
    String? whatsapp,
    bool opens = true,
    Locale locale = const Locale('en'),
  }) async {
    final opened = <Uri>[];
    await pumpDiveCenterPage(
      tester,
      center: DiveCenter(
        id: 'dc1',
        diverId: 'd1',
        name: 'Reef Divers',
        phone: phone,
        whatsapp: whatsapp,
        createdAt: DateTime(2020),
        updatedAt: DateTime(2020),
      ),
      locale: locale,
      extraOverrides: [
        siteLinkLauncherProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return opens;
        }),
      ],
    );
    return opened;
  }

  testWidgets('a center without a number has no WhatsApp tile', (tester) async {
    await pump(tester, phone: '+62 361 555 0188');
    expect(find.text('+62 361 555 0188'), findsOneWidget);
    expect(tile, findsNothing);
  });

  testWidgets('a WhatsApp number alone shows Contact, and a tap opens its '
      'chat', (tester) async {
    final opened = await pump(tester, whatsapp: '+62 812-3456-7890');
    expect(find.text(l.diveCenters_section_contact), findsOneWidget);
    expect(find.text('+62 812-3456-7890'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://wa.me/6281234567890')]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a number without its country code opens nothing and says why', (
    tester,
  ) async {
    final opened = await pump(tester, whatsapp: '0812 3456 7890');
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text(l.diveCenters_whatsapp_needsCountryCode), findsOneWidget);
  });

  testWidgets('says so when nothing opens the chat', (tester) async {
    final opened = await pump(
      tester,
      whatsapp: '+62 812 3456 7890',
      opens: false,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    expect(find.text(l.diveSites_contact_linkFailed), findsOneWidget);
  });

  testWidgets('a long press copies the number', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final opened = await pump(tester, whatsapp: '+62 812');
    await tester.longPress(tile);
    await tester.pumpAndSettle();
    expect(copied, ['+62 812']);
    expect(opened, isEmpty);
  });

  testWidgets('the numbers read left to right in Hebrew', (tester) async {
    await pump(
      tester,
      phone: '+62 361 555 0188',
      whatsapp: '+62 812 3456 7890',
      locale: const Locale('he'),
    );
    for (final number in ['+62 361 555 0188', '+62 812 3456 7890']) {
      final shown = isolateForDirection(number, TextDirection.rtl);
      expect(find.text(shown), findsOneWidget);
    }
  });

  testWidgets('the phone tile does not open WhatsApp', (tester) async {
    final opened = await pump(
      tester,
      phone: '+62 361 555 0188',
      whatsapp: '+62 812 3456 7890',
    );
    await tester.tap(find.text('+62 361 555 0188'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
  });
}
