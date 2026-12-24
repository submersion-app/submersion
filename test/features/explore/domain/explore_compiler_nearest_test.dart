import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/explore/domain/explore_compilation.dart';
import 'package:submersion/features/explore/domain/explore_compiler.dart';
import 'package:submersion/features/explore/domain/query_model.dart';

/// "Did you mean" searches the kinds the resolver searches: a misspelt place
/// can be a site, and a misspelt site can be a place.
void main() {
  const units = UnitPrefs(
    depth: DepthUnit.meters,
    temperature: TemperatureUnit.celsius,
    pressure: PressureUnit.bar,
    weight: WeightUnit.kilograms,
    volume: VolumeUnit.liters,
  );
  final names = NameIndex(const [
    NameEntry(
      subject: QuerySubject.sites,
      label: 'Salt Pier',
      ids: ['s-salt'],
      target: NameTarget.siteId,
    ),
    NameEntry(
      subject: QuerySubject.sites,
      label: 'Bonaire',
      ids: ['s-salt'],
      target: NameTarget.sitePlace,
    ),
  ]);

  List<String> suggestions(String kind, String text) {
    final q = ExploreCompiler.compile(
      ParsedQuery.fromJson({
        'schemaVersion': kQuerySchemaVersion,
        'subject': 'dives',
        'mentions': [
          {'kind': kind, 'text': text},
        ],
      }),
      ExploreCompilerContext(
        units: units,
        names: names,
        now: DateTime(2026, 9, 28),
      ),
    );
    return q.unresolved.single.candidates.map((e) => e.label).toList();
  }

  test('a misspelt place suggests the site it resembles', () {
    expect(suggestions('place', 'Salt Peir'), contains('Salt Pier'));
  });

  test('a misspelt site suggests the place it resembles', () {
    expect(suggestions('site', 'Bonare'), contains('Bonaire'));
  });

  // A general word fits a group ("Turtle") and the species of that kind. A
  // dive logged with Green Sea Turtle is not one logged with the group, so
  // the group alone would leave it out without a word.
  group('a word that lands on a group of animals (issue #5692)', () {
    NameEntry species(
      String id,
      String label, {
      bool isGroup = false,
      int rank = 0,
    }) => NameEntry(
      subject: QuerySubject.species,
      label: label,
      ids: [id],
      target: NameTarget.speciesId,
      rank: rank,
      primary: true,
      isGroup: isGroup,
    );
    final turtle = species('g-turtle', 'Turtle', isGroup: true);
    final animals = NameIndex([
      species('green', 'Green Sea Turtle'),
      species('hawksbill', 'Hawksbill Turtle'),
      species('loggerhead', 'Loggerhead Turtle'),
      species('flatback', 'Flatback Turtle'),
      species('ridley', 'Olive Ridley Turtle'),
      turtle,
      species('g-sponge', 'Sponge', isGroup: true),
    ]);

    ExploreCompilation ask(String text, {String? identity}) =>
        ExploreCompiler.compile(
          ParsedQuery(
            subject: ParsedSubject.dives,
            mentions: [
              QueryMention(
                kind: MentionKind.species,
                text: text,
                identity: identity,
              ),
            ],
          ),
          ExploreCompilerContext(
            units: units,
            names: animals,
            now: DateTime(2026, 9, 28),
          ),
        );

    test('asks which was meant, the group first', () {
      final asked = ask('turtles');
      expect(asked.query, isNull);
      expect(asked.chips, isEmpty);
      final candidates = asked.unresolved.single.candidates
          .map((e) => e.label)
          .toList();
      expect(candidates, hasLength(5));
      expect(candidates.first, 'Turtle');
      expect(candidates.toSet(), hasLength(5));
      expect(candidates, contains('Hawksbill Turtle'));
    });

    test('takes the group the diver picked', () {
      final picked = ask('turtles', identity: turtle.identity);
      expect(picked.unresolved, isEmpty);
      expect(
        (picked.chips.single.payload as MentionChip).entry.label,
        'Turtle',
      );
    });

    test('takes the group at once when no species is close', () {
      final sponge = ask('sponge');
      expect(sponge.unresolved, isEmpty);
      expect(
        (sponge.chips.single.payload as MentionChip).entry.label,
        'Sponge',
      );
    });

    test('takes a species named in full at once', () {
      final green = ask('green sea turtle');
      expect(green.unresolved, isEmpty);
      expect(
        (green.chips.single.payload as MentionChip).entry.label,
        'Green Sea Turtle',
      );
    });
  });
}
