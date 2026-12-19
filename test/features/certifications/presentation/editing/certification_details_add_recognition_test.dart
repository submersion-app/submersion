import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_card_editors.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// "Add recognition" on a VDST grade presets the CMAS brevet the grade
/// includes, while the card has no CMAS row (issue #5735).
void main() {
  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<EditSession<Certification>> pumpEditor(
    WidgetTester tester,
    List<CertificationCredential> credentials,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final first = credentials.first;
    final session = EditSession(
      Certification.empty().copyWith(
        agency: first.agency,
        level: first.level,
        additionalCredentials: credentials.skip(1).toList(),
      ),
    );
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Scaffold(
          body: SingleChildScrollView(
            child: CertificationDetailsCardEditor(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Future<void> tapAdd(WidgetTester tester) async {
    final add = find.byKey(const ValueKey('cert-edit-add-recognition'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  List<CertificationCredential> rows(EditSession<Certification> session) =>
      session.valueOf(certificationCredentialsField);

  testWidgets('a VDST grade gets the CMAS brevet it includes as the new row', (
    tester,
  ) async {
    final session = await pumpEditor(tester, const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa1'),
    ]);

    await tapAdd(tester);

    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa1'),
      CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
    ]);
  });

  testWidgets('a card that already has a CMAS row gets a blank row', (
    tester,
  ) async {
    final session = await pumpEditor(tester, const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa1'),
      CertificationCredential(agency: 'cmas', level: 'nitrox'),
    ]);

    await tapAdd(tester);

    expect(rows(session).last, const CertificationCredential(agency: 'vdst'));
  });

  testWidgets('a level with no CMAS equivalent gets a blank row', (
    tester,
  ) async {
    final session = await pumpEditor(tester, const [
      CertificationCredential(agency: 'vdst', level: 'vdstBasic'),
    ]);

    await tapAdd(tester);

    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstBasic'),
      CertificationCredential(agency: 'vdst'),
    ]);
  });
}
