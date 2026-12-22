import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_types/domain/dive_type_order.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

typedef _Type = (String id, String name);

List<String> _ids(List<_Type> types) => [for (final t in types) t.$1];
List<String> _names(List<_Type> types) => [for (final t in types) t.$2];

List<_Type> _order(List<_Type> types, List<String>? order) =>
    orderDiveTypes(types, order, idOf: (t) => t.$1, nameOf: (t) => t.$2);

/// The diver's own order of dive types (issue #5418).
void main() {
  const wreck = ('wreck', 'Wreck');
  const boat = ('boat', 'Boat');
  const cave = ('cave', 'Cave');
  const altitude = ('altitude', 'Altitude');
  const kelp = ('kelp', 'Kelp forest');

  group('orderDiveTypes', () {
    test('null order is alphabetical by displayed name', () {
      expect(_ids(_order([wreck, boat, kelp], null)), [
        'boat',
        'kelp',
        'wreck',
      ]);
    });

    test('empty order is alphabetical', () {
      expect(_ids(_order([wreck, boat, kelp], const [])), [
        'boat',
        'kelp',
        'wreck',
      ]);
    });

    test('alphabetical folds case and accents', () {
      const types = [('w', 'Wreck'), ('e', 'épave'), ('b', 'Boat')];
      expect(_names(_order(types, null)), ['Boat', 'épave', 'Wreck']);
    });

    test('ties break by id', () {
      const types = [('b', 'Night'), ('a', 'Night')];
      expect(_ids(_order(types, null)), ['a', 'b']);
    });

    test('stored order wins, the rest follow alphabetically', () {
      expect(_ids(_order([wreck, boat, cave, altitude], ['wreck', 'boat'])), [
        'wreck',
        'boat',
        'altitude',
        'cave',
      ]);
    });

    test('unknown and duplicate ids are ignored', () {
      expect(
        _ids(
          _order(
            [wreck, boat, cave, altitude],
            ['gone', 'wreck', 'wreck', 'boat'],
          ),
        ),
        ['wreck', 'boat', 'altitude', 'cave'],
      );
    });

    test('a type missing from the stored order lands at the end', () {
      expect(_ids(_order([kelp, wreck, boat], ['wreck', 'boat'])), [
        'wreck',
        'boat',
        'kelp',
      ]);
    });

    test('German names sort as displayed', () {
      const ids = [
        'recreational',
        'technical',
        'freedive',
        'training',
        'wreck',
        'cave',
        'ice',
        'night',
        'drift',
        'deep',
      ];
      List<_Type> named(String locale) {
        final l10n = l10nForLocaleTag(locale);
        return [for (final id in ids) (id, builtInDiveTypeName(l10n, id)!)];
      }

      final german = _names(_order(named('de'), null));
      final expected = _names(named('de'))..sort(compareTextForSort);
      expect(german, expected);
      expect(
        _ids(_order(named('de'), null)),
        isNot(_ids(_order(named('en'), null))),
      );
    });
  });

  group('movedDiveTypeOrder', () {
    test('moves an id later', () {
      expect(movedDiveTypeOrder(['a', 'b', 'c'], 0, 2), ['b', 'c', 'a']);
    });

    test('moves an id earlier', () {
      expect(movedDiveTypeOrder(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
    });
  });

  group('diveTypeRanks and sortedByDiveTypeRank', () {
    test('ranks are positions', () {
      expect(diveTypeRanks(['b', 'a']), {'b': 0, 'a': 1});
    });

    test('unranked ids follow the ranked ones in their own order', () {
      expect(sortedByDiveTypeRank(['a', 'x', 'b'], {'b': 0, 'a': 1}), [
        'b',
        'a',
        'x',
      ]);
    });

    test('empty ranks keep the given order', () {
      expect(sortedByDiveTypeRank(['a', 'x', 'b'], const {}), ['a', 'x', 'b']);
    });
  });
}
