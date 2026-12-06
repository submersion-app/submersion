import 'package:submersion/core/constants/enums.dart';

/// The built-in agency a custom agency named [customName] duplicates, or
/// null (issue #1648). Same rule as the name check that refuses a new custom
/// agency named like a built-in: the display name or the enum name, trimmed,
/// in any case. [CertificationAgency.other] is never a match: a custom agency
/// called "Other" is not the catch-all.
CertificationAgency? builtInMatching(String customName) {
  final lower = customName.trim().toLowerCase();
  if (lower.isEmpty) return null;
  for (final a in CertificationAgency.values) {
    if (a == CertificationAgency.other) continue;
    if (a.displayName.toLowerCase() == lower || a.name.toLowerCase() == lower) {
      return a;
    }
  }
  return null;
}
