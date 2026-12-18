import 'package:equatable/equatable.dart';

import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Separator between the parts of a service alert's label.
const String gearNameSeparator = ' · ';

/// One detail that tells an item apart from same-named gear in a service
/// alert (issue #5622). Kept as data, not text: the widget that draws it
/// words it in the app's language and the diver's date format.
sealed class GearMark extends Equatable {
  const GearMark();

  /// Compared case-insensitively, as the diver reads them.
  String get key;

  @override
  List<Object?> get props => [key];
}

/// The diver's own mark on the item (issue #1549), shown as written.
final class GearIdentifierMark extends GearMark {
  final String value;
  const GearIdentifierMark(this.value);
  @override
  String get key => 'id:${value.toLowerCase()}';
}

/// The serial number.
final class GearSerialMark extends GearMark {
  final String value;
  const GearSerialMark(this.value);
  @override
  String get key => 'sn:${value.toLowerCase()}';
}

/// The size (a cylinder's volume, a suit's size).
final class GearSizeMark extends GearMark {
  final String value;
  const GearSizeMark(this.value);
  @override
  String get key => 'size:${value.toLowerCase()}';
}

/// The purchase day.
final class GearPurchasedMark extends GearMark {
  final DateTime date;
  const GearPurchasedMark(this.date);
  @override
  String get key => 'bought:${date.year}-${date.month}-${date.day}';
}

/// What a service alert calls one item: its name and the marks that tell
/// it apart, drawn on a line of their own.
class GearAlertName extends Equatable {
  final String name;
  final List<GearMark> marks;

  const GearAlertName(this.name, [this.marks = const []]);

  @override
  List<Object?> get props => [name, marks];
}

/// The name a service alert shows for each item in [items], by item id
/// (issue #5622).
///
/// The same details the equipment list tells identical rows apart by
/// (`buildEquipmentRowLabels`, issue #1549), so an alert can be matched to
/// its row. The diver's own Identifier is always shown: they wrote it on the
/// item to tell it apart. Items that share a name (trimmed, case ignored)
/// and still read the same then gain the first detail that differs between
/// them: serial number, then size, then purchase date; items still alike
/// go on to the next. Items alike in all of them stay alike, as in the list:
/// a counter would change whenever a namesake is retired.
///
/// Pass every active item, not only those on screen: one due cylinder
/// among five named alike still needs telling apart.
Map<String, GearAlertName> gearDisplayNames(Iterable<EquipmentItem> items) {
  final list = items.toList(growable: false);
  final marks = {
    for (final item in list) item.id: [?_identifierMark(item)],
  };
  final tieBreaks = <GearMark? Function(EquipmentItem)>[
    (e) => _text(e.serialNumber, GearSerialMark.new),
    (e) => _text(e.size, GearSizeMark.new),
    (e) => e.purchaseDate == null ? null : GearPurchasedMark(e.purchaseDate!),
  ];
  // Regrouped before every detail, not once: a detail that separates some
  // items of a group can leave others still alike, and those move on.
  for (final detailOf in tieBreaks) {
    for (final group in _alike(list, marks)) {
      final details = {for (final e in group) e.id: detailOf(e)};
      if (details.values.map((m) => m?.key).toSet().length < 2) continue;
      for (final e in group) {
        final detail = details[e.id];
        if (detail != null) marks[e.id] = [...marks[e.id]!, detail];
      }
    }
  }
  return {
    for (final item in list)
      item.id: GearAlertName(item.name.trim(), marks[item.id]!),
  };
}

/// [item]'s alert name from [names]. Before the map is loaded, or for an
/// item it does not hold (retired gear), the name and its Identifier.
GearAlertName gearDisplayName(
  EquipmentItem item,
  Map<String, GearAlertName>? names,
) =>
    names?[item.id] ??
    GearAlertName(item.name.trim(), [?_identifierMark(item)]);

/// [name] followed by the service type [kindName] that is due, as the
/// service panels show it; [name] alone when the type has no name.
String withServiceKind(String name, String kindName) {
  final kind = kindName.trim();
  return kind.isEmpty ? name : '$name$gearNameSeparator$kind';
}

/// The items that read the same as at least one other item, compared as
/// one line (the status light, a screen reader): `HP100` marked P1 and an
/// item named `HP100 · P1` read alike although their names differ. Each
/// mark counts by its value alone, so a group can hold items that the
/// wording (`S/N`) would tell apart; they gain a detail they did not need,
/// which is harmless.
List<List<EquipmentItem>> _alike(
  List<EquipmentItem> items,
  Map<String, List<GearMark>> marks,
) {
  final groups = <String, List<EquipmentItem>>{};
  for (final item in items) {
    final key = [
      item.name.trim(),
      for (final m in marks[item.id]!) m.key.substring(m.key.indexOf(':') + 1),
    ].join(gearNameSeparator).toLowerCase();
    (groups[key] ??= []).add(item);
  }
  return [
    for (final group in groups.values)
      if (group.length > 1) group,
  ];
}

GearMark? _identifierMark(EquipmentItem item) =>
    _text(item.identifier, GearIdentifierMark.new);

GearMark? _text(String? value, GearMark Function(String) wrap) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : wrap(trimmed);
}
