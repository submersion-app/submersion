import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/dashboard/presentation/panels/passport_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_row.dart';

import 'panel_harness.dart';

Certification _cert(
  String id, {
  String level = 'openWater',
  String name = '',
  String? number,
  DateTime? issued,
  DateTime? expires,
  bool shown = true,
}) => Certification(
  id: id,
  name: name,
  agency: 'padi',
  level: level,
  cardNumber: number,
  issueDate: issued,
  expiryDate: expires,
  showInPassport: shown,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

/// The panel as Home lays it out: in a scroll view, in a row with no cap.
Future<PanelNav> _pump(
  WidgetTester tester,
  List<Certification> cards, {
  double width = 400,
  double height = 700,
  double textScale = 1,
}) => pumpPanel(
  tester,
  const SingleChildScrollView(
    child: HomePanelRow(
      flexes: [12],
      gap: 0,
      maxHeight: double.infinity,
      children: [PassportPanel()],
    ),
  ),
  width: width,
  height: height,
  textScale: textScale,
  locale: const Locale('en'),
  overrides: [certificationMetadataProvider.overrideWith((ref) async => cards)],
);

void main() {
  testWidgets('a card shows its logo, title, agency, number and issue date', (
    tester,
  ) async {
    await _pump(tester, [
      _cert('ow', number: '12345', issued: DateTime(2015, 6, 1)),
    ]);
    expect(find.byType(AgencyLogoTile), findsOneWidget);
    expect(find.text('Open Water'), findsOneWidget);
    expect(find.text('PADI'), findsOneWidget);
    expect(find.textContaining('12345'), findsOneWidget);
    expect(find.textContaining('2015'), findsOneWidget);
    expect(find.byIcon(Icons.event_busy), findsNothing);
    expect(find.byIcon(Icons.schedule), findsNothing);
  });

  testWidgets('a card for several agencies shows each number', (tester) async {
    await _pump(tester, [
      _cert('dual', number: 'V-1').copyWith(
        agency: 'vdst',
        additionalCredentials: const [CertificationCredential(agency: 'cmas')],
        credentialCardNumbers: const {'cmas': 'C-2'},
      ),
    ]);
    expect(find.text('VDST No. V-1 · CMAS No. C-2'), findsOneWidget);
  });

  testWidgets('a number held only for a further agency is shown', (
    tester,
  ) async {
    await _pump(tester, [
      _cert('dual').copyWith(
        agency: 'vdst',
        additionalCredentials: const [CertificationCredential(agency: 'cmas')],
        credentialCardNumbers: const {'cmas': 'C-2'},
      ),
    ]);
    expect(find.text('CMAS No. C-2'), findsOneWidget);
  });

  testWidgets('certifications and specialties are listed apart', (
    tester,
  ) async {
    await _pump(tester, [_cert('n', level: 'nitrox'), _cert('ow')]);
    expect(find.text('Certifications'), findsOneWidget);
    expect(find.text('Specialties'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('ow'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('n'))).dy),
    );
  });

  testWidgets('a card switched off for the passport is left out', (
    tester,
  ) async {
    await _pump(tester, [
      _cert('ow'),
      _cert('n', level: 'nitrox', shown: false),
    ]);
    expect(find.byType(AgencyLogoTile), findsOneWidget);
    expect(find.text('Specialties'), findsNothing);
  });

  testWidgets('without a card to show it builds nothing', (tester) async {
    await _pump(tester, [_cert('ow', shown: false)]);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('only a passed or near expiry is marked', (tester) async {
    final now = DateTime.now();
    await _pump(tester, [
      _cert('a', expires: now.subtract(const Duration(days: 5))),
      _cert('b', level: 'rescue', expires: now.add(const Duration(days: 30))),
      _cert('c', level: 'nitrox', expires: now.add(const Duration(days: 400))),
    ]);
    expect(find.textContaining('Expired on'), findsOneWidget);
    expect(find.byIcon(Icons.event_busy), findsOneWidget);
    expect(find.textContaining('Expires on'), findsOneWidget);
    expect(find.byIcon(Icons.schedule), findsOneWidget);
  });

  testWidgets('a card opens its own page', (tester) async {
    final nav = await _pump(tester, [_cert('ow'), _cert('n', level: 'nitrox')]);
    await tester.tap(find.byKey(const ValueKey('n')));
    await tester.pumpAndSettle();
    expect(nav.location, '/certifications/n');
  });

  testWidgets('the title opens the passport', (tester) async {
    final nav = await _pump(tester, [_cert('ow')]);
    await tester.tap(find.text('Diver passport'));
    await tester.pumpAndSettle();
    expect(nav.location, '/settings/diver-profile/passport');
  });

  testWidgets('it grows to show every card, in columns when wide', (
    tester,
  ) async {
    final cards = [
      for (var i = 0; i < 30; i++)
        _cert('$i', level: 'nitrox', name: 'Specialty $i'),
    ];
    await _pump(tester, cards);
    final narrow = tester.getSize(find.byType(PassportPanel)).height;
    expect(narrow, greaterThan(30 * 40));
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('0'))).dy,
      lessThan(tester.getBottomLeft(find.byType(PassportPanel)).dy),
    );
    for (var i = 0; i < 30; i++) {
      expect(
        tester.getBottomLeft(find.byKey(ValueKey('$i'))).dy,
        lessThanOrEqualTo(tester.getBottomLeft(find.byType(PassportPanel)).dy),
      );
    }
    await _pump(tester, cards, width: 1280);
    expect(
      tester.getSize(find.byType(PassportPanel)).height,
      lessThan(narrow / 2),
    );
  });

  testWidgets('long names at large text wrap without overflowing', (
    tester,
  ) async {
    await _pump(
      tester,
      [
        _cert(
          'long',
          name: 'Advanced Mixed Gas Closed Circuit Rebreather Cave Diver',
          number: 'ABCDEFGHIJ-1234567890-KLMNOP',
          issued: DateTime(2020, 5, 5),
          expires: DateTime(2021, 5, 5),
        ),
      ],
      width: 320,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
