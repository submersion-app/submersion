import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_water_temp_fill.dart';

/// The water temperature a dive takes when [source] becomes the recording it
/// shows (a promotion, a split or an uncombine), falling back to
/// [diveRow]'s. A reading outside the plausible window is a sensor glitch,
/// which a download keeps on the source row only, so it never reaches the
/// dive here either.
double? carriedWaterTemp(DiveDataSourcesData source, Dive diveRow) {
  final temp = source.waterTemp;
  return temp != null && isPlausibleWaterTemp(temp) ? temp : diveRow.waterTemp;
}

/// The oxygen exposure a dive takes when [source] becomes the recording it
/// shows: the CNS at the end and the OTU dose go as one pair, as a download
/// writes both, so a dive never holds one computer's CNS beside another's
/// dose (issue #1798). A source reporting either gives both, a missing one
/// cleared; a source reporting neither leaves [diveRow]'s pair.
({Value<double?> cnsEnd, Value<double?> otu}) carriedExposure(
  DiveDataSourcesData source,
  Dive diveRow,
) => source.cns != null || source.otu != null
    ? (cnsEnd: Value(source.cns), otu: Value(source.otu))
    : (cnsEnd: Value(diveRow.cnsEnd), otu: Value(diveRow.otu));

/// The deco settings a dive takes when [source] becomes the recording it
/// shows. They go as one set, as a download and a re-parse write them, so a
/// dive never holds one computer's gradient factors beside another's
/// algorithm. A source reporting any of them gives all of them, and the
/// conservatism, which a source row does not store, is cleared: it was the
/// departing computer's. A source reporting none leaves [diveRow]'s set
/// whole.
({
  Value<String?> algorithm,
  Value<int?> gfLow,
  Value<int?> gfHigh,
  Value<int?> conservatism,
})
carriedDecoSettings(DiveDataSourcesData source, Dive diveRow) {
  final reports =
      source.decoAlgorithm != null ||
      source.gradientFactorLow != null ||
      source.gradientFactorHigh != null;
  return reports
      ? (
          algorithm: Value(source.decoAlgorithm),
          gfLow: Value(source.gradientFactorLow),
          gfHigh: Value(source.gradientFactorHigh),
          conservatism: const Value(null),
        )
      : (
          algorithm: Value(diveRow.decoAlgorithm),
          gfLow: Value(diveRow.gradientFactorLow),
          gfHigh: Value(diveRow.gradientFactorHigh),
          conservatism: Value(diveRow.decoConservatism),
        );
}
