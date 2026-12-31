import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A signal's words: its name, how to make it, and what it means.
typedef SignalText = ({String name, String how, String means});

/// [entry]'s words in [l10n]'s language. Every catalogue id has an arm; an
/// unknown id is a programming error.
SignalText signalText(AppLocalizations l10n, SignalEntry entry) =>
    switch (entry.id) {
      'ok' => (
        name: l10n.training_signals_ok_name,
        how: l10n.training_signals_ok_how,
        means: l10n.training_signals_ok_means,
      ),
      'problem' => (
        name: l10n.training_signals_problem_name,
        how: l10n.training_signals_problem_how,
        means: l10n.training_signals_problem_means,
      ),
      'up' => (
        name: l10n.training_signals_up_name,
        how: l10n.training_signals_up_how,
        means: l10n.training_signals_up_means,
      ),
      'down' => (
        name: l10n.training_signals_down_name,
        how: l10n.training_signals_down_how,
        means: l10n.training_signals_down_means,
      ),
      'stop' => (
        name: l10n.training_signals_stop_name,
        how: l10n.training_signals_stop_how,
        means: l10n.training_signals_stop_means,
      ),
      'slow_down' => (
        name: l10n.training_signals_slowDown_name,
        how: l10n.training_signals_slowDown_how,
        means: l10n.training_signals_slowDown_means,
      ),
      'level_off' => (
        name: l10n.training_signals_levelOff_name,
        how: l10n.training_signals_levelOff_how,
        means: l10n.training_signals_levelOff_means,
      ),
      'low_on_air' => (
        name: l10n.training_signals_lowOnAir_name,
        how: l10n.training_signals_lowOnAir_how,
        means: l10n.training_signals_lowOnAir_means,
      ),
      'out_of_air' => (
        name: l10n.training_signals_outOfAir_name,
        how: l10n.training_signals_outOfAir_how,
        means: l10n.training_signals_outOfAir_means,
      ),
      'share_air' => (
        name: l10n.training_signals_shareAir_name,
        how: l10n.training_signals_shareAir_how,
        means: l10n.training_signals_shareAir_means,
      ),
      'check_gas' => (
        name: l10n.training_signals_checkGas_name,
        how: l10n.training_signals_checkGas_how,
        means: l10n.training_signals_checkGas_means,
      ),
      'stay_together' => (
        name: l10n.training_signals_stayTogether_name,
        how: l10n.training_signals_stayTogether_how,
        means: l10n.training_signals_stayTogether_means,
      ),
      'follow_me' => (
        name: l10n.training_signals_followMe_name,
        how: l10n.training_signals_followMe_how,
        means: l10n.training_signals_followMe_means,
      ),
      'look' => (
        name: l10n.training_signals_look_name,
        how: l10n.training_signals_look_how,
        means: l10n.training_signals_look_means,
      ),
      'turn_around' => (
        name: l10n.training_signals_turnAround_name,
        how: l10n.training_signals_turnAround_how,
        means: l10n.training_signals_turnAround_means,
      ),
      'ear_problem' => (
        name: l10n.training_signals_earProblem_name,
        how: l10n.training_signals_earProblem_how,
        means: l10n.training_signals_earProblem_means,
      ),
      'cramp' => (
        name: l10n.training_signals_cramp_name,
        how: l10n.training_signals_cramp_how,
        means: l10n.training_signals_cramp_means,
      ),
      'cold' => (
        name: l10n.training_signals_cold_name,
        how: l10n.training_signals_cold_how,
        means: l10n.training_signals_cold_means,
      ),
      'dizzy' => (
        name: l10n.training_signals_dizzy_name,
        how: l10n.training_signals_dizzy_how,
        means: l10n.training_signals_dizzy_means,
      ),
      'surface_ok_head' => (
        name: l10n.training_signals_surfaceOkHead_name,
        how: l10n.training_signals_surfaceOkHead_how,
        means: l10n.training_signals_surfaceOkHead_means,
      ),
      'surface_ok_arms' => (
        name: l10n.training_signals_surfaceOkArms_name,
        how: l10n.training_signals_surfaceOkArms_how,
        means: l10n.training_signals_surfaceOkArms_means,
      ),
      'surface_distress' => (
        name: l10n.training_signals_surfaceDistress_name,
        how: l10n.training_signals_surfaceDistress_how,
        means: l10n.training_signals_surfaceDistress_means,
      ),
      'light_ok' => (
        name: l10n.training_signals_lightOk_name,
        how: l10n.training_signals_lightOk_how,
        means: l10n.training_signals_lightOk_means,
      ),
      'light_attention' => (
        name: l10n.training_signals_lightAttention_name,
        how: l10n.training_signals_lightAttention_how,
        means: l10n.training_signals_lightAttention_means,
      ),
      'light_emergency' => (
        name: l10n.training_signals_lightEmergency_name,
        how: l10n.training_signals_lightEmergency_how,
        means: l10n.training_signals_lightEmergency_means,
      ),
      _ => throw ArgumentError.value(entry.id, 'entry', 'Unknown signal'),
    };

/// [group]'s section heading in [l10n]'s language.
String signalGroupTitle(AppLocalizations l10n, SignalGroup group) =>
    switch (group) {
      SignalGroup.basics => l10n.training_signals_group_basics,
      SignalGroup.air => l10n.training_signals_group_air,
      SignalGroup.buddy => l10n.training_signals_group_buddy,
      SignalGroup.problems => l10n.training_signals_group_problems,
      SignalGroup.surface => l10n.training_signals_group_surface,
      SignalGroup.light => l10n.training_signals_group_light,
    };
