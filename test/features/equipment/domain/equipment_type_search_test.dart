import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_synonyms.dart';
import 'package:submersion/features/equipment/domain/services/equipment_type_search.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Search in the equipment type picker (#5248).
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));
  final fr = lookupAppLocalizations(const Locale('fr'));

  String english(EquipmentType t) => t.localizedName(en);

  List<EquipmentType> search(String query, AppLocalizations l10n) =>
      searchEquipmentTypes(
        query,
        label: (t) => t.localizedName(l10n),
        englishLabel: english,
      );

  group('synonyms', () {
    test('no synonym belongs to more than one type', () {
      final owner = <String, EquipmentType>{};
      kEquipmentTypeSynonyms.forEach((type, synonyms) {
        for (final synonym in synonyms) {
          final key = textSortKey(synonym);
          final previous = owner[key];
          expect(
            previous == null || previous == type,
            isTrue,
            reason: '"$synonym" is listed for $previous and $type',
          );
          owner[key] = type;
        }
      });
    });

    test('no synonym is another type\'s English name', () {
      kEquipmentTypeSynonyms.forEach((type, synonyms) {
        for (final synonym in synonyms) {
          for (final other in EquipmentType.values) {
            if (other == type) continue;
            expect(
              textSortKey(synonym),
              isNot(textSortKey(english(other))),
              reason: '"$synonym" of $type names $other',
            );
          }
        }
      });
    });

    test('no synonym is blank', () {
      for (final synonyms in kEquipmentTypeSynonyms.values) {
        for (final synonym in synonyms) {
          expect(synonym.trim(), isNotEmpty);
        }
      }
    });
  });

  group('searchEquipmentTypes', () {
    test('a blank query finds nothing', () {
      expect(search('', en), isEmpty);
      expect(search('   ', en), isEmpty);
    });

    test('matches the localized name ignoring case and accents', () {
      expect(search('EMETTEUR', fr), contains(EquipmentType.transmitter));
      expect(search('flaschenband', de), [EquipmentType.tankBand]);
    });

    test('always matches the English name', () {
      expect(search('strobe', de), contains(EquipmentType.strobe));
      expect(search('cylinder band', fr), [EquipmentType.tankBand]);
    });

    test('matches synonyms', () {
      expect(search('SPG', en), [EquipmentType.instrument]);
      expect(search('cam band', en), [EquipmentType.tankBand]);
      expect(search('scooter', de), [EquipmentType.dpv]);
      expect(search('pressure gauge', en), [EquipmentType.instrument]);
    });

    test('English names and synonyms match only at the start of a word', () {
      // "Arm / Clamp" contains "lamp" but no word of it starts with it.
      expect(search('lamp', de), isNot(contains(EquipmentType.armClamp)));
      expect(search('clamp', de), contains(EquipmentType.armClamp));
      // "flashlight" for Light.
      expect(search('ashlight', de), isEmpty);
      // A word inside a synonym still counts: "band" in "cam band".
      expect(search('band', en), contains(EquipmentType.tankBand));
    });

    test('a localized name still matches inside a word', () {
      // German "Videolampe" contains "lampe" mid-word.
      expect(search('lampe', de), contains(EquipmentType.videoLight));
    });

    test('word-start matches come before inner matches', () {
      final hits = search('light', en);
      expect(hits.take(2), [EquipmentType.light, EquipmentType.videoLight]);
    });

    test('results within a tier are alphabetical by localized name', () {
      final hits = search('stage', en);
      expect(hits, [EquipmentType.firstStage, EquipmentType.secondStage]);
    });

    test('collapses repeated whitespace in the query', () {
      expect(search('  cylinder    band ', en), [EquipmentType.tankBand]);
    });

    test('an unknown term finds nothing', () {
      expect(search('xyzzy', en), isEmpty);
    });
  });
}
