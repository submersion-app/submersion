import 'dart:convert';

import 'package:submersion/core/constants/enums.dart'
    show EquipmentStatus, EquipmentType;
import 'package:submersion/core/database/cylinder_volume_repair.dart';
import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/agent_access/data/writes/families/service_ledger_rules.dart';
import 'package:submersion/features/agent_access/data/writes/families/write_reach.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/object_list_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/services/equipment_sale.dart';
import 'package:submersion/features/equipment/domain/services/ownership_end.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_dependency.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_colors.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_item_units.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/attribute_service_baselines.dart';

/// An item's attributes as one list: built-in ones by key, custom ones in
/// the order given, which is the order the diver sees them in.
final FieldCodec attributeListCodec = _AttributeListCodec();

class _AttributeListCodec extends ObjectListCodec {
  _AttributeListCodec()
    : super(
        const {
          'key': FieldCodec.text(maxLength: 100, trim: true),
          'is_custom': FieldCodec.flag(),
          'value_text': FieldCodec.text(maxLength: 500, nullable: true),
          'value_num': FieldCodec.number(nullable: true),
          // The unit a built-in number reads in (issue #4534); value_num
          // stays metric. Replaced with the rest of the list, so leaving it
          // out clears it, as it does value_text and value_num.
          'value_unit': FieldCodec.text(maxLength: 20, nullable: true),
        },
        defaults: const {'is_custom': false},
        maxItems: 60,
      );

  /// The list as a save stores it, so a plan compares like with like: a
  /// large cylinder volume is stamped in litres (issue #4534), and a day
  /// written as its midnight in UTC is held as the app holds it.
  @override
  Object parseValue(Object raw) => jsonEncode(
    _ordered([
      for (final item in ObjectListCodec.items(super.parseValue(raw)))
        if (item['is_custom'] == true)
          item
        else
          {
            ...item,
            'value_num': _localDay(
              item['key']! as String,
              item['value_num'] as num?,
            ),
            'value_unit': stampedCylinderVolumeUnit(
              item['key']! as String,
              (item['value_num'] as num?)?.toDouble(),
              item['value_unit'] as String?,
            ),
          },
    ]),
  );
}

/// The furthest a [DateTime] reaches from 1970, in milliseconds.
const _maxDateMs = 8640000000000000;

/// [value] as the date attribute [key] stores it. Agents write a day as its
/// midnight in UTC, while most date attributes hold the device's local
/// midnight, so west of Greenwich UTC's would read as the day before. Only an
/// exact UTC midnight is moved: a local one, as a read lists it, is never
/// one unless the two are the same. Any other attribute's number is as given.
num? _localDay(String key, num? value) {
  final def = EquipmentAttributeCatalog.defFor(key);
  if (value == null ||
      def == null ||
      def.kind != AttributeKind.date ||
      def.isCalendarDay ||
      value % Duration.millisecondsPerDay != 0 ||
      value.abs() > _maxDateMs) {
    return value;
  }
  final day = DateTime.fromMillisecondsSinceEpoch(value.round(), isUtc: true);
  return def.numberOfDate(DateTime(day.year, day.month, day.day));
}

List<Map<String, Object?>> _ordered(List<Map<String, Object?>> items) => [
  ...[
    for (final item in items)
      if (item['is_custom'] != true) item,
  ]..sort((a, b) => '${a['key']}'.compareTo('${b['key']}')),
  for (final item in items)
    if (item['is_custom'] == true) item,
];

/// [item]'s attributes as the plan compares them: the app's own system keys
/// left out, since a save keeps them whatever it is sent.
List<Map<String, Object?>> attributeDocuments(EquipmentItem item) => _ordered([
  for (final a in [
    ...keepStrayColorAsCustom(item.type, item.attributes),
  ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)))
    if (a.isCustom || !EquipmentAttributeCatalog.isSystemKey(a.key))
      {
        'key': a.key,
        'is_custom': a.isCustom,
        'value_text': a.valueText,
        'value_num': a.valueNum,
        'value_unit': a.valueUnit,
      },
]);

