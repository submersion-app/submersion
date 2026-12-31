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

/// The inland types that stay cut off from the sea when their water is salt
/// or brackish, as a cenote's near the coast often is. A river or a spring
/// may open into it.
const _enclosedInSaltWater = {'lake', 'quarry', 'cenote', 'pool'};

/// Whether a site of these types is cut off from any open water beside it. A
/// fresh-water lake is not: it may be a great one, with waves of its own.
bool isEnclosedWater(WaterType? recorded, Iterable<String> typeIds) =>
    switch (recorded) {
      WaterType.salt ||
      WaterType.brackish => typeIds.any(_enclosedInSaltWater.contains),
      WaterType.fresh || null =>
        typeIds.any(kInlandSiteTypeIds.contains) && !typeIds.contains('lake'),
    };
