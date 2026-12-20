import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A gas mix's name as a screen shows it (issue #5744).
///
/// [GasMix.name] is the stable English label: UDDF writes it into its mix
/// elements and gas switches carry it, so it must not change with the app
/// language. Screens and printed logs read this instead.
///
/// The same split as `builtInGasTemplateName`: "Air" is a word for a gas and
/// translates (de "Luft", nl "Lucht"), while "EAN32", "Tx 18/45" and "O2" are
/// international designations a diver reads off a cylinder sticker or an
/// analyser, and stay as they are in every language.
extension GasMixDisplay on GasMix {
  String localizedName(AppLocalizations l10n) =>
      isAir ? l10n.gas_air_displayName : name;
}
