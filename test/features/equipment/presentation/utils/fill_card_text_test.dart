import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/utils/fill_card_text.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/fill_cards.dart';

/// How a fill card reads in a list, a picker and on its page (issue #6093).
void main() {
  final l10n = AppLocalizationsEn();

  String left({int? capacity = 8, required int used}) => fillCardLeftText(
    l10n,
    FillCardUsage.of(fillCard(capacity: capacity), usedOnDives: used),
  );

  test('what is left', () {
    expect(left(used: 3), '5 of 8 left');
    expect(left(used: 8), 'Used up');
    expect(left(used: 9), 'Used up, 1 over');
    expect(left(capacity: null, used: 3), '3 used');
  });

  test('the expiry is mentioned from thirty days before', () {
    final today = DateTime(2026, 12, 25, 18);
    String? text(DateTime? expires) => fillCardExpiryText(
      l10n,
      expires,
      today: today,
      formatDate: (d) => '${d.day}.${d.month}',
    );
    expect(text(null), isNull);
    expect(text(DateTime(2027, 1, 25)), isNull);
    expect(text(DateTime(2027, 1, 24)), 'Expires in 30 days');
    expect(text(DateTime(2026, 12, 26)), 'Expires tomorrow');
    expect(text(DateTime(2026, 12, 25)), 'Expires today');
    expect(text(DateTime(2026, 12, 24)), 'Expired 24.12');
  });
}
