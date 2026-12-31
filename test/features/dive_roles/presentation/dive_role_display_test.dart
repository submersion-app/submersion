import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  test('every built-in role id has a localized name in every locale', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final id in DiveRole.builtInIds) {
        expect(builtInDiveRoleName(l10n, id), isNotNull, reason: '$locale $id');
      }
    }
  });

  test('Other Diver reads "Other Diver" in English', () {
    expect(builtInDiveRoleName(en, DiveRole.otherDiverId), 'Other Diver');
  });
}
