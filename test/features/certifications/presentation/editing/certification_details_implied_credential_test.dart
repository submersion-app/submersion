import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/certification_agencies/presentation/widgets/certification_agency_dropdown.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_card_editors.dart';
import 'package:submersion/features/certifications/presentation/editing/certification_edit_fields.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_option.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The Details editor adds the CMAS recognition a VDST grade includes, on a
/// new certification only (issue #5735).
void main() {
  setUp(() async {
    await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  /// Pumps a Details editor over [session], or, with [editor] false, the
  /// page without it, as when the sitting closes the card.
  Future<void> pumpOn(
    WidgetTester tester,
    EditSession<Certification> session, {
    bool editor = true,
  }) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: Scaffold(
          body: SingleChildScrollView(
            child: editor
                ? CertificationDetailsCardEditor(session: session)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<EditSession<Certification>> pumpEditor(
    WidgetTester tester, {
    required bool isNew,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final session = EditSession(Certification.empty(), isNew: isNew);
    addTearDown(session.dispose);
    await pumpOn(tester, session);
    return session;
  }

  Future<void> selectVdst(WidgetTester tester) async {
    final dropdown = find.byType(CertificationAgencyDropdown).first;
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agency-picker-search')),
      'VDST',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agency-picker-row-vdst')));
    await tester.pumpAndSettle();
  }

  Future<void> selectLevel(WidgetTester tester, String label) async {
    final dropdown = find
        .byType(DropdownButtonFormField<CertificationOption>)
        .first;
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(label),
      100.0,
      scrollable: find.byType(Scrollable).last,
    );
    final item = find.text(label).last;
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  List<CertificationCredential> rows(EditSession<Certification> session) =>
      session.valueOf(certificationCredentialsField);

  testWidgets('a new VDST certification gets the CMAS recognition of its '
      'grade, kept in step with it', (tester) async {
    final session = await pumpEditor(tester, isNew: true);

    await selectVdst(tester);
    await selectLevel(tester, 'DTSA* / GDL* Sports Diver');
    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa1'),
      CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
    ]);

    await selectLevel(tester, 'DTSA** / GDL** Advanced Sports Diver');
    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa2'),
      CertificationCredential(agency: 'cmas', level: 'cmas2StarDiver'),
    ]);

    await selectLevel(tester, 'DTSA Basic / GDL Basic Diver');
    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstBasic'),
    ]);
  });

  testWidgets('the added recognition follows the grade after the card is '
      'closed and opened again', (tester) async {
    final session = await pumpEditor(tester, isNew: true);

    await selectVdst(tester);
    await selectLevel(tester, 'DTSA* / GDL* Sports Diver');
    expect(rows(session), hasLength(2));

    await pumpOn(tester, session, editor: false);
    await pumpOn(tester, session);

    await selectLevel(tester, 'DTSA** / GDL** Advanced Sports Diver');
    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa2'),
      CertificationCredential(agency: 'cmas', level: 'cmas2StarDiver'),
    ]);
  });

  testWidgets('the diver can remove the added recognition, and it stays '
      'removed', (tester) async {
    final session = await pumpEditor(tester, isNew: true);

    await selectVdst(tester);
    await selectLevel(tester, 'DTSA* / GDL* Sports Diver');
    expect(rows(session), hasLength(2));

    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(rows(session), hasLength(1));

    await selectLevel(tester, 'DTSA** / GDL** Advanced Sports Diver');
    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa2'),
    ]);
  });

  testWidgets('a stored certification is never given one', (tester) async {
    final session = await pumpEditor(tester, isNew: false);

    await selectVdst(tester);
    await selectLevel(tester, 'DTSA* / GDL* Sports Diver');
    expect(rows(session), const [
      CertificationCredential(agency: 'vdst', level: 'vdstDtsa1'),
    ]);
  });
}
