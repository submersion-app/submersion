import 'package:submersion/l10n/arb/app_localizations.dart';

/// The cards of the diver passport that can be edited in place, in page
/// order. Each certification is edited on its own page, so its lists have
/// none.
///
/// A value's name is the card's id. It is stored in the History label of
/// every sitting that changed the card, so it must never be renamed.
enum PassportCardId { header, personalInfo }

/// What each card of the passport is called.
extension PassportCardIdNames on PassportCardId {
  /// The card's title, also its name in History. The header is named by its
  /// record's kind, as History names the record.
  String localizedDisplayName(AppLocalizations l) => switch (this) {
    PassportCardId.header => l.settings_conflict_ref_diver,
    PassportCardId.personalInfo => l.settings_profileHub_personalInfo,
  };
}
