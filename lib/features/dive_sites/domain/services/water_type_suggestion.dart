import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';

/// A water type worked out for a site, and whether it is sure enough to be
/// written without the diver seeing it first (issue #6387).
typedef WaterTypeSuggestion = ({WaterType type, bool certain});

/// Site types that are fresh water unless the position says otherwise.
const Set<String> _freshByType = {'lake', 'quarry', 'river'};

/// Site types that no water around them speaks for: a cenote near the coast
/// may be fresh, brackish or salt, and a pool is whatever it was filled
/// with.
const Set<String> _unknownByType = {'cenote', 'spring', 'pool'};

/// The water type to suggest for a site with [typeIds] where the position
/// gave [evidence], or null when neither says enough.
///
/// A tagged feature on OpenStreetMap speaks first, then an inland site
/// type, then the sea: the sea table reaches a few kilometres inland, so a
/// quarry by the coast is in reach of it. A feature only near a quarry is
/// other water than the quarry's own. Certain only as the evidence is
/// ([WaterEvidence.isCertain]), and never from the site type alone, as some
/// lakes are salt.
WaterTypeSuggestion? suggestWaterType(
  WaterEvidence? evidence,
  Iterable<String> typeIds,
) {
  final types = typeIds.toSet();
  if (types.any(_unknownByType.contains)) return null;
  final found = evidence?.type;
  if (evidence != null &&
      !evidence.isSea &&
      found != null &&
      (evidence.contained || !types.contains('quarry'))) {
    return (type: found, certain: evidence.isCertain);
  }
  if (types.any(_freshByType.contains)) {
    // A river by the sea may be its estuary.
    if (evidence != null && evidence.isSea && types.contains('river')) {
      return null;
    }
    return (type: WaterType.fresh, certain: false);
  }
  if (evidence == null || found == null) return null;
  return (type: found, certain: evidence.isCertain);
}
