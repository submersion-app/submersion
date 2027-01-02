import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';

/// One dive to switch, and the source that becomes its primary.
typedef PrimarySourceSwitch = ({String diveId, String sourceId});

/// A dive computer that several selected dives can take as their primary data
/// source (issue #6318), and what choosing it does to the selection.
class PrimarySourceChoice {
  const PrimarySourceChoice({
    required this.computerId,
    required this.source,
    required this.switches,
    required this.alreadyPrimary,
    required this.withoutData,
  });

  final String computerId;

  /// One of the computer's sources, to name the computer by.
  final DiveDataSource source;

  /// The dives choosing it switches. Never empty.
  final List<PrimarySourceSwitch> switches;

  /// Selected dives skipped because the computer is their primary already.
  final int alreadyPrimary;

  /// Selected dives skipped because it recorded nothing on them.
  final int withoutData;
}

/// The computers [diveIds] can switch to, the one that switches the most
/// dives first. A computer that is already the primary on every dive it has
/// data for would change nothing and is left out.
///
/// [sourcesByDive] holds each dive's sources, primary first and then oldest,
/// so of two sources of one computer (a combined dive's halves) the older is
/// promoted, and the switch takes the other with it. A source without a computer cannot be told apart from another
/// file's across dives, so it is not offered.
///
/// [shownByDive] names the computer a dive shows although none of its sources
/// is primary, as a Combine leaves it: that one counts as its primary.
List<PrimarySourceChoice> primarySourceChoices(
  Set<String> diveIds,
  Map<String, List<DiveDataSource>> sourcesByDive, {
  Map<String, String> shownByDive = const {},
}) {
  final named = <String, DiveDataSource>{};
  final switches = <String, List<PrimarySourceSwitch>>{};
  final already = <String, int>{};
  for (final diveId in diveIds) {
    final firstByComputer = <String, DiveDataSource>{};
    for (final source in sourcesByDive[diveId] ?? const <DiveDataSource>[]) {
      final computerId = source.computerId;
      if (computerId == null) continue;
      firstByComputer.putIfAbsent(computerId, () => source);
    }
    for (final MapEntry(key: computerId, value: source)
        in firstByComputer.entries) {
      named.putIfAbsent(computerId, () => source);
      if (source.isPrimary || shownByDive[diveId] == computerId) {
        already[computerId] = (already[computerId] ?? 0) + 1;
      } else {
        (switches[computerId] ??= []).add((
          diveId: diveId,
          sourceId: source.id,
        ));
      }
    }
  }
  final choices = [
    for (final MapEntry(key: computerId, value: dives) in switches.entries)
      PrimarySourceChoice(
        computerId: computerId,
        source: named[computerId]!,
        switches: List.unmodifiable(dives),
        alreadyPrimary: already[computerId] ?? 0,
        withoutData: diveIds.length - dives.length - (already[computerId] ?? 0),
      ),
  ];
  return choices..sort((a, b) {
    final bySize = b.switches.length.compareTo(a.switches.length);
    return bySize != 0 ? bySize : a.computerId.compareTo(b.computerId);
  });
}
