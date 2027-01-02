import 'package:collection/collection.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_value_estimate.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_colors.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';

/// The gear item page's values a sitting edits, and the rules its form
/// keeps (issue #4527, phase 3, plan 6).

final String _header = GearItemCardId.header.name;
final String _details = GearItemCardId.details.name;
final String _serviceClocks = GearItemCardId.serviceClocks.name;
final String _photos = GearItemCardId.photos.name;
final String _notes = GearItemCardId.notes.name;

const Object _keep = Object();

T? _or<T>(Object? value, T? kept) =>
    identical(value, _keep) ? kept : value as T?;

/// [e] with the given values, every other one kept. [EquipmentItem.copyWith]
/// cannot clear most values, so the fields build the item whole, as the
/// old edit form's save did.
EquipmentItem _with(
  EquipmentItem e, {
  String? name,
  EquipmentType? type,
  Object? brand = _keep,
  Object? model = _keep,
  Object? serialNumber = _keep,
  EquipmentStatus? status,
  bool? isActive,
  Object? purchaseDate = _keep,
  Object? purchasePrice = _keep,
  String? purchaseCurrency,
  String? notes,
  List<EquipmentAttribute>? attributes,
  Object? customReminderEnabled = _keep,
  Object? customReminderDays = _keep,
  Object? parentEquipmentId = _keep,
  Object? coverMediaId = _keep,
  Object? catalogueId = _keep,
  EquipmentCatalogueAnswers? catalogueAnswers,
  Object? sellerBuddyId = _keep,
  Object? sellerDiveCenterId = _keep,
  Object? buyerBuddyId = _keep,
  Object? buyerDiveCenterId = _keep,
  Object? salePrice = _keep,
  Object? saleCurrency = _keep,
}) => EquipmentItem(
  id: e.id,
  diverId: e.diverId,
  name: name ?? e.name,
  type: type ?? e.type,
  brand: _or<String>(brand, e.brand),
  model: _or<String>(model, e.model),
  serialNumber: _or<String>(serialNumber, e.serialNumber),
  status: status ?? e.status,
  purchaseDate: _or<DateTime>(purchaseDate, e.purchaseDate),
  purchasePrice: _or<double>(purchasePrice, e.purchasePrice),
  purchaseCurrency: purchaseCurrency ?? e.purchaseCurrency,
  lastServiceDate: e.lastServiceDate,
  serviceIntervalDays: e.serviceIntervalDays,
  notes: notes ?? e.notes,
  isActive: isActive ?? e.isActive,
  attributes: attributes ?? e.attributes,
  customReminderEnabled: _or<bool>(
    customReminderEnabled,
    e.customReminderEnabled,
  ),
  customReminderDays: _or<List<int>>(customReminderDays, e.customReminderDays),
  parentEquipmentId: _or<String>(parentEquipmentId, e.parentEquipmentId),
  coverMediaId: _or<String>(coverMediaId, e.coverMediaId),
  catalogueId: _or<String>(catalogueId, e.catalogueId),
  catalogueAnswers: catalogueAnswers ?? e.catalogueAnswers,
  sellerBuddyId: _or<String>(sellerBuddyId, e.sellerBuddyId),
  sellerDiveCenterId: _or<String>(sellerDiveCenterId, e.sellerDiveCenterId),
  buyerBuddyId: _or<String>(buyerBuddyId, e.buyerBuddyId),
  buyerDiveCenterId: _or<String>(buyerDiveCenterId, e.buyerDiveCenterId),
  salePrice: _or<double>(salePrice, e.salePrice),
  saleCurrency: _or<String>(saleCurrency, e.saleCurrency),
  createdAt: e.createdAt,
);

