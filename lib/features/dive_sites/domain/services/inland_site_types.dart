import 'package:submersion/core/constants/enums.dart';

/// Site types that are not in the sea wherever they are.
///
/// A sea lookup by position reaches a few kilometres inland, to catch sites
/// recorded from a beach, so a site of one of these types that close to a
/// coast would be given the sea's name, or its waves.
const Set<String> kInlandSiteTypeIds = {
  'lake',
  'quarry',
  'river',
  'spring',
  'cenote',
  'pool',
};

/// The site's water type, or fresh water when none is recorded and one of
/// its types is inland. A recorded water type always stands.
WaterType? waterTypeOrInland(WaterType? recorded, Iterable<String> typeIds) =>
    recorded ??
    (typeIds.any(kInlandSiteTypeIds.contains) ? WaterType.fresh : null);