/// Why [parsed] attributes cannot go on an item of [type], or null.
String? attributeProblem(Object parsed, EquipmentType type) {
  final ofType = EquipmentAttributeCatalog.attributesFor(type);
  final seen = <String>{};
  for (final item in ObjectListCodec.items(parsed)) {
    final key = item['key']! as String;
    final custom = item['is_custom'] == true;
    if (!seen.add('$custom:${key.toLowerCase()}')) {
      return 'attributes: $key is listed more than once.';
    }
    final text = item['value_text'] as String?;
    final unit = item['value_unit'] as String?;
    if ((text == null || text.trim().isEmpty) &&
        item['value_num'] == null &&
        unit == null) {
      return 'attributes: $key has no value; leave it out to clear it.';
    }
    if (custom) {
      if (unit != null) {
        return 'attributes: $key is a custom field and takes no value_unit.';
      }
      continue;
    }
    if (EquipmentAttributeCatalog.isSystemKey(key)) {
      return 'attributes: $key is the app\'s own and cannot be written.';
    }
    // The type's own definition, not the key-only one: a key can carry a
    // different choice list per type, as Mount does (issue #1808).
    final def = ofType.where((d) => d.key == key).firstOrNull;
    if (def == null) {
      return 'attributes: $key is not an attribute of a ${type.name}; '
          'write it with is_custom true to keep it as your own.';
    }
    if (def.kind == AttributeKind.choice && !def.choiceKeys.contains(text)) {
      return 'attributes: $key takes one of ${def.choiceKeys.join(', ')}.';
    }
    // A local midnight would be read as another day (issue #6093).
    if (def.isCalendarDay &&
        (item['value_num'] as num? ?? 0) % Duration.millisecondsPerDay != 0) {
      return 'attributes: $key takes value_num as the day\'s midnight in UTC, '
          'in epoch milliseconds.';
    }
    if (unit != null && parseAttributeUnit(def, unit) == null) {
      final choices = attributeUnitChoices(def);
      return choices.isEmpty
          ? 'attributes: $key has no unit to pick; leave value_unit out.'
          : 'attributes: $key takes value_unit one of '
                '${choices.map((u) => u.name).join(', ')}.';
    }
  }
  // A curated value kept only while another holds one choice, such as the
  // DIN thread beside a DIN connection (issue #5808): the save would drop it,
  // so the agent hears why instead.
  final curatedText = {
    for (final item in ObjectListCodec.items(parsed))
      if (item['is_custom'] != true)
        item['key']! as String: item['value_text'] as String?,
  };
  for (final key in curatedText.keys) {
    final def = ofType.where((d) => d.key == key).firstOrNull;
    if (def != null && !attributeDependencyMet(def, (k) => curatedText[k])) {
      final dependency = def.shownWhen!;
      return 'attributes: $key is kept only while '
          '${dependency.key} is ${dependency.value}.';
    }
  }
  return null;
}

/// The day chips the edit page offers for custom reminders, all of them
/// picked when the switch first goes on.
const reminderDayChoices = [7, 14, 30];

/// A block for reminders the edit page's switch cannot set: off (false) is
/// not one of its states, and days mean nothing while custom reminders are
/// not on.
PlanBlock? reminderProblem(WriteCheck check) {
  final v = check.values;
  if (v.containsKey('custom_reminder_enabled') &&
      v['custom_reminder_enabled'] == false) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'custom_reminder_enabled: true uses custom days, null the app\'s '
      'default reminders; the app has no setting that turns an item\'s '
      'reminders off.',
    );
  }
  if (!v.containsKey('custom_reminder_days')) return null;
  final enabled = v.containsKey('custom_reminder_enabled')
      ? v['custom_reminder_enabled']
      : check.document?['custom_reminder_enabled'];
  if (enabled != true) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'custom_reminder_days: set custom_reminder_enabled true to use them.',
    );
  }
  final days = [
    for (final day
        in const FieldCodec.integerList().wire(v['custom_reminder_days'])!
            as List)
      day as int,
  ];
  if (days.isEmpty ||
      days.toSet().length != days.length ||
      days.any((day) => !reminderDayChoices.contains(day))) {
    return PlanBlock(
      BlockReason.invalidValue,
      'custom_reminder_days: one or more of '
      '${reminderDayChoices.join(', ')}, each once.',
    );
  }
  return null;
}

