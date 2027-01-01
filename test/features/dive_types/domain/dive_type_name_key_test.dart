import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_types/domain/dive_type_name_key.dart';

void main() {
  const boatFishing = '\u30dc\u30fc\u30c8\u91e3\u308a';

  test('a key gives back the name it was made from', () {
    expect(diveTypeNameOfKey(diveTypeNameKey(boatFishing)), boatFishing);
    expect(Dive.diveTypeDisplayName(diveTypeNameKey(boatFishing)), boatFishing);
  });

  test('case, spaces and the spelling of marks do not matter', () {
    expect(
      diveTypeNameKey(' \u30db\u3099\u30fc\u30c8  SP'),
      diveTypeNameKey('\u30dc\u30fc\u30c8 sp'),
    );
  });

  test('a slug is no key', () {
    for (final id in ['type-2', 'type-65', 'type-', 'deep_wreck', '']) {
      expect(diveTypeNameOfKey(id), isNull, reason: id);
    }
    expect(diveTypeNameOfKey('type-9999999'), isNull);
    expect(Dive.diveTypeDisplayName('type-2'), 'Type-2');
  });

  test('a Latin name with accents has no letter of another script', () {
    expect(hasNonLatinLetter('\u00dcbung'), isFalse);
    expect(hasNonLatinLetter('Kurs 2 *'), isFalse);
    expect(hasNonLatinLetter('\u05e7\u05d5\u05e8\u05e1 A'), isTrue);
  });
}
