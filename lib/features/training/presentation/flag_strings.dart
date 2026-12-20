import 'package:submersion/features/training/domain/flag_catalogue.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// An entry's words: its name, what it means, and where that meaning applies
/// (null for an entry that means the same everywhere).
typedef FlagText = ({String name, String means, String? where});

/// [entry]'s words in [l10n]'s language. Every catalogue id has an arm; an
/// unknown id is a programming error.
FlagText flagText(AppLocalizations l10n, FlagEntry entry) => switch (entry.id) {
  'alpha' => (
    name: l10n.training_flags_alpha_name,
    means: l10n.training_flags_alpha_means,
    where: null,
  ),
  'diver_down' => (
    name: l10n.training_flags_diverDown_name,
    means: l10n.training_flags_diverDown_means,
    where: l10n.training_flags_diverDown_where,
  ),
  'day_shape' => (
    name: l10n.training_flags_dayShape_name,
    means: l10n.training_flags_dayShape_means,
    where: null,
  ),
  'night_lights' => (
    name: l10n.training_flags_nightLights_name,
    means: l10n.training_flags_nightLights_means,
    where: null,
  ),
  'oscar' => (
    name: l10n.training_flags_oscar_name,
    means: l10n.training_flags_oscar_means,
    where: null,
  ),
  'victor' => (
    name: l10n.training_flags_victor_name,
    means: l10n.training_flags_victor_means,
    where: null,
  ),
  'whiskey' => (
    name: l10n.training_flags_whiskey_name,
    means: l10n.training_flags_whiskey_means,
    where: null,
  ),
  'november_charlie' => (
    name: l10n.training_flags_novemberCharlie_name,
    means: l10n.training_flags_novemberCharlie_means,
    where: null,
  ),
  'beach_red_yellow' => (
    name: l10n.training_flags_beachRedYellow_name,
    means: l10n.training_flags_beachRedYellow_means,
    where: l10n.training_flags_beachRedYellow_where,
  ),
  'beach_red' => (
    name: l10n.training_flags_beachRed_name,
    means: l10n.training_flags_beachRed_means,
    where: l10n.training_flags_beachRed_where,
  ),
  'beach_double_red' => (
    name: l10n.training_flags_beachDoubleRed_name,
    means: l10n.training_flags_beachDoubleRed_means,
    where: l10n.training_flags_beachDoubleRed_where,
  ),
  'beach_yellow' => (
    name: l10n.training_flags_beachYellow_name,
    means: l10n.training_flags_beachYellow_means,
    where: l10n.training_flags_beachYellow_where,
  ),
  'beach_chequered' => (
    name: l10n.training_flags_beachChequered_name,
    means: l10n.training_flags_beachChequered_means,
    where: l10n.training_flags_beachChequered_where,
  ),
  'beach_purple' => (
    name: l10n.training_flags_beachPurple_name,
    means: l10n.training_flags_beachPurple_means,
    where: l10n.training_flags_beachPurple_where,
  ),
  _ => throw ArgumentError.value(entry.id, 'entry', 'Not in the catalogue'),
};

/// [group]'s heading.
String flagGroupTitle(AppLocalizations l10n, FlagGroup group) =>
    switch (group) {
      FlagGroup.diveFlags => l10n.training_flags_group_diveFlags,
      FlagGroup.boatSignals => l10n.training_flags_group_boatSignals,
      FlagGroup.codeFlags => l10n.training_flags_group_codeFlags,
      FlagGroup.beachFlags => l10n.training_flags_group_beachFlags,
    };
