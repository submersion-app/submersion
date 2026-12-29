import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/constants/entity_field.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';

/// Enumeration of every field from the [EquipmentItem] entity that can appear
/// in table or card views.
///
/// Note: the item name field is called [itemName] (not `name`) to avoid
/// conflicting with Dart's built-in [Enum.name] property, which already
/// satisfies [EntityField.name].
enum EquipmentField implements EntityField {
  // Core
  itemName,
  fullName,
  type,
  brand,
  model,

  // Details
  serialNumber,
  size,
  status,
  isActive,

  // Purchase
  purchaseDate,
  purchasePrice,

  // Service
  lastServiceDate,
  nextServiceDue,
  daysUntilService,
  serviceIntervalDays,

  // Other
  notes,

  // Assemblies (issue #1487). Last so persisted column layouts keep their
  // order.
  components,

  // Tags (issue #1942). Appended for the same reason; never reordered.
  tags,

  // Owner (issue #2046). Appended for the same reason; never reordered.
  owner,

  // Location (issue #3625): the item's current place. Appended for the same
  // reason; never reordered.
  location,

  // Firmware (issue #5104): the version the item runs, and the newest listed
  // release when there is one. Appended for the same reason.
  firmware;

  @override
  String get name => toString().split('.').last;

  @override
  String get displayName => switch (this) {
    EquipmentField.itemName => 'Name',
    EquipmentField.fullName => 'Full Name',
    EquipmentField.type => 'Type',
    EquipmentField.brand => 'Brand',
    EquipmentField.model => 'Model',
    EquipmentField.serialNumber => 'Serial Number',
    EquipmentField.size => 'Size',
    EquipmentField.status => 'Status',
    EquipmentField.isActive => 'Active',
    EquipmentField.purchaseDate => 'Purchase Date',
    EquipmentField.purchasePrice => 'Purchase Price',
    EquipmentField.lastServiceDate => 'Last Service',
    EquipmentField.nextServiceDue => 'Next Service Due',
    EquipmentField.daysUntilService => 'Days Until Service',
    EquipmentField.serviceIntervalDays => 'Service Interval',
    EquipmentField.notes => 'Notes',
    EquipmentField.components => 'Components',
    EquipmentField.tags => 'Tags',
    EquipmentField.owner => 'Owner',
    EquipmentField.location => 'Location',
    EquipmentField.firmware => 'Firmware',
  };

  @override
  String get shortLabel => switch (this) {
    EquipmentField.itemName => 'Name',
    EquipmentField.fullName => 'Full Name',
    EquipmentField.type => 'Type',
    EquipmentField.brand => 'Brand',
    EquipmentField.model => 'Model',
    EquipmentField.serialNumber => 'Serial #',
    EquipmentField.size => 'Size',
    EquipmentField.status => 'Status',
    EquipmentField.isActive => 'Active',
    EquipmentField.purchaseDate => 'Purchased',
    EquipmentField.purchasePrice => 'Price',
    EquipmentField.lastServiceDate => 'Serviced',
    EquipmentField.nextServiceDue => 'Next Svc',
    EquipmentField.daysUntilService => 'Days Left',
    EquipmentField.serviceIntervalDays => 'Interval',
    EquipmentField.notes => 'Notes',
    EquipmentField.components => 'Parts',
    EquipmentField.tags => 'Tags',
    EquipmentField.owner => 'Owner',
    EquipmentField.location => 'Location',
    EquipmentField.firmware => 'Firmware',
  };

  @override
  String localizedDisplayName(AppLocalizations l10n) => switch (this) {
    EquipmentField.itemName => l10n.enum_equipmentField_itemName,
    EquipmentField.fullName => l10n.enum_equipmentField_fullName,
    EquipmentField.type => l10n.enum_equipmentField_type,
    EquipmentField.brand => l10n.enum_equipmentField_brand,
    EquipmentField.model => l10n.enum_equipmentField_model,
    EquipmentField.serialNumber => l10n.enum_equipmentField_serialNumber,
    EquipmentField.size => l10n.enum_equipmentField_size,
    EquipmentField.status => l10n.enum_equipmentField_status,
    EquipmentField.isActive => l10n.enum_equipmentField_isActive,
    EquipmentField.purchaseDate => l10n.enum_equipmentField_purchaseDate,
    EquipmentField.purchasePrice => l10n.enum_equipmentField_purchasePrice,
    EquipmentField.lastServiceDate => l10n.enum_equipmentField_lastServiceDate,
    EquipmentField.nextServiceDue => l10n.enum_equipmentField_nextServiceDue,
    EquipmentField.daysUntilService =>
      l10n.enum_equipmentField_daysUntilService,
    EquipmentField.serviceIntervalDays =>
      l10n.enum_equipmentField_serviceIntervalDays,
    EquipmentField.notes => l10n.enum_equipmentField_notes,
    EquipmentField.components => l10n.enum_equipmentField_components,
    EquipmentField.tags => l10n.enum_equipmentField_tags,
    EquipmentField.owner => l10n.enum_equipmentField_owner,
    EquipmentField.location => l10n.enum_equipmentField_location,
    EquipmentField.firmware => l10n.enum_equipmentField_firmware,
  };

