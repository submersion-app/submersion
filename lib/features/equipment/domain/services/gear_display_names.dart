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
/// why a serial or make, when there is one, comes first.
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
  for (final group in groups.values) {
    if (group.length == 1) {
      final item = group.single;
      final mark = _identifier(item);
      names[item.id] = mark == null
          ? item.name.trim()
          : '${item.name.trim()}$gearNameSeparator$mark';
      continue;
    }
    final ordered = [...group]..sort(_byCreation);
    final marks = _counts(ordered.map(_identifier));
    final serials = _counts(ordered.map(_serial));
    final makes = _counts(ordered.map(_make));
    var number = 0;
    for (final item in ordered) {
      final name = item.name.trim();
      final mark = _identifier(item);
      final serial = _serial(item);
      final make = _make(item);
      if (mark != null && marks[_key(mark)] == 1) {
        names[item.id] = '$name$gearNameSeparator$mark';
      } else if (serial != null && serials[_key(serial)] == 1) {
        names[item.id] = '$name$gearNameSeparator$serial';
      } else if (make != null && makes[_key(make)] == 1) {
        names[item.id] = '$name$gearNameSeparator$make';
      } else {
        String label;
        do {
          number++;
          label = '$name #$number';
        } while (taken.contains(_key(label)));
        taken.add(_key(label));
        names[item.id] = label;
      }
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

Map<String, int> _counts(Iterable<String?> values) {
  final counts = <String, int>{};
  for (final value in values) {
    if (value == null) continue;
    counts.update(_key(value), (n) => n + 1, ifAbsent: () => 1);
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
