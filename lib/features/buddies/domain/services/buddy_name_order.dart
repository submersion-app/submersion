import 'package:submersion/features/buddies/domain/entities/buddy.dart';

/// Orders [a] and [b] by name with [compareText], and namesakes by their name
/// suffix, the one without a suffix first (issue #5795). Left tied, two
/// people called Ann could trade places between rebuilds, since a list sort
/// is not stable.
int compareBuddyNames(
  Buddy a,
  Buddy b,
  int Function(String a, String b) compareText,
) {
  final byName = compareText(a.name, b.name);
  if (byName != 0) return byName;
  return compareText(a.nameSuffix ?? '', b.nameSuffix ?? '');
}