/// A blank optional value is stored as none, as the form stored it.
String? _orNone(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

bool _sameText(String? a, String? b) => _orNone(a) == _orNone(b);

EditField<EquipmentItem, String?> _optionalText(
  String id,
  String? Function(EquipmentItem e) read,
  EquipmentItem Function(EquipmentItem e, String? v) write,
) => EditField<EquipmentItem, String?>(
  id: id,
  cardId: _details,
  read: read,
  write: (e, v) => write(e, _orNone(v)),
  equals: _sameText,
);

/// The item's name, required, shown in the bar and edited on the header.
final gearNameField = EditField<EquipmentItem, String>(
  id: 'name',
  cardId: _header,
  read: (e) => e.name,
  write: (e, v) => _with(e, name: v.trim()),
  equals: (a, b) => a.trim() == b.trim(),
);

/// The item's type. Picking one also sets the parent, through
/// [gearParentAfterType], in the header's editor.
final gearTypeField = EditField<EquipmentItem, EquipmentType>(
  id: 'type',
  cardId: _header,
  read: (e) => e.type,
  write: (e, v) => _with(e, type: v),
);

/// The item's status. Setting it also sets whether the item is in the kit:
/// retired, sold and wanted gear is out of it (#636, #2025), and gear that
/// becomes a rental starts in it ([gearKeptField]). Read as the item page
/// shows it ([gearShownStatus]), so an untouched legacy row is not written.
final gearStatusField = EditField<EquipmentItem, EquipmentStatus>(
  id: 'status',
  cardId: _details,
  read: gearShownStatus,
  write: (e, v) => _with(
    e,
    status: v,
    isActive: gearIsActive(v, kept: !e.isRental || e.isActive),
  ),
);

/// Whether gear the diver does not own is kept with their own (issue #3326):
/// in the gear list, sets and trips. Only a rental has the choice, so any
/// other item reads as kept, which is how one that becomes a rental starts,
/// and a write leaves it alone.
final gearKeptField = EditField<EquipmentItem, bool>(
  id: 'kept',
  cardId: _details,
  read: (e) => !e.isRental || e.isActive,
  write: (e, v) => e.isRental ? _with(e, isActive: v) : e,
);

/// The item this one is installed in.
final gearParentField = EditField<EquipmentItem, String?>(
  id: 'parent',
  cardId: _details,
  read: (e) => e.parentEquipmentId,
  write: (e, v) => _with(e, parentEquipmentId: v),
);

final gearBrandField = _optionalText(
  'brand',
  (e) => e.brand,
  (e, v) => _with(e, brand: v),
);

final gearModelField = _optionalText(
  'model',
  (e) => e.model,
  (e, v) => _with(e, model: v),
);

final gearSerialField = _optionalText(
  'serial',
  (e) => e.serialNumber,
  (e, v) => _with(e, serialNumber: v),
);

final Map<String, EditField<EquipmentItem, EquipmentAttribute?>>
_attributeFields = {};

bool _sameAttributeValue(EquipmentAttribute? a, EquipmentAttribute? b) {
  final aHas = a != null && a.hasContent;
  final bHas = b != null && b.hasContent;
  if (!aHas || !bHas) return aHas == bHas;
  return a.valueText == b.valueText &&
      a.valueNum == b.valueNum &&
      a.valueUnit == b.valueUnit;
}

/// The catalogue attribute [key] of the item: one field per key, so a
/// sitting that sets one leaves every other as stored at Save. Null, or an
/// attribute with no content, removes it.
EditField<EquipmentItem, EquipmentAttribute?> gearAttributeField(String key) =>
    _attributeFields.putIfAbsent(
      key,
      () => EditField<EquipmentItem, EquipmentAttribute?>(
        id: 'attr:$key',
        cardId: _details,
        read: (e) =>
            e.attributes.firstWhereOrNull((a) => !a.isCustom && a.key == key),
        write: (e, v) => _with(
          e,
          attributes: [
            for (final a in e.attributes)
              if (a.isCustom || a.key != key) a,
            if (v != null && v.hasContent)
              v.copyWith(equipmentId: e.id, key: key, isCustom: false),
          ],
        ),
        equals: _sameAttributeValue,
      ),
    );

/// The item's custom fields in their order, a colour on a type without one
/// among them (#2520), as the form loaded them.
final gearCustomFieldsField =
    EditField<EquipmentItem, List<EquipmentAttribute>>(
      id: 'customFields',
      cardId: _details,
      read: (e) =>
          keepStrayColorAsCustom(
              e.type,
              e.attributes,
            ).where((a) => a.isCustom).toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      write: (e, v) => _with(
        e,
        attributes: [
          for (final a in keepStrayColorAsCustom(e.type, e.attributes))
            if (!a.isCustom) a,
          ...v,
        ],
      ),
      equals: const ListEquality<EquipmentAttribute>().equals,
    );

/// Who sold the item (issue #5140), or bought it (issue #6254): a linked
/// buddy or dive centre, or none, with the name, which is the `retailer` or
/// `buyer` attribute either way.
typedef GearSeller = ({String? buddyId, String? centerId, String name});

String _trimmedName(GearSeller v) => v.name.trim();

/// The [role] contact as one value, so a pick that sets a link and its name
/// is one change. A blank name with no link removes the name's row.
EditField<EquipmentItem, GearSeller> _contactField(GearContactRole role) =>
    EditField<EquipmentItem, GearSeller>(
      id: role.name,
      cardId: _details,
      read: (e) => (
        buddyId: role.buddyIdOf(e),
        centerId: role.diveCenterIdOf(e),
        name: e.attrText(role.attrKey) ?? '',
      ),
      write: (e, v) {
        final name = _trimmedName(v);
        final attributes = [
          for (final a in e.attributes)
            if (a.isCustom || a.key != role.attrKey) a,
          if (name.isNotEmpty)
            EquipmentAttribute.curated(
              equipmentId: e.id,
              key: role.attrKey,
              valueText: name,
            ),
        ];
        return switch (role) {
          GearContactRole.seller => _with(
            e,
            sellerBuddyId: v.buddyId,
            sellerDiveCenterId: v.centerId,
            attributes: attributes,
          ),
          GearContactRole.buyer => _with(
            e,
            buyerBuddyId: v.buddyId,
            buyerDiveCenterId: v.centerId,
            attributes: attributes,
          ),
        };
      },
      equals: (a, b) =>
          a.buddyId == b.buddyId &&
          a.centerId == b.centerId &&
          _trimmedName(a) == _trimmedName(b),
    );

final gearSellerField = _contactField(GearContactRole.seller);

/// Who bought a Sold item (issue #6254).
final gearBuyerField = _contactField(GearContactRole.buyer);

final gearPurchaseDateField = EditField<EquipmentItem, DateTime?>(
  id: 'purchaseDate',
  cardId: _details,
  read: (e) => e.purchaseDate,
  write: (e, v) => _with(e, purchaseDate: v),
);

/// The price paid (or expected, for wanted gear) and its currency: one
/// value, so the pair is one change.
typedef GearPrice = ({double? price, String currency});

final gearPriceField = EditField<EquipmentItem, GearPrice>(
  id: 'price',
  cardId: _details,
  read: (e) => (price: e.purchasePrice, currency: e.purchaseCurrency),
  write: (e, v) =>
      _with(e, purchasePrice: v.price, purchaseCurrency: v.currency.trim()),
  equals: (a, b) =>
      a.price == b.price && a.currency.trim() == b.currency.trim(),
);

/// What a Sold item sold for (issue #6254); no currency when no price is
/// stored.
typedef GearSalePrice = ({double? price, String? currency});

/// A currency with no price is not a sale, so it is neither stored nor a
/// change.
final gearSalePriceField = EditField<EquipmentItem, GearSalePrice>(
  id: 'salePrice',
  cardId: _details,
  read: (e) => (price: e.salePrice, currency: e.saleCurrency),
  write: (e, v) => _with(
    e,
    salePrice: v.price,
    saleCurrency: v.price == null ? null : _orNone(v.currency),
  ),
  equals: (a, b) =>
      a.price == b.price &&
      (a.price == null || _sameText(a.currency, b.currency)),
);

/// Whether the item's service reminders follow the diver's settings (null),
/// its own days (true) or none (false), and those days.
typedef GearCustomReminder = ({bool? enabled, List<int>? days});

final gearCustomReminderField = EditField<EquipmentItem, GearCustomReminder>(
  id: 'customReminder',
  cardId: _serviceClocks,
  read: (e) => (enabled: e.customReminderEnabled, days: e.customReminderDays),
  // Days are kept only while the item has its own, as the form saved them.
  write: (e, v) => _with(
    e,
    customReminderEnabled: v.enabled,
    customReminderDays: v.enabled == true ? v.days : null,
  ),
  // The days are a set: the same days in another order are no change.
  equals: (a, b) =>
      a.enabled == b.enabled &&
      (a.enabled != true ||
          const SetEquality<int>().equals(a.days?.toSet(), b.days?.toSet())),
);

/// The photo that stands for the item, chosen on the Photos card.
final gearCoverField = EditField<EquipmentItem, String?>(
  id: 'cover',
  cardId: _photos,
  read: (e) => e.coverMediaId,
  write: (e, v) => _with(e, coverMediaId: v),
);

/// The equipment catalogue record the item is (issue #5118). Set by
/// applying a catalogue review, cleared by Unlink or by a Save whose brand
/// and model no longer name the record; never typed.
final gearCatalogueIdField = EditField<EquipmentItem, String?>(
  id: 'catalogueId',
  cardId: _details,
  read: (e) => e.catalogueId,
  write: (e, v) => _with(e, catalogueId: v),
);

/// What the diver settled about catalogue records for the item: "Not this
/// model", and empty fields left unticked (issue #5118).
final gearCatalogueAnswersField =
    EditField<EquipmentItem, EquipmentCatalogueAnswers>(
      id: 'catalogueAnswers',
      cardId: _details,
      read: (e) => e.catalogueAnswers,
      write: (e, v) => _with(e, catalogueAnswers: v),
    );

/// [item] with the catalogue link it keeps at Save: dropped when [catalogue]
/// holds the linked record and the item's brand and model no longer name
/// it ([catalogueIdAfterRename]). The values taken from it stay. With
/// [stored], the rule applies only when the sitting changed the brand or
/// the model: a later catalogue that respells a model must not unlink an
/// item whose name the diver did not touch.
EquipmentItem gearItemCatalogueAtSave(
  EquipmentItem item,
  EquipmentCatalogue catalogue, {
  EquipmentItem? stored,
}) {
  final live = _withLiveEstimates(item);
  if (stored != null &&
      _sameText(stored.brand, live.brand) &&
      _sameText(stored.model, live.model)) {
    return live;
  }
  final kept = catalogueIdAfterRename(live, catalogue);
  // A dropped link forgets what the diver saw of its record (issue #5218).
  return kept == live.catalogueId
      ? live
      : _with(
          live,
          catalogueId: kept,
          catalogueAnswers: live.catalogueAnswers.withSeenOnlyFor(kept),
        );
}

/// [item] without estimate marks its values no longer match (issue #5145):
/// a value typed over an estimate, or taken from the catalogue, is the
/// diver's own from then on.
EquipmentItem _withLiveEstimates(EquipmentItem item) {
  final answers = item.catalogueAnswers;
  final stale = [
    for (final key in answers.estimates.keys)
      if (!isGearValueEstimated(item, key)) key,
  ];
  if (stale.isEmpty) return item;
  return _with(
    item,
    catalogueAnswers: stale.fold<EquipmentCatalogueAnswers>(
      answers,
      (kept, key) => kept.withoutEstimate(key),
    ),
  );
}

final gearNotesField = EditField<EquipmentItem, String>(
  id: 'notes',
  cardId: _notes,
  read: (e) => e.notes,
  write: (e, v) => _with(e, notes: v.trim()),
  equals: (a, b) => a.trim() == b.trim(),
);

/// Whether [name] can be saved: something other than spaces.
bool gearNameValid(String name) => name.trim().isNotEmpty;

/// Whether gear of [status] is in the kit. Retired, sold and wanted gear is
/// not, so it leaves the active pickers (#636, #2025), and gear the diver
/// does not own is in it while it is [kept] with their own (#3326).
bool gearIsActive(EquipmentStatus status, {bool kept = true}) =>
    (kept || status != EquipmentStatus.rental) &&
    status != EquipmentStatus.retired &&
    status != EquipmentStatus.sold &&
    status != EquipmentStatus.wanted;

/// The status the item is shown with: a legacy row out of the kit with a status
/// that does not say so shows as Retired, so saving it does not bring it back
/// (#636). Sold, lost, wanted and not owned keep their own, as on the item page
/// ([EquipmentItem.effectiveStatus]), so an inactive Lost row's date reads Lost
/// on in both places (issue #5588).
EquipmentStatus gearShownStatus(EquipmentItem item) => item.effectiveStatus;

/// The parent to keep once the type is [type]: [parentId] only when it
/// names one of [candidates], the active items, whose type can hold [type].
/// While [candidates] are still loading (null) the id is kept, as the form
/// kept it: a quick change must not drop a link never checked. A type that
/// is fitted to nothing keeps none.
String? gearParentAfterType(
  EquipmentType type,
  String? parentId,
  List<EquipmentItem>? candidates,
) {
  if (parentId == null) return null;
  final allowed = parentTypesFor(type);
  if (allowed.isEmpty) return null;
  if (candidates == null) return parentId;
  return candidates.any((e) => e.id == parentId && allowed.contains(e.type))
      ? parentId
      : null;
}

/// The attributes an item of [type] is saved with: the type's
/// catalogue attributes with content, in catalogue order, then the custom
/// fields de-duplicated by their trimmed key (the first wins, since the
/// schema allows one per key) with their order re-packed.
List<EquipmentAttribute> gearAttributesToSave(
  EquipmentType type,
  List<EquipmentAttribute> catalogue,
  List<EquipmentAttribute> custom,
) {
  final byKey = {
    for (final a in catalogue)
      if (!a.isCustom) a.key: a,
  };
  final seen = <String>{};
  final kept = <EquipmentAttribute>[];
  for (final field in custom) {
    final key = field.key.trim();
    if (key.isEmpty || !field.hasValue || !seen.add(key)) continue;
    kept.add(field.copyWith(key: key, sortOrder: kept.length));
  }
  return [
    for (final def in EquipmentAttributeCatalog.attributesFor(type))
      if (byKey[def.key] case final attr? when attr.hasContent) attr,
    ...kept,
  ];
}

/// [merged], the sitting's item, as the form would have saved it, touching only
/// what the sitting changed: a new type keeps only its catalogue attributes
/// (a colour on a type without one kept as a custom field), and edited
/// custom fields are de-duplicated by key with their order re-packed
/// ([gearAttributesToSave]). An attribute the sitting never touched is
/// written as stored, a key this build's catalogue lacks included. [stored]
/// itself when the sitting changed nothing on the row.
EquipmentItem gearItemToSave(EquipmentItem stored, EquipmentItem merged) {
  if (merged == stored) return stored;
  List<EquipmentAttribute> customOf(EquipmentItem e) =>
      e.attributes.where((a) => a.isCustom).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  final typeChanged = merged.type != stored.type;
  final customChanged = !const ListEquality<EquipmentAttribute>().equals(
    customOf(merged),
    customOf(stored),
  );
  if (!typeChanged && !customChanged) return merged;
  final attributes = typeChanged
      ? keepStrayColorAsCustom(merged.type, merged.attributes)
      : merged.attributes;
  final curated = attributes.where((a) => !a.isCustom).toList();
  final custom = attributes.where((a) => a.isCustom).toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  if (typeChanged) {
    return _with(
      merged,
      attributes: gearAttributesToSave(merged.type, curated, custom),
    );
  }
  // Only the custom fields changed: the curated ones go as they are.
  return _with(
    merged,
    attributes: [
      ...curated,
      ...gearAttributesToSave(merged.type, const [], custom),
    ],
  );
}

/// [item] as its page would save it after the diver only changed its type to
/// [type]: with the new type's attributes ([gearItemToSave]), and still
/// fitted to its host only where [active] says that can hold the new type
/// ([gearParentAfterType]).
EquipmentItem gearItemRetyped(
  EquipmentItem item,
  EquipmentType type,
  List<EquipmentItem> active,
) => gearItemToSave(
  item,
  _with(
    item,
    type: type,
    parentEquipmentId: gearParentAfterType(
      type,
      item.parentEquipmentId,
      active,
    ),
  ),
);

/// [days] with [day] switched: added, or removed unless it is the last.
/// In ascending order, as the chips show them.
List<int> gearReminderDaysToggled(List<int> days, int day) {
  if (!days.contains(day)) return [...days, day]..sort();
  if (days.length == 1) return days;
  return [
    for (final d in days)
      if (d != day) d,
  ]..sort();
}

/// The code the currency field saves: [fallback] when it is blank, the code
/// the typed text stands for ([resolveTypedCurrency]), and [unresolved] when
/// the text names several currencies or none, so a name is never saved as a
/// code.
String gearCurrencyOrDefault(
  String typed,
  String fallback, {
  required String unresolved,
}) {
  if (typed.trim().isEmpty) return fallback;
  return resolveTypedCurrency(typed) ?? unresolved;
}
