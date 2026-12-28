import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';

/// A dive site as SSI's locator lists it (issue #5659).
void main() {
  final site = SsiDiveSite(
    id: '107845',
    name: 'Laje Dois Irmãos',
    location: const GeoPoint(-3.8481, -32.4408),
    pageUrl: Uri.parse('https://www.scubago.com/en/explore/divesite/107845'),
  );

  test('copyWith changes only what is named', () {
    final renamed = site.copyWith(name: 'Two Brothers');

    expect(renamed.name, 'Two Brothers');
    expect(renamed.id, site.id);
    expect(renamed.location, site.location);
    expect(renamed.pageUrl, site.pageUrl);
    expect(site.copyWith(), site);
  });

  test('copyWith can take the name and the position away', () {
    final bare = site.copyWith(clearName: true, clearLocation: true);

    expect(bare.name, isNull);
    expect(bare.location, isNull);
    expect(bare.id, site.id);
  });

  test('copyWith replaces the rest', () {
    final other = site.copyWith(
      id: '64407',
      location: const GeoPoint(10, 20),
      pageUrl: Uri.parse('https://www.scubago.com/en/explore/divesite/64407'),
    );

    expect(other.id, '64407');
    expect(other.location, const GeoPoint(10, 20));
    expect(other.pageUrl.path, endsWith('/64407'));
    expect(other, isNot(site));
  });
}
