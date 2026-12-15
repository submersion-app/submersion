import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;

/// A fill in a line: its mix, and its pressure in the diver's unit when it
/// has one. A fill logged without a pressure shows no placeholder for it.
String fillSummary(
  AppLocalizations l10n,
  GasMix mix,
  double? pressureBar,
  UnitFormatter units,
) => [
  mix.localizedName(l10n),
  if (pressureBar != null) units.formatPressure(pressureBar),
].join(' · ');
