import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/util/phone_plan.dart';

/// How each country writes its phone numbers.
void main() {
  test('the country code is the one the digits start with', () {
    for (final (digits, code) in [
      ('13055550188', '1'),
      ('79123456789', '7'),
      ('201001234567', '20'),
      ('6281234567890', '62'),
      ('9607771234', '960'),
      ('5997179000', '599'),
    ]) {
      expect(PhonePlan.of(digits)?.code, code, reason: digits);
    }
  });

  test('digits that start with no country code have no plan', () {
    expect(PhonePlan.of(''), isNull);
    expect(PhonePlan.of('0812'), isNull);
    expect(PhonePlan.of('96'), isNull);
  });

  test('a zero dialled inside the country is known', () {
    expect(PhonePlan.of('62812')!.trunkPrefix, '0');
    expect(PhonePlan.of('36201')!.trunkPrefix, '06');
    for (final code in ['39', '225', '226', '992']) {
      expect(PhonePlan.of('${code}123')!.trunkPrefix, '', reason: code);
    }
  });

  test('a country code has one range of lengths', () {
    expect(PhonePlan.of('6561234567')!.lengths, (8, 8));
    expect(PhonePlan.of('6281234567890')!.lengths, (7, 12));
    // With the 1 that Mexican mobile numbers had until 2019.
    expect(PhonePlan.of('5219981234567')!.lengths, (10, 11));
    // Not one the table knows: 15 digits at most, with the code (E.164).
    expect(PhonePlan.of('8781234567')!.lengths, (4, 12));
  });

  test('no country code is listed twice', () {
    final codes = PhonePlan.listedCodes;
    expect(codes.toSet(), hasLength(codes.length));
    for (final code in codes) {
      expect(PhonePlan.of('${code}999')!.code, code);
    }
  });
}
