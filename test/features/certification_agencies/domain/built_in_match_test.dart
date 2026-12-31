import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/domain/built_in_match.dart';

/// Which built-in a custom agency's name now duplicates (issue #1648).
void main() {
  test('matches the acronym or the enum name, trimmed and in any case', () {
    expect(builtInMatching('IDDA'), CertificationAgency.idda);
    expect(builtInMatching(' idda '), CertificationAgency.idda);
    expect(builtInMatching('NSS-CDS'), CertificationAgency.nssCds);
    expect(builtInMatching('nsscds'), CertificationAgency.nssCds);
  });

  test('a name no built-in carries matches nothing', () {
    expect(builtInMatching('Dive Club Zurich'), isNull);
    expect(builtInMatching(''), isNull);
  });

  test('Other is never a merge target', () {
    expect(builtInMatching('Other'), isNull);
  });
}
