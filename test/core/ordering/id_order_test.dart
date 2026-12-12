import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/ordering/id_order.dart';

typedef _Item = (String id, String name);

List<String> _ids(List<_Item> items) => [for (final i in items) i.$1];

List<_Item> _order(List<_Item> items, List<String>? order) =>
    orderedByIds(items, order, idOf: (i) => i.$1);

/// A diver's own order of a catalogue, stored as ids (issues #5418, #5581).
void main() {
  const a = ('a', 'Alpha');
  const b = ('b', 'Bravo');
  const c = ('c', 'Charlie');
  const d = ('d', 'Delta');

  group('orderedByIds', () {
    test('null order keeps the given order', () {
      expect(_ids(_order([c, a, b], null)), ['c', 'a', 'b']);
    });

    test('empty order keeps the given order', () {
      expect(_ids(_order([c, a, b], const [])), ['c', 'a', 'b']);
    });

    test('stored ids come first, the rest follow in the given order', () {
      expect(_ids(_order([a, b, c, d], ['c', 'a'])), ['c', 'a', 'b', 'd']);
    });

    test('unknown ids are skipped and a repeated id keeps its first place', () {
      expect(_ids(_order([a, b, c], ['x', 'b', 'a', 'b'])), ['b', 'a', 'c']);
    });

    test('returns a new list', () {
      final items = [a, b];
      final result = _order(items, null);
      expect(identical(result, items), isFalse);
    });
  });

  group('movedIdOrder', () {
    test('moves an id down', () {
      expect(movedIdOrder(['a', 'b', 'c'], 0, 2), ['b', 'c', 'a']);
    });

    test('moves an id up', () {
      expect(movedIdOrder(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
    });

    test('returns an unmodifiable list and leaves the input alone', () {
      final input = ['a', 'b'];
      final moved = movedIdOrder(input, 0, 1);
      expect(input, ['a', 'b']);
      expect(() => moved.add('c'), throwsUnsupportedError);
    });
  });

  group('idRanks and sortedByIdRank', () {
    test('ranks are positions', () {
      expect(idRanks(['x', 'y']), {'x': 0, 'y': 1});
    });

    test('sorts by rank, unranked ids keep their order after the ranked', () {
      final ranks = idRanks(['c', 'a']);
      expect(sortedByIdRank(['z', 'a', 'y', 'c'], ranks), ['c', 'a', 'z', 'y']);
    });

    test('empty ranks keep the order', () {
      expect(sortedByIdRank(['b', 'a'], const {}), ['b', 'a']);
    });
  });
}
