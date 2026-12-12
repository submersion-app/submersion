import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/suit_type.dart';

void main() {
  group('SuitType.key (issue #4490)', () {
    test('a drysuit keys as drysuit', () {
      expect(const SuitType.drysuit().key, 'drysuit');
    });

    test('a wetsuit keys its thickness and style, leaving gaps empty', () {
      expect(
        const SuitType.wetsuit(mm: 5, style: 'full').key,
        'wetsuit:5:full',
      );
      expect(const SuitType.wetsuit(mm: 6.5).key, 'wetsuit:6.5:');
      expect(const SuitType.wetsuit(style: 'shorty').key, 'wetsuit::shorty');
      expect(const SuitType.wetsuit().key, 'wetsuit::');
    });

    test('no suit keys as none (issue #5144)', () {
      expect(const SuitType.none().key, 'none');
    });

    test('fromKey reads every key back', () {
      for (final type in const [
        SuitType.none(),
        SuitType.drysuit(),
        SuitType.wetsuit(mm: 5, style: 'full'),
        SuitType.wetsuit(mm: 6.5),
        SuitType.wetsuit(style: 'semi_dry'),
        SuitType.wetsuit(),
      ]) {
        expect(SuitType.fromKey(type.key), type, reason: type.key);
      }
    });

    test('fromKey normalizes SQLite REAL text to the same key', () {
      // SQLite renders 5.0 as "5.0"; the key reads "5" like the chart label.
      expect(SuitType.fromKey('wetsuit:5.0:full')?.key, 'wetsuit:5:full');
      expect(SuitType.fromKey('wetsuit:5.0:')?.key, 'wetsuit:5:');
    });

    test('fromKey rejects a key that is not a suit', () {
      expect(SuitType.fromKey('fins'), isNull);
    });
  });

  group('SuitType ordering', () {
    test('thickness ascending, then catalog style order, drysuit last', () {
      final shuffled = [
        const SuitType.drysuit(),
        const SuitType.wetsuit(),
        const SuitType.wetsuit(style: 'shorty'),
        const SuitType.wetsuit(mm: 7, style: 'semi_dry'),
        const SuitType.wetsuit(mm: 5),
        const SuitType.wetsuit(mm: 5, style: 'two_piece'),
        const SuitType.wetsuit(mm: 5, style: 'full'),
        const SuitType.wetsuit(mm: 3, style: 'shorty'),
      ];

      expect([...shuffled]..sort(), const [
        SuitType.wetsuit(mm: 3, style: 'shorty'),
        SuitType.wetsuit(mm: 5, style: 'full'),
        SuitType.wetsuit(mm: 5, style: 'two_piece'),
        SuitType.wetsuit(mm: 5),
        SuitType.wetsuit(mm: 7, style: 'semi_dry'),
        SuitType.wetsuit(style: 'shorty'),
        SuitType.wetsuit(),
        SuitType.drysuit(),
      ]);
    });

    test('a style outside the catalog sorts after the known ones', () {
      final sorted = [
        const SuitType.wetsuit(mm: 5),
        const SuitType.wetsuit(mm: 5, style: 'zz_custom'),
        const SuitType.wetsuit(mm: 5, style: 'aa_custom'),
        const SuitType.wetsuit(mm: 5, style: 'semi_dry'),
      ]..sort();

      expect(sorted, const [
        SuitType.wetsuit(mm: 5, style: 'semi_dry'),
        SuitType.wetsuit(mm: 5, style: 'aa_custom'),
        SuitType.wetsuit(mm: 5, style: 'zz_custom'),
        SuitType.wetsuit(mm: 5),
      ]);
    });
  });

  group('SuitType no suit (issue #5144)', () {
    test('sorts before every suit', () {
      final sorted = [
        const SuitType.drysuit(),
        const SuitType.wetsuit(),
        const SuitType.none(),
        const SuitType.wetsuit(mm: 3, style: 'shorty'),
      ]..sort();

      expect(sorted, const [
        SuitType.none(),
        SuitType.wetsuit(mm: 3, style: 'shorty'),
        SuitType.wetsuit(),
        SuitType.drysuit(),
      ]);
    });

    test('is neither a drysuit nor a bare wetsuit', () {
      expect(const SuitType.none(), isNot(const SuitType.wetsuit()));
      expect(const SuitType.none(), isNot(const SuitType.drysuit()));
      expect(const SuitType.none().isDrysuit, isFalse);
      expect(<SuitType>{
        const SuitType.none(),
        const SuitType.wetsuit(),
      }, hasLength(2));
    });
  });

  group('SuitType value semantics', () {
    test('equal suit types hash alike and collapse in a set', () {
      // Two separate instances: const values would be one canonical object.
      const a = SuitType.wetsuit(mm: 5, style: 'full');
      final b = SuitType.fromKey('wetsuit:5.0:full')!;
      expect(identical(a, b), isFalse);
      expect(b, a);
      expect(b.hashCode, a.hashCode);
      expect(<SuitType>{a, b, const SuitType.drysuit()}, hasLength(2));
    });

    test('toString names the key', () {
      expect(
        const SuitType.wetsuit(mm: 3, style: 'shorty').toString(),
        'SuitType(wetsuit:3:shorty)',
      );
    });
  });
}
