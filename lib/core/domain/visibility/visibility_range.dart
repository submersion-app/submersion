import 'package:submersion/core/domain/ranges/metre_range.dart';

export 'package:submersion/core/domain/ranges/metre_range.dart';

/// The Insights key for a range that crosses a band edge on the diver's
/// current scale, so it belongs to no single band (issue #3226).
const visibilityRangeSpanningKey = 'range_spanning';

/// A visibility range (issue #3226). The shape is shared with swell height
/// (issue #5197), so it lives in [MetreRange].
typedef VisibilityRange = MetreRange;