/// Why an item of [type] cannot be fitted to [parent], or null. The app
/// fits an O2 cell to a rebreather and a battery to a host, nothing else,
/// so a parent is never itself a part and no chain of parts can loop.
PlanBlock? parentProblem(
  EquipmentType type,
  EquipmentItem? parent,
  String? id, {
  bool outsideKit = false,
}) {
  if (outsideKit) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'parent_equipment_id: a wanted item, or one not owned and not kept '
      'with the diver\'s gear, is fitted to nothing.',
    );
  }
  final allowed = parentTypesFor(type);
  if (allowed.isEmpty) {
    return PlanBlock(
      BlockReason.invalidValue,
      'parent_equipment_id: a ${type.name} is not fitted to another item.',
    );
  }
  if (parent == null) return null;
  if (parent.id == id || !allowed.contains(parent.type)) {
    return PlanBlock(
      BlockReason.invalidValue,
      'parent_equipment_id: a ${type.name} fits only a '
      '${allowed.map((t) => t.name).join(' or ')}.',
    );
  }
  if (!parent.isActive) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'parent_equipment_id: a part is fitted to an item in the kit.',
    );
  }
  return null;
}

/// Why gear stored as [stored] cannot be set to [next], or null. Retiring
/// gear the diver does not own turns its Keep with my gear switch off and
/// leaves the status (#3326), so a plan naming Retired would show the diver a
/// status that is not stored.
PlanBlock? statusProblem({required String? stored, required String? next}) =>
    stored == EquipmentStatus.rental.name &&
        next == EquipmentStatus.retired.name
    ? const PlanBlock(
        BlockReason.invalidValue,
        'status: gear the diver does not own is not retired. The diver takes '
        'it out of their gear with its Keep with my gear switch.',
      )
    : null;

/// Why [values] cannot write a sale (issue #6254) over gear stored with the
/// status [stored] and the sale price [storedPrice], or null: only Sold gear
/// has one, and a currency means nothing without a price. The save would drop
/// either, so a plan naming it would show what is not stored.
PlanBlock? saleProblem({
  required String? stored,
  required double? storedPrice,
  required Map<String, Object?> values,
}) {
  final price = values.containsKey('sale_price')
      ? values['sale_price']
      : storedPrice;
  final written = [
    for (final key in const ['sale_price', 'sale_currency'])
      if (values[key] != null) key,
    if (values['attributes'] case final Object attributes)
      if (ObjectListCodec.items(attributes).any(
        (a) => a['is_custom'] != true && a['key'] == EquipmentAttrKeys.buyer,
      ))
        'attributes: ${EquipmentAttrKeys.buyer}',
  ];
  if (written.isEmpty) return null;
  if ((values['status'] ?? stored) != EquipmentStatus.sold.name) {
    return PlanBlock(
      BlockReason.invalidValue,
      '${written.join(', ')}: only gear whose status is sold has a sale; '
      'write status sold with it.',
    );
  }
  if (values['sale_currency'] != null && price == null) {
    return const PlanBlock(
      BlockReason.invalidValue,
      'sale_currency: the item has no sale_price; write one with it.',
    );
  }
  return null;
}

