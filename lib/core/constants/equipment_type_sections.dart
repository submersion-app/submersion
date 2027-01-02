import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';

/// Where single types of gear differ from the shared choice of sections on
/// the gear item page (issue #4185): a mask without its service sections, say.
///
/// Only what a type sets for itself is held. A section with no entry for a
/// type follows the shared [EquipmentDetailSectionConfig] list, which also
/// gives every type its order. A type keeps its entry when the shared choice
/// later comes to match it; [differencesOf] says which entries make a
/// difference now.
///
/// Held by stored name rather than by enum value, so an entry a newer release
/// wrote for a type or section this build does not know survives a save here.
class EquipmentTypeSections {
  const EquipmentTypeSections._(this._byType);

  /// No type differs.
  static const none = EquipmentTypeSections._({});

  /// Type name to section name to whether that type shows the section. No
  /// type maps to an empty map.
  final Map<String, Map<String, bool>> _byType;

  static const _equality = DeepCollectionEquality();

  /// What [type] sets for section [id], or null where it follows the shared
  /// choice.
  bool? visibilityOf(EquipmentType type, EquipmentDetailSectionId id) =>
      _byType[type.name]?[id.name];

  /// The sections [type] sets for itself, those this build knows.
  Map<EquipmentDetailSectionId, bool> sectionsOf(EquipmentType type) => {
    for (final id in EquipmentDetailSectionId.values)
      id: ?visibilityOf(type, id),
  };

  /// What [type] sets for itself and [shared] has otherwise, among the
  /// sections [offered] for it.
  Map<EquipmentDetailSectionId, bool> differencesOf(
    EquipmentType type,
    List<EquipmentDetailSectionConfig> shared, {
    required bool Function(EquipmentDetailSectionId id, EquipmentType type)
    offered,
  }) => {
    for (final section in shared)
      if (offered(section.id, type))
        if (visibilityOf(type, section.id) case final visible?
            when visible != section.visible)
          section.id: visible,
  };

  /// The [shared] sections as [type] shows them: the same order, with the
  /// type's own visibility where it has one.
  List<EquipmentDetailSectionConfig> applyTo(
    List<EquipmentDetailSectionConfig> shared,
    EquipmentType type,
  ) => [
    for (final section in shared)
      section.copyWith(visible: visibilityOf(type, section.id)),
  ];

  /// A copy in which [type] shows section [id] as [visible]. A choice equal
  /// to the [shared] one is no difference, so it drops the entry and the
  /// section follows the shared choice again.
  EquipmentTypeSections withVisibility(
    EquipmentType type,
    EquipmentDetailSectionId id, {
    required bool visible,
    required bool shared,
  }) => _with(type, {
    for (final entry in (_byType[type.name] ?? const {}).entries)
      if (entry.key != id.name) entry.key: entry.value,
    if (visible != shared) id.name: visible,
  });

  /// A copy in which [type] follows the shared choice throughout. A name this
  /// build does not know stays: the diver was not asked about it.
  EquipmentTypeSections without(EquipmentType type) {
    final known = EquipmentDetailSectionId.values.asNameMap();
    return _with(type, {
      for (final entry in (_byType[type.name] ?? const {}).entries)
        if (!known.containsKey(entry.key)) entry.key: entry.value,
    });
  }

  /// A copy in which each of [targets] shows or hides [sections] as given,
  /// what another type does differently. A target keeps its own choice for
  /// every other section, and takes over no section that is not [offered] for
  /// it.
  EquipmentTypeSections copied({
    required Map<EquipmentDetailSectionId, bool> sections,
    required Iterable<EquipmentType> targets,
    required bool Function(EquipmentDetailSectionId id, EquipmentType type)
    offered,
  }) {
    var result = this;
    for (final target in targets) {
      result = result._with(target, {
        ...?_byType[target.name],
        for (final MapEntry(key: id, value: visible) in sections.entries)
          if (offered(id, target)) id.name: visible,
      });
    }
    return result;
  }

  EquipmentTypeSections _with(EquipmentType type, Map<String, bool> sections) =>
      EquipmentTypeSections._(
        Map.unmodifiable({
          for (final entry in _byType.entries)
            if (entry.key != type.name) entry.key: entry.value,
          if (sections.isNotEmpty)
            type.name: Map<String, bool>.unmodifiable(sections),
        }),
      );

  /// The stored form, or null when no type differs. Names are sorted, so two
  /// devices with the same choice store the same text, whatever the order it
  /// was made in, and a sync finds no difference.
  String? toJson() => _byType.isEmpty
      ? null
      : jsonEncode({
          for (final type in _byType.keys.sorted())
            type: {
              for (final id in _byType[type]!.keys.sorted())
                id: _byType[type]![id],
            },
        });

  /// The stored differences, or [none] when [json] is null, empty or
  /// unreadable. An entry that is not a yes or no is dropped.
  static EquipmentTypeSections fromJson(String? json) {
    if (json == null || json.isEmpty) return none;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, dynamic>) return none;
      final byType = <String, Map<String, bool>>{};
      for (final MapEntry(key: type, value: sections) in decoded.entries) {
        if (sections is! Map<String, dynamic>) continue;
        final kept = {
          for (final entry in sections.entries)
            if (entry.value case final bool visible) entry.key: visible,
        };
        if (kept.isNotEmpty) byType[type] = Map.unmodifiable(kept);
      }
      return byType.isEmpty
          ? none
          : EquipmentTypeSections._(Map.unmodifiable(byType));
    } on FormatException {
      return none;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is EquipmentTypeSections &&
      _equality.equals(_byType, other._byType);

  @override
  int get hashCode => _equality.hash(_byType);
}
