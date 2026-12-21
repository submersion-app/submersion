import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';

void main() {
  test('names a country in the app language', () {
    expect(lakeCountryName('CH', 'de'), 'Schweiz');
    expect(lakeCountryName('AT', 'fr'), 'Autriche');
  });

  test('English, and languages the table lacks, use the English name', () {
    expect(lakeCountryName('CH', 'en'), 'Switzerland');
    expect(lakeCountryName('FI', 'xx'), 'Finland');
  });

  test('a code without a name shows as itself', () {
    expect(lakeCountryName('QQ', 'de'), 'QQ');
  });
}
