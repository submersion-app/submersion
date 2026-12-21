import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The texts that say what File Import reads, in [l10n]'s language
/// (issue #5945).
///
/// A device that cannot open SQLite files (the web app, see
/// [DeviceCapabilities.sqliteImport]) names only the file formats, since the
/// MacDive, Diving Log, DiveMate and Shearwater Cloud logbooks are databases
/// it reports as not supported when one is picked.
class ImportFormatsText {
  const ImportFormatsText(this.l10n, {required this.readsDatabases});

  final AppLocalizations l10n;

  /// [DeviceCapabilities.sqliteImport] of this device.
  final bool readsDatabases;

  /// The Import row's subtitle in the Transfer list.
  String get transferSectionSubtitle => readsDatabases
      ? l10n.transfer_section_importSubtitle
      : l10n.transfer_section_importSubtitleWeb;

  /// The File Import row's subtitle on the Transfer page.
  String get transferSubtitle => readsDatabases
      ? l10n.transfer_import_fileImportSubtitle
      : l10n.transfer_import_fileImportSubtitleWeb;

  /// The About File Import card on the Transfer page.
  String get transferAbout => readsDatabases
      ? l10n.transfer_import_aboutContent
      : l10n.transfer_import_aboutContentWeb;

  /// The line under the title on the wizard's file selection step.
  String get fileSelection => readsDatabases
      ? l10n.universalImport_description_supportedFormats
      : l10n.universalImport_description_supportedFormatsWeb;
}
