import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Separator between an item's name and what tells it apart.
const String gearNameSeparator = ' · ';

/// The name a service alert shows for each item in [items], by item id
/// (issue #5622).
///
/// The diver's own identifier (the mark written on the item, issue #1549)
/// follows the name whenever it is set: the diver chose it to tell the item
/// apart. Otherwise an item whose name no other item shares keeps it. Items
/// that share a name (trimmed, case ignored) each take the first mark that
/// no namesake shares: the identifier, the serial number, then brand and
/// model. The rest are
/// numbered in creation order (`HP100 #1`, `HP100 #2`), skipping a number
/// another item already goes by. A number is a label, not a property of the
/// item: retiring an older namesake renumbers the ones after it, which is
/// why a serial or make, when there is one, comes first. No two items get
/// the same label: an item whose plain name reads like another item's label
/// is told apart as a namesake would be.
///
/// Pass every active item, not only those on screen: one due cylinder
/// among five named alike still needs telling apart.
Map<String, String> gearDisplayNames(Iterable<EquipmentItem> items) {
  final groups = <String, List<EquipmentItem>>{};
  for (final item in items) {
    groups.putIfAbsent(_key(item.name), () => []).add(item);
  }
  // Every name in use, so a number never repeats another item's name.
  final taken = groups.keys.toSet();
  final names = <String, String>{};
  // A unique name with an Identifier claims its label first, so no other
  // label can take it: the diver wrote that mark on the item.
  final claimed = <String>{};
  for (final group in groups.values) {
    if (group.length != 1) continue;
    final item = group.single;
    final mark = _identifier(item);
    if (mark == null) continue;
    final label = '${item.name.trim()}$gearNameSeparator$mark';
    if (claimed.add(_key(label))) names[item.id] = label;
  }
  taken.addAll(claimed);
  // Told apart like namesakes: every shared name, and a unique name that
  // reads the same as a label claimed above (an item named `HP100 · P1`
  // beside an `HP100` marked P1), so every label stays one item's.
  final toResolve = <List<EquipmentItem>>[];
  for (final group in groups.values) {
    if (group.length > 1) {
      toResolve.add(group);
      continue;
    }
    final item = group.single;
    if (names.containsKey(item.id)) continue;
    final name = item.name.trim();
    if (_identifier(item) == null && !claimed.contains(_key(name))) {
      names[item.id] = name;
    } else {
      toResolve.add(group);
    }
  }
  for (final group in toResolve) {
    final ordered = [...group]..sort(_byCreation);
    // Counted across all three fields together: an Identifier `P1` on one
    // namesake and a serial `P1` on another would otherwise both read as
    // unique and render the same label. A value an item repeats in its own
    // fields counts once.
    final counts = _counts(
      ordered.expand((item) => {for (final m in _marks(item)) _key(m)}),
    );
    var number = 0;
    for (final item in ordered) {
      final name = item.name.trim();
      String? label;
      for (final mark in _marks(item)) {
        final candidate = '$name$gearNameSeparator$mark';
        if (counts[_key(mark)] == 1 && !taken.contains(_key(candidate))) {
          label = candidate;
          break;
        }
      }
      while (label == null || taken.contains(_key(label))) {
        number++;
        label = '$name #$number';
      }
      taken.add(_key(label));
      names[item.id] = label;
    }
  }
  return names;
}

/// [item]'s alert name from [names], or its plain name when the map is
/// not loaded yet or does not hold it.
String gearDisplayName(EquipmentItem item, Map<String, String>? names) =>
    names?[item.id] ?? item.name;

/// [name] followed by the service type [kindName] that is due, as the
/// service panels show it; [name] alone when the type has no name.
String withServiceKind(String name, String kindName) {
  final kind = kindName.trim();
  return kind.isEmpty ? name : '$name$gearNameSeparator$kind';
}

String _key(String value) => value.trim().toLowerCase();

String? _identifier(EquipmentItem item) {
  final mark = item.identifier?.trim();
  return mark == null || mark.isEmpty ? null : mark;
}

/// [item]'s marks in the order they are tried: Identifier, serial, make.
List<String> _marks(EquipmentItem item) => [
  ?_identifier(item),
  ?_serial(item),
  ?_make(item),
];

String? _serial(EquipmentItem item) {
  final serial = item.serialNumber?.trim();
  return serial == null || serial.isEmpty ? null : serial;
}

/// Brand and model, or null when neither is set.
String? _make(EquipmentItem item) {
  final parts = [
    for (final part in [item.brand, item.model])
      if (part != null && part.trim().isNotEmpty) part.trim(),
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

Map<String, int> _counts(Iterable<String> keys) {
  final counts = <String, int>{};
  for (final key in keys) {
    counts.update(key, (n) => n + 1, ifAbsent: () => 1);
  }
  return counts;
}

/// Oldest first; items with no creation time after those with one; ties
/// by id, so the order is the same on every read.
int _byCreation(EquipmentItem a, EquipmentItem b) {
  final ac = a.createdAt;
  final bc = b.createdAt;
  if (ac != null && bc != null) {
    final c = ac.compareTo(bc);
    if (c != 0) return c;
  } else if (ac != null) {
    return -1;
  } else if (bc != null) {
    return 1;
  }
  return a.id.compareTo(b.id);
}
