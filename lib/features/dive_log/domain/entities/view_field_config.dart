import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';

/// Configuration for a single column in the table view.
class TableColumnConfig extends Equatable {
  final DiveField field;
  final double width;
  final bool isPinned;

  TableColumnConfig({required this.field, double? width, this.isPinned = false})
    : width = width ?? field.defaultWidth;

  TableColumnConfig copyWith({
    DiveField? field,
    double? width,
    bool? isPinned,
  }) {
    return TableColumnConfig(
      field: field ?? this.field,
      width: width ?? this.width,
      isPinned: isPinned ?? this.isPinned,
    );
  }

  Map<String, dynamic> toJson() {
    return {'field': field.name, 'width': width, 'isPinned': isPinned};
  }

  factory TableColumnConfig.fromJson(Map<String, dynamic> json) {
    return TableColumnConfig(
      field: diveFieldFromName(json['field'] as String) ?? DiveField.diveNumber,
      width: (json['width'] as num).toDouble(),
      isPinned: json['isPinned'] as bool,
    );
  }

  @override
  List<Object?> get props => [field, width, isPinned];
}

/// Configuration for the table view, including column order, widths, and sort.
class TableViewConfig extends Equatable {
  final List<TableColumnConfig> columns;
  final DiveField? sortField;
  final bool sortAscending;

  const TableViewConfig({
    required this.columns,
    this.sortField,
    this.sortAscending = true,
  });

  /// Default table configuration with 23 standard columns.
  factory TableViewConfig.defaultConfig() {
    return TableViewConfig(
      columns: [
        // Core
        TableColumnConfig(field: DiveField.diveNumber, isPinned: true),
        TableColumnConfig(field: DiveField.siteName, isPinned: true),
        TableColumnConfig(field: DiveField.dateTime),
        TableColumnConfig(field: DiveField.diveTypeName),
        TableColumnConfig(field: DiveField.diveMode),
        TableColumnConfig(field: DiveField.maxDepth),
        TableColumnConfig(field: DiveField.avgDepth),
        TableColumnConfig(field: DiveField.runtime),
        TableColumnConfig(field: DiveField.surfaceInterval),
        // Gas/Tank
        TableColumnConfig(field: DiveField.primaryGas),
        TableColumnConfig(field: DiveField.startPressure),
        TableColumnConfig(field: DiveField.endPressure),
        TableColumnConfig(field: DiveField.sac),
        TableColumnConfig(field: DiveField.rmv),
        // Environment
        TableColumnConfig(field: DiveField.waterTemp),
        TableColumnConfig(field: DiveField.visibility),
        TableColumnConfig(field: DiveField.currentStrength),
        TableColumnConfig(field: DiveField.entryMethod),
        // People
        TableColumnConfig(field: DiveField.buddy),
        TableColumnConfig(field: DiveField.diveMaster),
        // Metadata
        TableColumnConfig(field: DiveField.tripName),
        TableColumnConfig(field: DiveField.ratingStars),
        TableColumnConfig(field: DiveField.tags),
        TableColumnConfig(field: DiveField.notes),
      ],
    );
  }

  TableViewConfig copyWith({
    List<TableColumnConfig>? columns,
    DiveField? sortField,
    bool? sortAscending,
    bool clearSortField = false,
  }) {
    return TableViewConfig(
      columns: columns ?? this.columns,
      sortField: clearSortField ? null : (sortField ?? this.sortField),
      sortAscending: sortAscending ?? this.sortAscending,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'columns': columns.map((c) => c.toJson()).toList(),
      'sortField': sortField?.name,
      'sortAscending': sortAscending,
    };
  }

  factory TableViewConfig.fromJson(Map<String, dynamic> json) {
    final sortFieldName = json['sortField'] as String?;
    DiveField? sortField;
    if (sortFieldName != null) {
      sortField = diveFieldFromName(sortFieldName);
    }
    return TableViewConfig(
      columns: (json['columns'] as List<dynamic>)
          .map((c) => TableColumnConfig.fromJson(c as Map<String, dynamic>))
          .toList(),
      sortField: sortField,
      sortAscending: json['sortAscending'] as bool? ?? true,
    );
  }

  @override
  List<Object?> get props => [columns, sortField, sortAscending];
}

