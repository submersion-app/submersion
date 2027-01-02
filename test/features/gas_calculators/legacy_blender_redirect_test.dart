import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/gas_calculators/presentation/legacy_blender_redirect.dart';

void main() {
  String? redirect(String location) =>
      legacyBlenderRedirect(Uri.parse(location));

  test('old blender locations lead to the Gas blender hub', () {
    expect(
      redirect('/planning/gas-calculators/blender'),
      '/planning/gas-blender/trimix',
    );
    expect(
      redirect('/planning/gas-calculators/blender/invoices'),
      '/planning/gas-blender/trimix/invoices',
    );
    expect(
      redirect('/planning/gas-calculators/blender/invoices/42'),
      '/planning/gas-blender/trimix/invoices/42',
    );
    expect(
      redirect('/planning/gas-calculators?calc=blender'),
      '/planning/gas-blender?calc=trimix',
    );
  });

  test('a redirect keeps the other query parameters', () {
    expect(
      redirect('/planning/gas-calculators?calc=blender&source=a&source=b'),
      '/planning/gas-blender?calc=trimix&source=a&source=b',
    );
    expect(
      redirect('/planning/gas-calculators/blender?source=a'),
      '/planning/gas-blender/trimix?source=a',
    );
  });

  test('every other location stays where it is', () {
    for (final location in [
      '/planning/gas-calculators',
      '/planning/gas-calculators?calc=mod',
      '/planning/gas-calculators/mod',
      '/planning/gas-calculators/blender-x',
      '/planning/gas-blender/trimix',
    ]) {
      expect(redirect(location), isNull, reason: location);
    }
  });
}