  @override
  String localizedShortLabel(AppLocalizations l10n) => switch (this) {
    EquipmentField.itemName => l10n.enum_equipmentField_itemName_short,
    EquipmentField.fullName => l10n.enum_equipmentField_fullName_short,
    EquipmentField.type => l10n.enum_equipmentField_type_short,
    EquipmentField.brand => l10n.enum_equipmentField_brand_short,
    EquipmentField.model => l10n.enum_equipmentField_model_short,
    EquipmentField.serialNumber => l10n.enum_equipmentField_serialNumber_short,
    EquipmentField.size => l10n.enum_equipmentField_size_short,
    EquipmentField.status => l10n.enum_equipmentField_status_short,
    EquipmentField.isActive => l10n.enum_equipmentField_isActive_short,
    EquipmentField.purchaseDate => l10n.enum_equipmentField_purchaseDate_short,
    EquipmentField.purchasePrice =>
      l10n.enum_equipmentField_purchasePrice_short,
    EquipmentField.lastServiceDate =>
      l10n.enum_equipmentField_lastServiceDate_short,
    EquipmentField.nextServiceDue =>
      l10n.enum_equipmentField_nextServiceDue_short,
    EquipmentField.daysUntilService =>
      l10n.enum_equipmentField_daysUntilService_short,
    EquipmentField.serviceIntervalDays =>
      l10n.enum_equipmentField_serviceIntervalDays_short,
    EquipmentField.notes => l10n.enum_equipmentField_notes_short,
    EquipmentField.components => l10n.enum_equipmentField_components_short,
    EquipmentField.tags => l10n.enum_equipmentField_tags_short,
    EquipmentField.owner => l10n.enum_equipmentField_owner_short,
    EquipmentField.location => l10n.enum_equipmentField_location_short,
    EquipmentField.firmware => l10n.enum_equipmentField_firmware_short,
  };

  @override
  IconData? get icon => switch (this) {
    EquipmentField.itemName => Icons.label,
    EquipmentField.fullName => Icons.badge,
    EquipmentField.type => Icons.category,
    EquipmentField.brand => Icons.business,
    EquipmentField.model => Icons.info_outline,
    EquipmentField.serialNumber => Icons.pin,
    EquipmentField.size => Icons.straighten,
    EquipmentField.status => Icons.circle,
    EquipmentField.isActive => Icons.check_circle_outline,
    EquipmentField.purchaseDate => Icons.calendar_today,
    EquipmentField.purchasePrice => Icons.attach_money,
    EquipmentField.lastServiceDate => Icons.build,
    EquipmentField.nextServiceDue => Icons.event,
    EquipmentField.daysUntilService => Icons.timelapse,
    EquipmentField.serviceIntervalDays => Icons.repeat,
    EquipmentField.notes => Icons.notes,
    EquipmentField.components => Icons.account_tree_outlined,
    EquipmentField.tags => Icons.sell_outlined,
    EquipmentField.owner => Icons.person_outline,
    EquipmentField.location => Icons.place_outlined,
    EquipmentField.firmware => Icons.memory,
  };

  @override
  double get defaultWidth => switch (this) {
    EquipmentField.itemName => 150,
    EquipmentField.fullName => 180,
    EquipmentField.type => 100,
    EquipmentField.brand => 100,
    EquipmentField.model => 100,
    EquipmentField.serialNumber => 110,
    EquipmentField.size => 70,
    EquipmentField.status => 90,
    EquipmentField.isActive => 70,
    EquipmentField.purchaseDate => 100,
    EquipmentField.purchasePrice => 90,
    EquipmentField.lastServiceDate => 100,
    EquipmentField.nextServiceDue => 100,
    EquipmentField.daysUntilService => 80,
    EquipmentField.serviceIntervalDays => 80,
    EquipmentField.notes => 150,
    EquipmentField.components => 90,
    EquipmentField.tags => 160,
    EquipmentField.owner => 140,
    EquipmentField.location => 140,
    EquipmentField.firmware => 120,
  };