/// [current] with [values] applied as the edit page saves an item: status
/// decides whether it is in the kit, taking it out of wanted fills an empty
/// purchase date as Mark purchased does, as does gear not owned becoming the
/// diver's (#3326), and a type change drops the built-in attributes and the
/// fitting the new type has no place for. Gear that is not Sold keeps no
/// sale (issue #6254).
///
/// [parent] is the item the result is fitted to, read by the caller; a part
/// keeps it only while its type can hold the part and it is in the kit, as
/// the edit page's save keeps it.
EquipmentItem nextItem(
  EquipmentItem current,
  Map<String, Object?> values, {
  EquipmentItem? parent,
}) {
  T? kept<T>(String key, T? now) =>
      values.containsKey(key) ? values[key] as T? : now;
  final type = values['type'] == null
      ? current.type
      : EquipmentType.values.byName(values['type']! as String);
  final status = values['status'] == null
      ? seededStatus(current)
      : EquipmentStatus.values.byName(values['status']! as String);
  // Renting a wishlist item is no purchase (issue #5838).
  final purchased =
      current.id.isNotEmpty &&
      (current.status == EquipmentStatus.wanted &&
              status != EquipmentStatus.wanted &&
              status != EquipmentStatus.rental ||
          current.isRental &&
              status != EquipmentStatus.rental &&
              status != EquipmentStatus.wanted &&
              !endsOwnership(status)) &&
      current.purchaseDate == null &&
      !values.containsKey('purchase_date');
  final ofType = {
    for (final def in EquipmentAttributeCatalog.attributesFor(type)) def.key,
  };
  final keptAttributes = [
    for (final a
        in values.containsKey('attributes')
            ? _attributes(current, values['attributes'])
            : keepStrayColorAsCustom(type, current.attributes))
      if (a.isCustom ||
          ofType.contains(a.key) ||
          EquipmentAttributeCatalog.isSystemKey(a.key))
        a,
  ];
  // A status change moves the end of ownership as the editor does (issue
  // #5588), unless the agent wrote the attributes itself. Not on create:
  // gear recorded as sold or retired is usually old gear, and today would
  // be the wrong end; it stays undated until a date is written.
  final from = seededStatus(current);
  final attributes =
      current.id.isNotEmpty &&
          values['status'] != null &&
          status != from &&
          !values.containsKey('attributes')
      ? withOwnershipEndAfterStatus(
          keptAttributes,
          status,
          from: from,
          now: DateTime.now(),
        )
      : keptAttributes;
  final enabled = kept(
    'custom_reminder_enabled',
    current.customReminderEnabled,
  );
  final next = EquipmentItem(
    id: current.id,
    diverId: current.diverId,
    name: values['name'] as String? ?? current.name,
    type: type,
    brand: kept('brand', current.brand),
    model: kept('model', current.model),
    serialNumber: kept('serial_number', current.serialNumber),
    status: status,
    purchaseDate: purchased
        ? today()
        : values.containsKey('purchase_date')
        ? calendarDay(values['purchase_date'])
        : current.purchaseDate,
    purchasePrice: kept('purchase_price', current.purchasePrice),
    purchaseCurrency:
        values['purchase_currency'] as String? ?? current.purchaseCurrency,
    lastServiceDate: current.lastServiceDate,
    serviceIntervalDays: current.serviceIntervalDays,
    notes: values['notes'] as String? ?? current.notes,
    isActive:
        status != EquipmentStatus.retired &&
        status != EquipmentStatus.sold &&
        status != EquipmentStatus.wanted &&
        // Gear not owned keeps the switch it is stored with (#3326), and
        // gear that becomes it starts in the kit, as in the editor.
        (status != EquipmentStatus.rental ||
            !current.isRental ||
            current.isActive),
    attributes: attributes,
    customReminderEnabled: enabled,
    customReminderDays: enabled == true
        ? (values['custom_reminder_days'] == null
              ? current.customReminderDays ?? reminderDayChoices
              : [
                  for (final day
                      in const FieldCodec.integerList().wire(
                            values['custom_reminder_days'],
                          )!
                          as List)
                    day as int,
                ])
        : null,
    parentEquipmentId:
        parent != null &&
            parent.id ==
                kept('parent_equipment_id', current.parentEquipmentId) &&
            // Turning a rental's switch off unfits nothing (#3326), so a part
            // already on it stays; a new one needs a host in the kit.
            (parent.isActive ||
                parent.isRental && parent.id == current.parentEquipmentId) &&
            parentTypesFor(type).contains(parent.type)
        ? parent.id
        : null,
    // Not agent-writable; carried so an unrelated edit keeps them. A
    // changed retailer clears them in the repository (issue #5140).
    sellerBuddyId: current.sellerBuddyId,
    sellerDiveCenterId: current.sellerDiveCenterId,
    buyerBuddyId: current.buyerBuddyId,
    buyerDiveCenterId: current.buyerDiveCenterId,
    salePrice: kept('sale_price', current.salePrice),
    saleCurrency: kept('sale_currency', current.saleCurrency),
    createdAt: current.createdAt,
  );
  return withSaleRules(next);
}

/// The document values a save of [next] changes that [values] did not name.
Map<String, Object?> derivedFields(
  EquipmentItem current,
  EquipmentItem next,
  Map<String, Object?> values,
) => {
  if (next.isActive != current.isActive) 'is_active': next.isActive,
  if (!values.containsKey('status') && next.status != current.status)
    'status': next.status.name,
  if (!values.containsKey('purchase_date') &&
      next.purchaseDate != current.purchaseDate)
    'purchase_date': calendarDate(next.purchaseDate),
  if (!values.containsKey('sale_price') && next.salePrice != current.salePrice)
    'sale_price': next.salePrice,
  if (!values.containsKey('sale_currency') &&
      next.saleCurrency != current.saleCurrency)
    'sale_currency': next.saleCurrency,
  if (next.buyerBuddyId != current.buyerBuddyId)
    'buyer_buddy_id': next.buyerBuddyId,
  if (next.buyerDiveCenterId != current.buyerDiveCenterId)
    'buyer_dive_center_id': next.buyerDiveCenterId,
  if (!values.containsKey('attributes') &&
      jsonEncode(attributeDocuments(next)) !=
          jsonEncode(attributeDocuments(current)))
    'attributes': attributeDocuments(next),
  if (!values.containsKey('custom_reminder_days') &&
      !_sameDays(next.customReminderDays, current.customReminderDays))
    'custom_reminder_days': next.customReminderDays,
  if (!values.containsKey('parent_equipment_id') &&
      next.parentEquipmentId != current.parentEquipmentId)
    'parent_equipment_id': next.parentEquipmentId,
};

