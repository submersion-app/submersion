import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/geography/sea_names.dart';
import 'package:submersion/core/services/geocoding/sea_area.dart';

SeaArea _sea(String name, [Map<String, String> names = const {}]) => SeaArea(
  name: name,
  minLon: 0,
  minLat: 0,
  maxLon: 0,
  maxLat: 0,
  areaSquareDegrees: 1,
  polygons: const [],
  localizedNames: names,
);

/// A few seas as the shipped table names them, translations included.
final _seas = [
  _sea('Mediterranean Sea', {
    'fr': 'mer Méditerranée',
    'de': 'Mittelmeer',
    'ja': '地中海',
  }),
  // The table holds the Mediterranean as two areas, one per basin.
  _sea('Mediterranean Sea', {'fr': 'mer Méditerranée'}),
  _sea('Adriatic Sea', {'fr': 'mer Adriatique', 'de': 'Adriatisches Meer'}),
  _sea('Aegean Sea', {'fr': 'mer Égée'}),
  _sea('Red Sea', {'fr': 'mer Rouge', 'de': 'Rotes Meer'}),
  _sea('Gulf of Aqaba', {'fr': "golfe d'Aqaba"}),
  _sea('Caribbean Sea', {'fr': 'mer des Caraïbes'}),
  _sea('North Sea', {'fr': 'mer du Nord', 'de': 'Nordsee'}),
  _sea('Black Sea', {'fr': 'mer Noire', 'de': 'Schwarzes Meer'}),
];

void main() {
  group('seaNamesMatching', () {
    test('finds a sea by its English name', () {
      expect(seaNamesMatching('Caribbean Sea', _seas), {'Caribbean Sea'});
    });

    test('finds a sea by its name in another language, folding accents', () {
      expect(seaNamesMatching('mer des Caraïbes', _seas), {'Caribbean Sea'});
      expect(seaNamesMatching('NORDSEE', _seas), {'North Sea'});
      expect(seaNamesMatching('地中海', _seas), contains('Mediterranean Sea'));
    });

    test('finds a sea by the word that names it, without the word for '
        'sea', () {
      expect(
        seaNamesMatching('Méditerranée', _seas),
        contains('Mediterranean Sea'),
      );
      expect(seaNamesMatching('Adriatique', _seas), {'Adriatic Sea'});
      expect(seaNamesMatching('Caribbean', _seas), {'Caribbean Sea'});
    });

    test('finds a sea while its name is still being typed', () {
      expect(seaNamesMatching('Medit', _seas), contains('Mediterranean Sea'));
    });

    test('a search for a sea also finds the seas inside it', () {
      expect(seaNamesMatching('Mediterranean', _seas), {
        'Mediterranean Sea',
        ...marginalSeas['Mediterranean Sea']!,
      });
      expect(seaNamesMatching('Méditerranée', _seas), {
        'Mediterranean Sea',
        ...marginalSeas['Mediterranean Sea']!,
      });
      expect(seaNamesMatching('Red Sea', _seas), {
        'Red Sea',
        'Gulf of Aqaba',
        'Gulf of Suez',
      });
    });

    test('a sea inside another does not find the larger one', () {
      expect(seaNamesMatching('Adriatic', _seas), {'Adriatic Sea'});
    });

    test('the word for sea alone names no sea', () {
      expect(seaNamesMatching('sea', _seas), isEmpty);
      expect(seaNamesMatching('mer', _seas), isEmpty);
      expect(seaNamesMatching('Meer', _seas), isEmpty);
    });

    test('a short or blank query names no sea', () {
      expect(seaNamesMatching('', _seas), isEmpty);
      expect(seaNamesMatching('  ', _seas), isEmpty);
      expect(seaNamesMatching('me', _seas), isEmpty);
    });

    test('only the start of a word counts', () {
      // "iterranean" lies inside "mediterranean", not at a word's start.
      expect(seaNamesMatching('iterranean', _seas), isEmpty);
    });

    test('a query that names no sea finds none', () {
      expect(seaNamesMatching('Blue Hole', _seas), isEmpty);
      expect(seaNamesMatching('Atlantis', const []), isEmpty);
    });

    test('every sea listed inside another is a sea the table names', () {
      // Held against the shipped table by the asset test; here, the
      // map's own shape: no sea is inside itself or inside two seas.
      final inner = [for (final seas in marginalSeas.values) ...seas];
      expect(inner.toSet().length, inner.length);
      for (final MapEntry(:key, :value) in marginalSeas.entries) {
        expect(value, isNot(contains(key)));
      }
    });
  });

  group('seaTextNames', () {
    test('a stored sea in any language names that sea', () {
      expect(seaTextNames('mer Adriatique', {'Adriatic Sea'}, _seas), isTrue);
      expect(seaTextNames('ADRIATIC SEA', {'Adriatic Sea'}, _seas), isTrue);
      expect(
        seaTextNames('Rotes Meer', {'Red Sea', 'Gulf of Aqaba'}, _seas),
        isTrue,
      );
    });

    test('only the whole name counts', () {
      expect(seaTextNames('Adriatic', {'Adriatic Sea'}, _seas), isFalse);
      expect(
        seaTextNames('near the Adriatic Sea', {'Adriatic Sea'}, _seas),
        isFalse,
      );
    });

    test('another sea, a blank text or an unknown sea is no match', () {
      expect(seaTextNames('mer Noire', {'Adriatic Sea'}, _seas), isFalse);
      expect(seaTextNames('  ', {'Adriatic Sea'}, _seas), isFalse);
      expect(seaTextNames('Atlantis', {'Atlantis'}, _seas), isFalse);
    });
  });
}
