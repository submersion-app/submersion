import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// An import source whose name the screens can show in the diver's language.
///
/// `ImportSourceAdapter.displayName` stays as written: it is stored as the
/// change log label and the rule source label, where a name translated at
/// import time would keep that language after the diver switches the app's
/// language (issue #5945).
abstract interface class LocalizedImportTitle {
  String localizedTitle(AppLocalizations l10n);
}

/// The name to show for [adapter] on screen: its translated title when it
/// has one, otherwise its display name.
String importWizardTitle(ImportSourceAdapter adapter, AppLocalizations l10n) =>
    adapter is LocalizedImportTitle
    ? (adapter as LocalizedImportTitle).localizedTitle(l10n)
    : adapter.displayName;