  @override
  double get minWidth => switch (this) {
    EquipmentField.itemName => 80,
    EquipmentField.fullName => 100,
    EquipmentField.type => 60,
    EquipmentField.brand => 60,
    EquipmentField.model => 60,
    EquipmentField.serialNumber => 70,
    EquipmentField.size => 50,
    EquipmentField.status => 60,
    EquipmentField.isActive => 50,
    EquipmentField.purchaseDate => 70,
    EquipmentField.purchasePrice => 60,
    EquipmentField.lastServiceDate => 70,
    EquipmentField.nextServiceDue => 70,
    EquipmentField.daysUntilService => 60,
    EquipmentField.serviceIntervalDays => 60,
    EquipmentField.notes => 80,
    EquipmentField.components => 60,
    EquipmentField.tags => 80,
    EquipmentField.owner => 90,
    EquipmentField.location => 90,
    EquipmentField.firmware => 70,
  };

  @override
  bool get sortable => switch (this) {
    EquipmentField.itemName => true,
    EquipmentField.fullName => true,
    EquipmentField.type => true,
    EquipmentField.brand => true,
    EquipmentField.model => true,
    EquipmentField.serialNumber => true,
    EquipmentField.size => true,
    EquipmentField.status => true,
    EquipmentField.isActive => true,
    EquipmentField.purchaseDate => true,
    EquipmentField.purchasePrice => true,
    EquipmentField.lastServiceDate => true,
    EquipmentField.nextServiceDue => true,
    EquipmentField.daysUntilService => true,
    EquipmentField.serviceIntervalDays => true,
    EquipmentField.notes => false,
    EquipmentField.components => true,
    EquipmentField.tags => false,
    EquipmentField.owner => true,
    EquipmentField.location => true,
    EquipmentField.firmware => true,
  };

  @override
  String get categoryName => switch (this) {
    EquipmentField.itemName => 'core',
    EquipmentField.fullName => 'core',
    EquipmentField.type => 'core',
    EquipmentField.brand => 'core',
    EquipmentField.model => 'core',
    EquipmentField.serialNumber => 'details',
    EquipmentField.size => 'details',
    EquipmentField.status => 'details',
    EquipmentField.isActive => 'details',
    EquipmentField.purchaseDate => 'purchase',
    EquipmentField.purchasePrice => 'purchase',
    EquipmentField.lastServiceDate => 'service',
    EquipmentField.nextServiceDue => 'service',
    EquipmentField.daysUntilService => 'service',
    EquipmentField.serviceIntervalDays => 'service',
    EquipmentField.notes => 'other',
    EquipmentField.components => 'details',
    EquipmentField.tags => 'other',
    EquipmentField.owner => 'details',
    EquipmentField.location => 'details',
    EquipmentField.firmware => 'details',
  };

  @override
  bool get isRightAligned => switch (this) {
    EquipmentField.purchasePrice => true,
    EquipmentField.daysUntilService => true,
    EquipmentField.components => true,
    _ => false,
  };
}

