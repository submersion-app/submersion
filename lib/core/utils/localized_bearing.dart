import 'package:submersion/l10n/arb/app_localizations.dart';

/// The nearest of the eight compass points to [degrees], as the language of
/// [l10n] abbreviates it.
String compassPoint(AppLocalizations l10n, double degrees) =>
    switch ((degrees / 45).round() % 8) {
      0 => l10n.siteWeather_dir_n,
      1 => l10n.siteWeather_dir_ne,
      2 => l10n.siteWeather_dir_e,
      3 => l10n.siteWeather_dir_se,
      4 => l10n.siteWeather_dir_s,
      5 => l10n.siteWeather_dir_sw,
      6 => l10n.siteWeather_dir_w,
      _ => l10n.siteWeather_dir_nw,
    };

/// A bearing as zero-padded degrees and compass point, e.g. "042° NE"; just
/// short of a full turn it is "000° N", never 360.
String localizedBearing(AppLocalizations l10n, double degrees) {
  final whole = (degrees.round() % 360).toString().padLeft(3, '0');
  return '$whole° ${compassPoint(l10n, degrees)}';
}
