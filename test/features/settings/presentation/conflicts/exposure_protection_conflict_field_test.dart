import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/presentation/conflicts/catalogue/conflict_field_catalogue.dart';
import 'package:submersion/features/settings/presentation/conflicts/conflict_field.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A sync conflict over the exposure protection on a dive (issue #5144)
/// reads in the dive page's words.
void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  test('labels the column and each stored value', () {
    final field = conflictFieldFor('dives', 'exposureProtection');
    expect(field.label(l10n), l10n.diveLog_detail_label_exposureProtection);
    expect(field.kind, FieldKind.enumValue);
    expect(field.enumLabel!(l10n, 'semiDry'), 'Semi-dry');
    expect(field.enumLabel!(l10n, 'fromANewerPeer'), isNull);
  });
}
