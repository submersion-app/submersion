import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  group('trimVerdictLines (#5976)', () {
    final l10n = AppLocalizationsEn();
    final lines = trimVerdictLines(l10n).toList();

    test('gives every pitch, alone and with every roll', () {
      expect(
        lines,
        hasLength(TrimVerdict.values.length * RollVerdict.values.length),
      );
      for (final pitch in TrimVerdict.values) {
        expect(lines, contains(pitch.label(l10n)));
        for (final roll in RollVerdict.values) {
          final phrase = roll.phrase(l10n);
          if (phrase == null) continue;
          expect(
            lines,
            contains(l10n.trim_verdictLine(pitch.label(l10n), phrase)),
          );
        }
      }
    });

    test('includes the longest line a verdict can read', () {
      expect(lines, contains('Slightly feet-heavy, rolls slightly right'));
    });
  });
}
