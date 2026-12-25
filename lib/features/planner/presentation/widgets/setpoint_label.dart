import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [setpointBar] as the planner prints a setpoint: to the tenth, or to the
/// hundredth when it is set that finely.
String formatSetpoint(double setpointBar) {
  final tenths = setpointBar * 10;
  final onTenth = (tenths - tenths.round()).abs() < 1e-6;
  return formatFixedForDisplay(setpointBar, onTenth ? 1 : 2);
}

/// The label of a setpoint change (#6017), "SP 1.3", on the chart's flag and
/// the runtime table's line.
String setpointFlagLabel(AppLocalizations l10n, double setpointBar) =>
    l10n.plannerCanvas_setpointFlag(formatSetpoint(setpointBar));
