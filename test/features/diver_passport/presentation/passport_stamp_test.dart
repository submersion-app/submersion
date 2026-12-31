import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_stamp.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_stamp_border.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

Certification _cert(String agency) => Certification(
  id: 'c',
  name: '',
  agency: agency,
  level: 'openWater',
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

Certification _dual({String? number, Map<String, String> others = const {}}) =>
    _cert('vdst').copyWith(
      cardNumber: number,
      additionalCredentials: const [CertificationCredential(agency: 'cmas')],
      credentialCardNumbers: others,
    );

Future<void> _pump(WidgetTester tester, String agency, {Certification? card}) =>
    tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: Center(
          child: SizedBox(
            width: 150,
            child: PassportStamp(
              certification: card ?? _cert(agency),
              catalog: CertificationCatalog.builtInOnly,
              index: 0,
              onTap: () {},
            ),
          ),
        ),
      ),
    );

PassportStampShape _shapeOnScreen(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(find.byType(DecoratedBox))
    .map((box) => box.decoration)
    .whereType<ShapeDecoration>()
    .map((decoration) => decoration.shape)
    .whereType<PassportStampBorder>()
    .single
    .shape;

void main() {
  const shaped = {
    CertificationAgency.padi: PassportStampShape.seal,
    CertificationAgency.ssi: PassportStampShape.clipped,
    CertificationAgency.naui: PassportStampShape.scalloped,
    CertificationAgency.sdi: PassportStampShape.arch,
    CertificationAgency.tdi: PassportStampShape.octagon,
    CertificationAgency.cmas: PassportStampShape.shield,
    CertificationAgency.gue: PassportStampShape.block,
    CertificationAgency.raid: PassportStampShape.hexagon,
    CertificationAgency.bsac: PassportStampShape.ticket,
  };

  test('each listed agency has its own shape, the rest the standard', () {
    expect(shaped.values.toSet().length, shaped.length);
    for (final agency in CertificationAgency.values) {
      expect(
        PassportStampShape.forAgency(agency.name),
        shaped[agency] ?? PassportStampShape.standard,
        reason: agency.name,
      );
    }
    expect(
      PassportStampShape.forAgency('a-custom-agency-id'),
      PassportStampShape.standard,
    );
  });

  test('every shape draws a closed outline inside its box', () {
    const box = Rect.fromLTWH(0, 0, 150, 130);
    for (final shape in PassportStampShape.values) {
      final path = shape.outline(box);
      expect(path.contains(box.center), isTrue, reason: shape.name);
      // Measured along the line: getBounds would count curve control points.
      final allowed = box.inflate(0.5);
      for (final line in path.computeMetrics()) {
        expect(line.isClosed, isTrue, reason: shape.name);
        for (var d = 0.0; d < line.length; d += 2) {
          final point = line.getTangentForOffset(d)!.position;
          expect(allowed.contains(point), isTrue, reason: shape.name);
        }
      }
    }
  });

  testWidgets('the stamp takes its agency\'s shape and names it', (
    tester,
  ) async {
    await _pump(tester, 'cmas');
    expect(_shapeOnScreen(tester), PassportStampShape.shield);
    expect(find.text('CMAS'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('an unknown agency gets the standard stamp', (tester) async {
    await _pump(tester, 'other');
    expect(_shapeOnScreen(tester), PassportStampShape.standard);
  });

  testWidgets('a card for one agency shows its number plainly', (tester) async {
    await _pump(
      tester,
      'padi',
      card: _cert('padi').copyWith(cardNumber: ' 123 '),
    );
    expect(find.text('No. 123'), findsOneWidget);
  });

  testWidgets('each agency\'s number is shown beside its name', (tester) async {
    await _pump(
      tester,
      'vdst',
      card: _dual(number: 'V-1', others: const {'cmas': 'C-2', 'padi': 'P-3'}),
    );
    expect(find.text('VDST No. V-1'), findsOneWidget);
    expect(find.text('CMAS No. C-2'), findsOneWidget);
    expect(find.textContaining('P-3'), findsNothing);
  });

  testWidgets('a number held only for a further agency is shown', (
    tester,
  ) async {
    await _pump(tester, 'vdst', card: _dual(others: const {'cmas': 'C-2'}));
    expect(find.text('CMAS No. C-2'), findsOneWidget);
    expect(find.textContaining('No. '), findsOneWidget);
  });
}