/// Adapter bridging [EquipmentItem] entities with [EquipmentField] for the
/// generic table infrastructure.
class EquipmentFieldAdapter
    extends EntityFieldAdapter<EquipmentItem, EquipmentField> {
  /// Most-urgent clock per equipment id (from equipmentServiceUrgencyProvider).
  /// Empty for the shared [instance], which is used only for config
  /// deserialization; views construct their own instance with the current map.
  final Map<String, ServiceClockStatus> worstClocks;

  /// Component count per assembly id (from equipmentComponentsIndexProvider);
  /// absent means zero. Same lifecycle as [worstClocks].
  final Map<String, int> componentCounts;

  /// Tag names per item id, in the list's order (issue #1942); absent means
  /// no tags. Same lifecycle as [worstClocks].
  final Map<String, List<String>> tagNames;

  /// Profile names by diver id, for the Owner column (issue #2046). Same
  /// lifecycle as [worstClocks].
  final Map<String, String> ownerNames;

  /// Current place name per item id, for the Location column (issue #3625);
  /// absent means no recorded place. Same lifecycle as [worstClocks].
  final Map<String, String> locationNames;

  /// Firmware cell text per item id (issue #5104): the installed version,
  /// read through from a computer's registration where the item has none,
  /// and the newest listed release when there is one. Absent falls back to
  /// the item's own recorded version. Same lifecycle as [worstClocks].
  final Map<String, String> firmwareLabels;

  EquipmentFieldAdapter({
    this.worstClocks = const {},
    this.componentCounts = const {},
    this.tagNames = const {},
    this.ownerNames = const {},
    this.locationNames = const {},
    this.firmwareLabels = const {},
  });

  static final instance = EquipmentFieldAdapter();

  static const List<EquipmentField> _allFields = EquipmentField.values;

  static final Map<String, List<EquipmentField>> _fieldsByCategory = () {
    final map = <String, List<EquipmentField>>{};
    for (final f in _allFields) {
      map.putIfAbsent(f.categoryName, () => []).add(f);
    }
    return map;
  }();

  @override
  List<EquipmentField> get allFields => _allFields;

  @override
  Map<String, List<EquipmentField>> get fieldsByCategory => _fieldsByCategory;

  @override
  dynamic extractValue(EquipmentField field, EquipmentItem entity) {
    return switch (field) {
      EquipmentField.itemName => entity.name,
      EquipmentField.fullName => entity.fullName,
      EquipmentField.type => entity.type,
      EquipmentField.brand => entity.brand,
      EquipmentField.model => entity.model,
      EquipmentField.serialNumber => entity.serialNumber,
      EquipmentField.size => entity.size,
      EquipmentField.status => entity.status,
      EquipmentField.isActive => entity.isActive,
      // A rental (issue #5838) has no purchase details or service history:
      // what was stored before it became one is kept and not shown.
      EquipmentField.purchaseDate =>
        entity.isRental ? null : entity.purchaseDate,
      // With its currency: gear can be bought in any currency (#5657).
      EquipmentField.purchasePrice => switch (entity.isRental
          ? null
          : entity.purchasePrice) {
        final price? => MoneyAmount(price, entity.purchaseCurrency),
        null => null,
      },
      EquipmentField.lastServiceDate =>
        entity.isRental ? null : entity.lastServiceDate,
      // Forecast columns come from the clock ledger, not the legacy interval.
      EquipmentField.nextServiceDue => worstClocks[entity.id]?.dueDate,
      EquipmentField.daysUntilService => worstClocks[entity.id]?.daysUntilDue,
      EquipmentField.serviceIntervalDays => entity.serviceIntervalDays,
      EquipmentField.notes => markdownToPlainText(entity.notes),
      EquipmentField.components => componentCounts[entity.id] ?? 0,
      EquipmentField.tags => tagNames[entity.id] ?? const <String>[],
      EquipmentField.owner => ownerNames[entity.diverId] ?? '',
      // Null, not '', for no place: the table sorts nulls last, so unplaced
      // gear does not head an ascending Location sort.
      EquipmentField.location => locationNames[entity.id],
      EquipmentField.firmware =>
        firmwareLabels[entity.id] ?? entity.firmwareVersion,
    };
  }

  @override
  String formatValue(EquipmentField field, dynamic value, UnitFormatter units) {
    if (value == null) return '--';
    return switch (field) {
      EquipmentField.itemName => value as String,
      EquipmentField.fullName => value as String,
      EquipmentField.type => (value as EquipmentType).displayName,
      EquipmentField.brand => value as String,
      EquipmentField.model => value as String,
      EquipmentField.serialNumber => value as String,
      EquipmentField.size => value as String,
      EquipmentField.status => (value as EquipmentStatus).displayName,
      EquipmentField.isActive => (value as bool) ? 'Yes' : 'No',
      EquipmentField.purchaseDate => units.formatDate(value as DateTime),
      EquipmentField.purchasePrice => _formatPrice(value, units),
      EquipmentField.lastServiceDate => units.formatDate(value as DateTime),
      EquipmentField.nextServiceDue => units.formatDate(value as DateTime),
      EquipmentField.daysUntilService => _formatDaysUntilService(value as int),
      EquipmentField.serviceIntervalDays => '${value as int} days',
      EquipmentField.notes => value as String,
      EquipmentField.components => '${value as int}',
      EquipmentField.tags => _formatTags(value as List<String>),
      EquipmentField.owner => (value as String).isEmpty ? '--' : value,
      EquipmentField.location => value as String,
      EquipmentField.firmware => value as String,
    };
  }

  /// A price in its item's currency, or in the diver's default when the
  /// item has none recorded (a bare number, or a blank legacy code).
  String _formatPrice(Object value, UnitFormatter units) {
    final fallback = units.settings.defaultCurrency;
    return switch (value) {
      MoneyAmount(:final amount, :final currency) => formatMoney(
        amount,
        normalizeCurrencyCode(currency, fallback: fallback),
      ),
      num() => formatMoney(value.toDouble(), fallback),
      _ => '$value',
    };
  }

  /// A comma list for the table cell; an item with no tags shows the same
  /// placeholder as any other empty cell.
  String _formatTags(List<String> names) =>
      names.isEmpty ? '--' : names.join(', ');

  String _formatDaysUntilService(int days) {
    if (days < 0) return 'Overdue';
    return '$days days';
  }

  @override
  EquipmentField fieldFromName(String name) {
    return EquipmentField.values.firstWhere((e) => e.name == name);
  }
}
