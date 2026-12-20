import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How a node of an overhead route reads (issue #5534): the entrance, a
/// bend, the end of the way in, the end of a side passage, or the
/// junction's own name.
String overheadNodeName(AppLocalizations l10n, String node) {
  if (node == overheadEntranceNode) return l10n.plannerOverhead_sketch_entrance;
  if (node == overheadWayInEndNode) return l10n.plannerOverhead_node_wayInEnd;
  if (node.startsWith(overheadBendNodePrefix)) {
    return l10n.plannerOverhead_marker_bend;
  }
  // Every other name the route gives itself starts with a NUL character,
  // which no label the diver types holds: the end of a side passage, named
  // after the end of the way in with a number.
  if (node.startsWith('\u0000')) return l10n.plannerOverhead_node_sideEnd;
  return node;
}

/// How [passage] reads: its number in the route and the nodes it joins,
/// in the direction it was first swum.
String overheadPassageName(AppLocalizations l10n, RoutePassage passage) =>
    overheadPassageLabel(
      l10n,
      index: passage.index,
      fromNode: passage.fromNode,
      toNode: passage.toNode,
    );

/// How the passage at [index] of the route, from [fromNode] to [toNode],
/// reads.
String overheadPassageLabel(
  AppLocalizations l10n, {
  required int index,
  required String fromNode,
  required String toNode,
}) => l10n.plannerOverhead_passageName(
  '${index + 1}',
  overheadNodeName(l10n, fromNode),
  overheadNodeName(l10n, toNode),
);