/// Configuration for a single named slot in a card view.
class CardSlotConfig extends Equatable {
  final String slotId;
  final DiveField field;

  const CardSlotConfig({required this.slotId, required this.field});

  CardSlotConfig copyWith({String? slotId, DiveField? field}) {
    return CardSlotConfig(
      slotId: slotId ?? this.slotId,
      field: field ?? this.field,
    );
  }

  Map<String, dynamic> toJson() {
    return {'slotId': slotId, 'field': field.name};
  }

  factory CardSlotConfig.fromJson(Map<String, dynamic> json) {
    return CardSlotConfig(
      slotId: json['slotId'] as String,
      field: diveFieldFromName(json['field'] as String) ?? DiveField.diveNumber,
    );
  }

  @override
  List<Object?> get props => [slotId, field];
}

/// Configuration for a card-based list view (compact, dense, or detailed).
class CardViewConfig extends Equatable {
  final ListViewMode mode;
  final List<CardSlotConfig> slots;
  final List<DiveField> extraFields;
  final bool showTags;

  const CardViewConfig({
    required this.mode,
    required this.slots,
    this.extraFields = const [],
    this.showTags = true,
  });

  /// The compact view's third and fourth stat (issue #6240). Optional: an
  /// empty one is simply missing from [slots], as in every layout saved
  /// before they existed.
  static const String stat3SlotId = 'stat3';
  static const String stat4SlotId = 'stat4';
  static const List<String> optionalSlotIds = [stat3SlotId, stat4SlotId];

  /// The field in [slotId], or null when the slot is empty.
  DiveField? fieldOf(String slotId) {
    for (final slot in slots) {
      if (slot.slotId == slotId) return slot.field;
    }
    return null;
  }

  /// The fields of the filled optional slots, in the order they show.
  List<DiveField> get optionalFields => [
    for (final slotId in optionalSlotIds) ?fieldOf(slotId),
  ];

  /// Default configuration for the compact card view with 4 named slots.
  factory CardViewConfig.defaultCompact() {
    return const CardViewConfig(
      mode: ListViewMode.compact,
      slots: [
        CardSlotConfig(slotId: 'title', field: DiveField.siteName),
        CardSlotConfig(slotId: 'date', field: DiveField.dateTime),
        CardSlotConfig(slotId: 'stat1', field: DiveField.maxDepth),
        CardSlotConfig(slotId: 'stat2', field: DiveField.runtime),
      ],
    );
  }

  /// Default configuration for the dense card view with 4 named slots.
  factory CardViewConfig.defaultDense() {
    return const CardViewConfig(
      mode: ListViewMode.dense,
      slots: [
        CardSlotConfig(slotId: 'slot1', field: DiveField.siteName),
        CardSlotConfig(slotId: 'slot2', field: DiveField.dateTime),
        CardSlotConfig(slotId: 'slot3', field: DiveField.maxDepth),
        CardSlotConfig(slotId: 'slot4', field: DiveField.runtime),
      ],
    );
  }

  /// Default configuration for the detailed card view with no extra fields.
  factory CardViewConfig.defaultDetailed() {
    return const CardViewConfig(
      mode: ListViewMode.detailed,
      slots: [
        CardSlotConfig(slotId: 'title', field: DiveField.siteName),
        CardSlotConfig(slotId: 'date', field: DiveField.dateTime),
        CardSlotConfig(slotId: 'stat1', field: DiveField.maxDepth),
        CardSlotConfig(slotId: 'stat2', field: DiveField.runtime),
      ],
      extraFields: [],
    );
  }

  CardViewConfig copyWith({
    ListViewMode? mode,
    List<CardSlotConfig>? slots,
    List<DiveField>? extraFields,
    bool? showTags,
  }) {
    return CardViewConfig(
      mode: mode ?? this.mode,
      slots: slots ?? this.slots,
      extraFields: extraFields ?? this.extraFields,
      showTags: showTags ?? this.showTags,
    );
  }

  /// The layout without its optional slots, which [optionalSlotsToJson] holds.
  Map<String, dynamic> toJson() {
    return {
      'mode': mode.name,
      'slots': [
        for (final slot in slots)
          if (!optionalSlotIds.contains(slot.slotId)) slot.toJson(),
      ],
      'extraFields': extraFields.map((f) => f.name).toList(),
      'showTags': showTags,
    };
  }

