import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/diver_passport/domain/passport_certifications.dart';

Certification _cert(
  String id, {
  String? level,
  String agency = 'padi',
  String name = '',
  DateTime? issued,
  DateTime? expires,
  bool archived = false,
  bool shown = true,
  List<CertificationCredential> extra = const [],
}) => Certification(
  id: id,
  name: name,
  agency: agency,
  level: level,
  issueDate: issued,
  expiryDate: expires,
  isArchived: archived,
  showInPassport: shown,
  additionalCredentials: extra,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

PassportCertifications _split(List<Certification> certs) =>
    PassportCertifications.from(
      certs,
      catalog: CertificationCatalog.builtInOnly,
    );

List<String> _ids(List<Certification> certs) => [for (final c in certs) c.id];

List<String> _highest(PassportCertifications result) => [
  for (final c in result.highestLevels) '${c.agency} ${c.level}',
];

void main() {
  test('ladder levels come highest first, specialties apart', () {
    final result = _split([
      _cert('ow', level: 'openWater', issued: DateTime(2010)),
      _cert('nitrox', level: 'nitrox', issued: DateTime(2012)),
      _cert('rescue', level: 'rescue', issued: DateTime(2014)),
      _cert('wreck', level: 'wreck', issued: DateTime(2016)),
    ]);
    expect(_ids(result.levels), ['rescue', 'ow']);
    expect(_ids(result.specialties), ['wreck', 'nitrox']);
  });

  test('a card without a telling level follows the ranked ones', () {
    final result = _split([
      _cert('none', name: 'Club card', issued: DateTime(2024)),
      _cert('other', name: 'Snorkel', level: 'other', issued: DateTime(2023)),
      _cert('ow', level: 'openWater', issued: DateTime(2010)),
    ]);
    expect(_ids(result.levels), ['ow', 'none', 'other']);
    expect(result.specialties, isEmpty);
  });

  test('a card counts by its best credential', () {
    final result = _split([
      _cert(
        'dual',
        level: 'nitrox',
        extra: const [
          CertificationCredential(agency: 'padi', level: 'openWater'),
        ],
      ),
    ]);
    expect(_ids(result.levels), ['dual']);
  });

  test('archived and superseded cards are left out, expired ones stay', () {
    final result = _split([
      _cert('archived', level: 'rescue', archived: true),
      _cert('old', level: 'nitrox', issued: DateTime(2010)),
      _cert('renewed', level: 'nitrox', issued: DateTime(2020)),
      _cert('expired', level: 'openWater', expires: DateTime(2011)),
    ]);
    expect(_ids(result.levels), ['expired']);
    expect(_ids(result.specialties), ['renewed']);
  });

  test('a card switched off for the passport is nowhere in it', () {
    final result = _split([
      _cert('dm', level: 'diveMaster', shown: false),
      _cert('ow', level: 'openWater'),
      _cert('nx', level: 'nitrox', shown: false),
    ]);
    expect(_ids(result.levels), ['ow']);
    expect(result.specialties, isEmpty);
    expect(_highest(result), ['padi openWater']);
    expect(result.hidden, 2);
  });

  test('hiding a renewal does not bring back the card it replaced', () {
    final result = _split([
      _cert('old', level: 'nitrox', issued: DateTime(2010)),
      _cert('new', level: 'nitrox', issued: DateTime(2020), shown: false),
    ]);
    expect(result.isEmpty, isTrue);
    expect(result.hidden, 1);
  });

  test('undated cards come last, by title', () {
    final result = _split([
      _cert('wreck', level: 'wreck'),
      _cert('nitrox', level: 'nitrox'),
      _cert('sidemount', level: 'sidemount', issued: DateTime(2001)),
    ]);
    expect(result.specialties.first.id, 'sidemount');
    expect(result.specialties, hasLength(3));
    expect(result.isEmpty, isFalse);
    expect(_split(const []).isEmpty, isTrue);
  });

  test('the highest level is the one highest on its ladder', () {
    final result = _split([
      _cert('ow', level: 'openWater'),
      _cert('r', level: 'rescue'),
    ]);
    expect(_highest(result), ['padi rescue']);
  });

  test('a further credential that ranks a card also names the level', () {
    final result = _split([
      _cert(
        'dual',
        level: 'openWater',
        extra: const [
          CertificationCredential(agency: 'padi', level: 'diveMaster'),
        ],
      ),
      _cert('r', level: 'rescue'),
    ]);
    expect(_highest(result), ['padi diveMaster']);
  });

  test('a card ranked only by a further credential names that level', () {
    final result = _split([
      _cert(
        'dual',
        level: 'nitrox',
        extra: const [CertificationCredential(agency: 'padi', level: 'rescue')],
      ),
    ]);
    expect(_highest(result), ['padi rescue']);
  });

  test('cards without a ladder level name no highest level', () {
    expect(_split(const []).highestLevels, isEmpty);
    final result = _split([
      _cert('none'),
      _cert('other', level: 'other'),
      _cert('nx', level: 'nitrox'),
    ]);
    expect(result.highestLevels, isEmpty);
  });

  test('levels of different agencies are not ranked against each other', () {
    final result = _split([
      _cert('n1', agency: 'ffessm', level: 'ffessmN1', issued: DateTime(2010)),
      _cert('ow', level: 'openWater', issued: DateTime(2012)),
      _cert('rescue', level: 'rescue', issued: DateTime(2014)),
    ]);
    // N1 is entry level, behind three youth rungs.
    expect(_ids(result.levels), ['rescue', 'ow', 'n1']);
    expect(_highest(result), ['padi rescue', 'ffessm ffessmN1']);
  });

  test('the agency with the newest card leads, undated ones follow', () {
    final result = _split([
      _cert('ssi', agency: 'ssi', level: 'openWater'),
      _cert('rescue', level: 'rescue', issued: DateTime(2014)),
      _cert('n1', agency: 'ffessm', level: 'ffessmN1', issued: DateTime(2020)),
    ]);
    expect(_ids(result.levels), ['n1', 'rescue', 'ssi']);
  });

  test('a further credential counts for its own agency', () {
    final result = _split([
      _cert(
        'dual',
        agency: 'ffessm',
        level: 'ffessmN1',
        extra: const [
          CertificationCredential(agency: 'cmas', level: 'cmas1StarDiver'),
        ],
      ),
    ]);
    expect(_highest(result), ['ffessm ffessmN1', 'cmas cmas1StarDiver']);
  });
}
