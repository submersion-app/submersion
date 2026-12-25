import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/species_file_matcher.dart';

Species _species(
  String id,
  String? scientificName, {
  bool isBuiltIn = true,
  bool isGroup = false,
}) => Species(
  id: id,
  commonName: id,
  scientificName: scientificName,
  category: SpeciesCategory.fish,
  isBuiltIn: isBuiltIn,
  isGroup: isGroup,
);

final _octopus = _species('octopus', 'Octopus vulgaris');
final _eel = _species('eel', 'Rhinomuraena quaesita');
final _clownfish = _species('clownfish', 'Amphiprion ocellaris');
final _anemone = _species('anemone', 'Heteractis magnifica');
final _slider = _species('slider', 'Trachemys scripta');
final _redEared = _species('red_eared', 'Trachemys scripta elegans');

/// Pictures named after a species (issue #5694).
void main() {
  /// The species [name] matches among [species], or null when none.
  String? matchOf(String name, List<Species> species) {
    final path = p.join('pictures', name);
    final matches = matchFilesToSpecies([path], species);
    if (matches.filesBySpecies.isEmpty) {
      expect(matches.unmatched, [path]);
      return null;
    }
    expect(matches.unmatched, isEmpty);
    expect(matches.filesBySpecies.values.single, [path]);
    return matches.filesBySpecies.keys.single;
  }

  group('a name matches with', () {
    for (final (name, id) in [
      ('Octopus vulgaris.jpg', 'octopus'),
      ('OCTOPUS_VULGARIS.JPG', 'octopus'),
      ('adobe_rhinomuraena-quaesita_2.jpg', 'eel'),
      ('123.octopus.vulgaris.png', 'octopus'),
      // A number stuck to a word is not part of it.
      ('octopus vulgaris2.jpg', 'octopus'),
      ('AdobeStock_99octopus vulgaris.jpg', 'octopus'),
      // Nor is a name in another script, written with no space between.
      ('真蛸octopus vulgaris.jpg', 'octopus'),
      ('Octopus vulgarisマダコ.jpg', 'octopus'),
    ]) {
      test(name, () => expect(matchOf(name, [_octopus, _eel]), id));
    }
  });

  // A Mac stores an accented letter as the letter and its accent.
  test('an accent counts the same however it is written, or left out', () {
    final quillwort = _species('quillwort', 'Iso\u00ebtes lacustris');
    for (final name in [
      'Iso\u00ebtes lacustris.jpg',
      'Isoe\u0308tes lacustris.jpg',
      'isoetes_lacustris.jpg',
    ]) {
      expect(matchOf(name, [quillwort]), 'quillwort', reason: name);
    }
  });

  group('a name does not match with', () {
    for (final name in [
      'Octopus vulgarisimus.jpg',
      'Octopus.jpg',
      'vulgaris octopus.jpg',
      'octopus blue vulgaris.jpg',
      'IMG_1234.jpg',
    ]) {
      test(name, () => expect(matchOf(name, [_octopus]), isNull));
    }
  });

  test('a subspecies is preferred to its species', () {
    expect(
      matchOf('Trachemys scripta elegans.jpg', [_slider, _redEared]),
      'red_eared',
    );
    expect(matchOf('Trachemys scripta.jpg', [_slider, _redEared]), 'slider');
  });

  test('a file naming two species counts for the one named first', () {
    for (final species in [
      [_anemone, _clownfish],
      [_clownfish, _anemone],
    ]) {
      expect(
        matchOf('Amphiprion ocellaris on Heteractis magnifica.jpg', species),
        'clownfish',
      );
    }
  });

  test('a group and a species with no scientific name never match', () {
    expect(
      matchOf('Octopus vulgaris.jpg', [
        _species('group', 'Octopus vulgaris', isGroup: true),
        _species('unnamed', null),
        _species('blank', '  '),
      ]),
      isNull,
    );
  });

  test('a custom twin gives way to the built-in species', () {
    final custom = _species('custom', 'octopus  Vulgaris', isBuiltIn: false);
    expect(matchOf('Octopus vulgaris.jpg', [custom, _octopus]), 'octopus');
    expect(matchOf('Octopus vulgaris.jpg', [_octopus, custom]), 'octopus');
    expect(matchOf('Octopus vulgaris.jpg', [custom]), 'custom');
  });

  test('several files of one species are sorted by file name', () {
    final b = p.join('a', 'octopus vulgaris b.jpg');
    final a = p.join('z', 'octopus vulgaris a.jpg');
    final matches = matchFilesToSpecies([b, a], [_octopus]);
    expect(matches.filesBySpecies, {
      'octopus': [a, b],
    });
  });

  test('only the file name counts, not its folder', () {
    expect(
      matchOf(p.join('Octopus vulgaris', 'IMG_1.jpg'), [_octopus]),
      isNull,
    );
  });
}