  factory CardViewConfig.fromJson(Map<String, dynamic> json) {
    return CardViewConfig(
      mode: ListViewMode.fromName(json['mode'] as String),
      slots: [
        for (final slot in json['slots'] as List<dynamic>)
          CardSlotConfig.fromJson(slot as Map<String, dynamic>),
      ],
      extraFields:
          (json['extraFields'] as List<dynamic>?)
              ?.map((f) => diveFieldFromName(f as String))
              .whereType<DiveField>()
              .toList() ??
          [],
      showTags: json['showTags'] as bool? ?? true,
    );
  }

  /// The filled optional slots, for a record of their own. An app from before
  /// them lists every entry of 'slots' in its settings, and drops a key it
  /// does not know when it saves the layout.
  Map<String, String> optionalSlotsToJson() => {
    for (final slotId in optionalSlotIds) slotId: ?fieldOf(slotId)?.name,
  };

  /// This layout with the optional slots of [json], as [optionalSlotsToJson]
  /// wrote them. One this version cannot read is empty.
  CardViewConfig withOptionalSlots(Object? json) {
    final names = json is Map ? json : const <Object?, Object?>{};
    return copyWith(
      slots: [
        for (final slot in slots)
          if (!optionalSlotIds.contains(slot.slotId)) slot,
        for (final slotId in optionalSlotIds)
          if (names[slotId] case final String name)
            if (diveFieldFromName(name) case final field?)
              CardSlotConfig(slotId: slotId, field: field),
      ],
    );
  }

  @override
  List<Object?> get props => [mode, slots, extraFields, showTags];
}

/// A named preset for field configuration, either built-in or user-created.
class FieldPreset extends Equatable {
  final String id;
  final String name;
  final ListViewMode viewMode;
  final Map<String, dynamic> configJson;
  final bool isBuiltIn;

  const FieldPreset({
    required this.id,
    required this.name,
    required this.viewMode,
    required this.configJson,
    this.isBuiltIn = false,
  });

  /// Returns the built-in table presets.
  static List<FieldPreset> builtInTablePresets() {
    final standard = TableViewConfig(
      columns: [
        // Core
        TableColumnConfig(field: DiveField.diveNumber, isPinned: true),
        TableColumnConfig(field: DiveField.siteName, isPinned: true),
        TableColumnConfig(field: DiveField.dateTime),
        TableColumnConfig(field: DiveField.diveTypeName),
        TableColumnConfig(field: DiveField.diveMode),
        TableColumnConfig(field: DiveField.maxDepth),
        TableColumnConfig(field: DiveField.avgDepth),
        TableColumnConfig(field: DiveField.runtime),
        TableColumnConfig(field: DiveField.surfaceInterval),
        // Gas/Tank
        TableColumnConfig(field: DiveField.primaryGas),
        TableColumnConfig(field: DiveField.startPressure),
        TableColumnConfig(field: DiveField.endPressure),
        TableColumnConfig(field: DiveField.sac),
        TableColumnConfig(field: DiveField.rmv),
        // Environment
        TableColumnConfig(field: DiveField.waterTemp),
        TableColumnConfig(field: DiveField.visibility),
        TableColumnConfig(field: DiveField.currentStrength),
        TableColumnConfig(field: DiveField.entryMethod),
        // People
        TableColumnConfig(field: DiveField.buddy),
        TableColumnConfig(field: DiveField.diveMaster),
        // Metadata
        TableColumnConfig(field: DiveField.tripName),
        TableColumnConfig(field: DiveField.ratingStars),
        TableColumnConfig(field: DiveField.tags),
        TableColumnConfig(field: DiveField.notes),
      ],
    );

    return [
      FieldPreset(
        id: 'builtin_standard',
        name: 'Standard',
        viewMode: ListViewMode.table,
        configJson: standard.toJson(),
        isBuiltIn: true,
      ),
    ];
  }

  FieldPreset copyWith({
    String? id,
    String? name,
    ListViewMode? viewMode,
    Map<String, dynamic>? configJson,
    bool? isBuiltIn,
  }) {
    return FieldPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      viewMode: viewMode ?? this.viewMode,
      configJson: configJson ?? this.configJson,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  @override
  List<Object?> get props => [id, name, viewMode, configJson, isBuiltIn];
}
