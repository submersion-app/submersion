import 'dart:convert';

import 'package:submersion/features/equipment/domain/entities/overdue_service_entry.dart';

/// The JSON kept in `pre_dive_session_items.overdue_services`.
///
/// Null in, null out: "no frozen snapshot" (pending, or not passed by the
/// caller) stays represented as a SQL NULL rather than an empty JSON array,
/// so it stays distinguishable from "resolved with nothing overdue".
String? encodeOverdueServices(List<OverdueServiceEntry>? entries) =>
    entries == null
    ? null
    : jsonEncode(entries.map((e) => e.toJson()).toList());

List<OverdueServiceEntry>? decodeOverdueServices(String? raw) {
  if (raw == null) return null;
  final decoded = jsonDecode(raw) as List;
  return decoded
      .map((e) => OverdueServiceEntry.fromJson(e as Map<String, dynamic>))
      .toList();
}
