import 'package:submersion/core/database/saved_query_gas_class_repair.dart';

/// Issue #5510. A peer below v429, or a sync store written before it, can
/// hold a saved search the Refine sheet's old gas chips made: an O2 range on
/// any cylinder. Every inbound saved query row (payload, base file, adoption,
/// conflict) is rewritten to the dive's gas class once, as the v429 rung
/// rewrote this device's own rows. The sync stamp does not move: the sending
/// peer makes the same change when it upgrades.
///
/// Returns [data] itself when it is not a saved query or nothing changed.
Map<String, dynamic> withSavedQueryGasClass(
  String entityType,
  Map<String, dynamic> data,
) {
  if (entityType != 'savedQueries') return data;
  final json = data['queryJson'];
  final next = rewriteLegacyGasChipQueryJson(json);
  return identical(next, json) ? data : {...data, 'queryJson': next};
}
