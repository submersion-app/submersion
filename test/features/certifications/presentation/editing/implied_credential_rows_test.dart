import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/editing/implied_credential_rows.dart';

/// The editor keeps the CMAS recognition a VDST grade includes in step with
/// the primary row, and never touches a row the diver changed (issue #5735).
void main() {
  const vdst = 'vdst';
  const cmas = 'cmas';
  CertificationCredential row(String agency, [String? level]) =>
      CertificationCredential(agency: agency, level: level);

  test('a VDST grade with a CMAS brevet adds the CMAS row', () {
    final out = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
    ], kImpliedCredentialInitial);
    expect(out.rows, [row(vdst, 'vdstDtsa1'), row(cmas, 'cmas1StarDiver')]);
    expect(out.state.autoAdded, row(cmas, 'cmas1StarDiver'));
    expect(out.state.stopped, isFalse);
  });

  test('a later grade updates the row the editor added', () {
    final first = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
    ], kImpliedCredentialInitial);
    final out = applyImpliedCredential([
      row(vdst, 'vdstDtsa2'),
      ...first.rows.skip(1),
    ], first.state);
    expect(out.rows, [row(vdst, 'vdstDtsa2'), row(cmas, 'cmas2StarDiver')]);
    expect(out.state.autoAdded, row(cmas, 'cmas2StarDiver'));
  });

  test('a grade with no CMAS brevet removes only the untouched added row', () {
    final first = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
      row('padi', 'nitrox'),
    ], kImpliedCredentialInitial);
    expect(first.rows, hasLength(3));
    final out = applyImpliedCredential([
      row(vdst, 'vdstGrundtauchschein'),
      ...first.rows.skip(1),
    ], first.state);
    expect(out.rows, [
      row(vdst, 'vdstGrundtauchschein'),
      row('padi', 'nitrox'),
    ]);
    expect(out.state.autoAdded, isNull);
    expect(out.state.stopped, isFalse);
  });

  test('a grade with no CMAS brevet adds nothing', () {
    final rows = [row(vdst, 'vdstTl4')];
    final out = applyImpliedCredential(rows, kImpliedCredentialInitial);
    expect(out.rows, rows);
    expect(out.state.autoAdded, isNull);
  });

  test('a CMAS row the diver added is never changed, and none is added', () {
    final rows = [row(vdst, 'vdstDtsa3'), row(cmas, 'cmas2StarDiver')];
    final out = applyImpliedCredential(rows, kImpliedCredentialInitial);
    expect(out.rows, rows);
    expect(out.state.autoAdded, isNull);
  });

  test('once the diver edits the added row, the editor stops', () {
    final first = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
    ], kImpliedCredentialInitial);
    // The diver changes the CMAS level by hand.
    final edited = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
      row(cmas, 'cmas2StarDiver'),
    ], first.state);
    expect(edited.state.stopped, isTrue);
    // A later grade leaves the diver's row as it is.
    final out = applyImpliedCredential([
      row(vdst, 'vdstDtsa3'),
      row(cmas, 'cmas2StarDiver'),
    ], edited.state);
    expect(out.rows, [row(vdst, 'vdstDtsa3'), row(cmas, 'cmas2StarDiver')]);
  });

  test('once the diver removes the added row, it is not added back', () {
    final first = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
    ], kImpliedCredentialInitial);
    final removed = applyImpliedCredential([
      row(vdst, 'vdstDtsa1'),
    ], first.state);
    expect(removed.rows, [row(vdst, 'vdstDtsa1')]);
    expect(removed.state.stopped, isTrue);
    final out = applyImpliedCredential([row(vdst, 'vdstDtsa2')], removed.state);
    expect(out.rows, [row(vdst, 'vdstDtsa2')]);
  });

  test('a VDST level under another agency implies nothing', () {
    final rows = [row('padi', 'vdstDtsa1')];
    final out = applyImpliedCredential(rows, kImpliedCredentialInitial);
    expect(out.rows, rows);
  });

  test('a custom level implies nothing', () {
    final rows = [row(vdst, '3f1c-custom-uuid')];
    final out = applyImpliedCredential(rows, kImpliedCredentialInitial);
    expect(out.rows, rows);
  });
}
