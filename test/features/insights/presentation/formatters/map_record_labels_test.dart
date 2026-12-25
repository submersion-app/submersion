import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  AppLocalizations l10n(String code) => lookupAppLocalizations(Locale(code));

  group('mapListJoin', () {
    test('joins with the language\'s own separator', () {
      expect(
        mapListJoin(l10n('en'), ['Coldest', 'Latest dive']),
        'Coldest, '
        'Latest dive',
      );
      // Japanese and Chinese do not use a Latin comma and space.
      expect(mapListJoin(l10n('ja'), ['a', 'b', 'c']), isNot(contains(', ')));
      expect(mapListJoin(l10n('zh'), ['a', 'b']), isNot(contains(', ')));
      expect(mapListJoin(l10n('ja'), ['a', 'b', 'c']), contains('a'));
    });

    test('one part is itself, and none is empty', () {
      expect(mapListJoin(l10n('en'), ['Coldest']), 'Coldest');
      expect(mapListJoin(l10n('en'), const []), '');
    });
  });
}
