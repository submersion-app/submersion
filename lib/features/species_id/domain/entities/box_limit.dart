/// The diver's limit on how many animals one photo or video frame yields,
/// in place of the installed pack's own `maxBoxes`. Each animal found is
/// one more crop and one more classifier run, so a higher limit finds more
/// of a crowded scene and takes longer. Null is the pack's own (issue
/// #5179).
library;

import 'package:collection/collection.dart';

/// The limits offered besides the pack's own, in order.
const List<int> boxLimitChoices = [4, 8, 12, 16, 24, 32];

/// The highest limit read back from storage: past it a stored value reads
/// as the pack's own.
const int maxBoxLimit = 32;

/// [stored] as a limit, or null (the pack's own) when unset or out of
/// range. A limit in range is kept even when it is no longer offered.
int? boxLimitFromStored(int? stored) =>
    stored != null && stored >= 1 && stored <= maxBoxLimit ? stored : null;

/// The limits to offer besides the pack's own default of [packLimit]: every
/// choice but that one, which the default already stands for, plus
/// [chosen] wherever it falls, so a limit stored earlier is always shown.
List<int> offeredBoxLimits({required int packLimit, required int? chosen}) {
  final offered = {
    for (final limit in boxLimitChoices)
      if (limit != packLimit) limit,
    ?chosen,
  };
  return offered.sorted((a, b) => a.compareTo(b));
}