/// Rows of other records a save of [next] over [current] rewrites: the
/// dive computer and transmitter rows whose name follows the item's, and
/// the service clocks an inspection date anchors.
Future<Map<String, int>> touchedBy(
  EquipmentItem current,
  EquipmentItem next,
) async {
  final id = current.id;
  // Every save mirrors the name, so a device already named apart from its
  // item is rewritten even when the name stays.
  final computers = await countRows(
    'dive_computers',
    'equipment_id = ?1 AND (name IS NOT ?2 OR notes IS NOT ?3)',
    id,
    [next.name, next.notes],
  );
  final keys = await countRows(
    'transmitters',
    'transmitter_equipment_id = ?1 AND label IS NOT ?2',
    id,
    [next.name],
  );
  final baselines = attributeServiceBaselines(
    current: next.attributes,
    previous: current.attributes,
  );
  final cleared = clearedServiceBaselines(
    current: next.attributes,
    previous: current.attributes,
  );
  var clocks = 0;
  if (baselines.isNotEmpty || cleared.isNotEmpty) {
    for (final s in await ServiceScheduleRepository().getSchedulesForEquipment(
      id,
    )) {
      final kind = s.serviceKindId;
      if (baselines.containsKey(kind) ||
          (cleared.containsKey(kind) && s.anchorDate == cleared[kind])) {
        clocks++;
      }
    }
  }
  return {
    if (computers > 0) 'dive_computers': computers,
    if (keys > 0) 'transmitters': keys,
    if (clocks > 0) 'service_schedules': clocks,
  };
}

/// The attributes [parsed] lists, a custom one keeping the id of the one
/// [current] holds under its key, in the order given.
List<EquipmentAttribute> _attributes(EquipmentItem current, Object? parsed) {
  final customIds = {
    for (final a in current.attributes)
      if (a.isCustom) a.key: a.id,
  };
  final items = ObjectListCodec.items(parsed);
  final customs = [
    for (final item in items)
      if (item['is_custom'] == true) item,
  ];
  return [
    for (final item in items)
      if (item['is_custom'] == true)
        EquipmentAttribute(
          id: customIds[item['key']] ?? '',
          equipmentId: current.id,
          key: item['key']! as String,
          isCustom: true,
          valueText: item['value_text'] as String?,
          valueNum: (item['value_num'] as num?)?.toDouble(),
          sortOrder: customs.indexOf(item),
        )
      else
        EquipmentAttribute.curated(
          equipmentId: current.id,
          key: item['key']! as String,
          valueText: item['value_text'] as String?,
          valueNum: (item['value_num'] as num?)?.toDouble(),
          valueUnit: item['value_unit'] as String?,
        ),
  ];
}

bool _sameDays(List<int>? a, List<int>? b) =>
    a == null || b == null ? a == b : a.join(',') == b.join(',');

/// Whether item [id] is in the kit once the changes earlier in the set
/// apply: a status an earlier update writes decides, else [stored]. A rental
/// written over one leaves it as [stored] too, by its switch (#3326).
bool inKitSoFar(
  SetSoFar soFar,
  String id, {
  required bool stored,
  required String storedStatus,
}) => switch (soFar.values[('equipment', id)]?['status']) {
  'rental' when storedStatus == 'rental' => stored,
  final String status => !const {'retired', 'sold', 'wanted'}.contains(status),
  _ => stored,
};

/// [item]'s status as the edit page shows it: a legacy row out of the kit
/// with an in-kit status reads as retired, so a save does not quietly put it
/// back (#636). Sold, lost, wanted and not owned keep their own, as on the
/// item page.
EquipmentStatus seededStatus(EquipmentItem item) => item.effectiveStatus;
