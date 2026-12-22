import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/site_dive_type_ids_codec.dart';

/// A site's own dive type list is stored as a JSON array (issue #2026):
/// null follows the site's types, a list (even empty) replaces them.
void main() {
  group('codec', () {
    test('null stays null', () {
      expect(encodeSiteDiveTypeIds(null), isNull);
      expect(decodeSiteDiveTypeIds(null), isNull);
    });

    test('an empty list stays an empty list', () {
      expect(encodeSiteDiveTypeIds(const []), '[]');
      expect(decodeSiteDiveTypeIds('[]'), isEmpty);
      expect(decodeSiteDiveTypeIds('[]'), isNotNull);
    });

    test('ids round-trip in order', () {
      final stored = encodeSiteDiveTypeIds(['cave', 'night']);
      expect(decodeSiteDiveTypeIds(stored), ['cave', 'night']);
    });

    test('unreadable text reads as null, so the site follows its types', () {
      expect(decodeSiteDiveTypeIds('not json'), isNull);
      expect(decodeSiteDiveTypeIds('{"a": 1}'), isNull);
      expect(decodeSiteDiveTypeIds(''), isNull);
    });

    test('non-string entries are dropped', () {
      expect(decodeSiteDiveTypeIds('["cave", 3, null, "wreck"]'), [
        'cave',
        'wreck',
      ]);
    });
  });

  group('DiveSite.diveTypeIds', () {
    const site = DiveSite(id: 's', name: 'S');

    test('defaults to null', () => expect(site.diveTypeIds, isNull));

    test('copyWith sets, keeps and clears it', () {
      final own = site.copyWith(diveTypeIds: ['cave']);
      expect(own.diveTypeIds, ['cave']);
      expect(own.copyWith(name: 'T').diveTypeIds, ['cave']);
      expect(own.copyWith(clearDiveTypeIds: true).diveTypeIds, isNull);
    });

    test('takes part in equality', () {
      expect(site.copyWith(diveTypeIds: ['cave']), isNot(site));
      expect(
        site.copyWith(diveTypeIds: const []),
        isNot(site),
        reason: 'an own empty list differs from following the types',
      );
    });
  });
}
