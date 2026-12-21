/// The order an import handles the [selected] equipment sets of [items] in
/// (#5944): each set after every set it includes, so a set is linked to,
/// and compared with, what those resolved to, whichever order the file
/// lists them in.
///
/// Sets that do not depend on each other keep the file's order. When only
/// sets that include each other in a cycle are left, the first of them in
/// the file goes next and its reference into the cycle stays unresolved.
List<int> equipmentSetImportOrder(
  List<Map<String, dynamic>> items,
  Set<int> selected, {
  required List<String> Function(Map<String, dynamic> set) includedRefsOf,
}) {
  final pending = [
    for (var i = 0; i < items.length; i++)
      if (selected.contains(i)) i,
  ];
  final indexByRef = <String, int>{};
  for (final i in pending) {
    if (items[i]['uddfId'] case final String ref) {
      indexByRef.putIfAbsent(ref, () => i);
    }
  }
  final done = <int>{};
  final order = <int>[];
  while (pending.isNotEmpty) {
    bool waitsOnNone(int i) => includedRefsOf(items[i]).every((ref) {
      final j = indexByRef[ref];
      return j == null || j == i || done.contains(j);
    });
    final ready = pending.where(waitsOnNone).toList();
    final next = ready.isEmpty ? [pending.first] : ready;
    order.addAll(next);
    done.addAll(next);
    pending.removeWhere(done.contains);
  }
  return order;
}
