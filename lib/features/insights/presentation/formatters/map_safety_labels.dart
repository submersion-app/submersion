import 'package:flutter/painting.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The tone of a near-miss mark for the worst severity at its site, light
/// to dark. Severity is always also written in the legend and the card.
Color incidentTone(IncidentSeverity severity) => switch (severity) {
  IncidentSeverity.minor => MapDataColors.incidentsMinor,
  IncidentSeverity.moderate => MapDataColors.incidentsModerate,
  IncidentSeverity.serious => MapDataColors.incidentsSerious,
};

/// The tone of a safety finding count for its worst severity: muted, as
/// findings are drawn everywhere in the app. Not alarm colours.
Color findingTone(SafetySeverity severity) => switch (severity) {
  SafetySeverity.info => MapDataColors.findingsInfo,
  SafetySeverity.caution => MapDataColors.findingsCaution,
  SafetySeverity.significant => MapDataColors.findingsSignificant,
};

/// A finding severity's name.
String findingSeverityLabel(AppLocalizations l10n, SafetySeverity severity) =>
    switch (severity) {
      SafetySeverity.info => l10n.enum_safetySeverity_info,
      SafetySeverity.caution => l10n.enum_safetySeverity_caution,
      SafetySeverity.significant => l10n.enum_safetySeverity_significant,
    };
