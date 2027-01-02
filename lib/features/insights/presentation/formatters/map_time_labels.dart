import 'package:intl/intl.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [day] as the Insights map's time slider writes it: no finer than a step
/// of [size], so a year's step is not read as a claim about one day. A
/// whole date is in the diver's own date format.
String mapTimeLabel(
  DateTime day,
  MapTimeStepSize size,
  AppLocalizations l10n,
  UnitFormatter units,
) => switch (size) {
  MapTimeStepSize.day => units.formatDate(day),
  MapTimeStepSize.month ||
  MapTimeStepSize.quarter => DateFormat.yMMM(l10n.localeName).format(day),
  MapTimeStepSize.year => DateFormat.y(l10n.localeName).format(day),
};

/// Steps [first] to [last] of [track] as a stretch of time: one date when
/// both ends read the same.
String mapTimeStepsLabel(
  MapTimeTrack track,
  int first,
  int last,
  AppLocalizations l10n,
  UnitFormatter units,
) {
  final from = mapTimeLabel(
    track.stepStarts[first],
    track.stepSize,
    l10n,
    units,
  );
  final to = mapTimeLabel(track.stepEnd(last), track.stepSize, l10n, units);
  return from == to ? from : l10n.insights_map_card_yearRange(from, to);
}
