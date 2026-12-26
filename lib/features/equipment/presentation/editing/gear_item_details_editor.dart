import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_value_estimate.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_pick.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_ownership_end_field.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_status_change.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owned_for.dart';
import 'package:submersion/features/equipment/presentation/widgets/borrowed_from_field.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_attribute_form_section.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_move_sheet.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stage_specs_section.dart';
import 'package:submersion/features/equipment/presentation/widgets/first_stages_builder.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_name_row.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_offer_line.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_value_estimate_line.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_seller_field.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_custom_fields_section.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_dive_time_row.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_sharing_row.dart';
import 'package:submersion/features/equipment/presentation/widgets/keep_with_gear_switch.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';

/// Notes the price field leaves for the card's check: unreadable text in
/// it, which a Save must not take as no price.
const String _priceUnreadableKey = 'equipment.priceUnreadable';

/// Whether the Details card can be saved: its price is readable. Gear not
/// owned (issue #3326) shows no price, so none can hold up its Save.
bool gearDetailsValid(EditSession<EquipmentItem> session) =>
    session.recall<bool>(_priceUnreadableKey) != true ||
    session.valueOf(gearStatusField) == EquipmentStatus.rental;

/// The Details card's editor: status, what the item is fitted to, brand,
/// model, serial, its specification and appearance, its purchase, its
/// custom fields and who it is shared with. The counts and the time owned
/// are calculated, shown read only.
class GearItemDetailsEditor extends ConsumerStatefulWidget {
  const GearItemDetailsEditor({super.key, required this.session});

  final EditSession<EquipmentItem> session;

  @override
  ConsumerState<GearItemDetailsEditor> createState() =>
      _GearItemDetailsEditorState();
}

class _GearItemDetailsEditorState extends ConsumerState<GearItemDetailsEditor> {
  EditSession<EquipmentItem> get _session => widget.session;

  // Built in initState, never lazily: a wanted or not owned item hides its
  // serial, and a binding first made in dispose would listen to a session
  // already gone.
  late final FieldTextBinding<EquipmentItem, String?> _brand;
  late final FieldTextBinding<EquipmentItem, String?> _model;
  late final FieldTextBinding<EquipmentItem, String?> _serial;
  late final TextEditingController _price;
  late final TextEditingController _currency;

  /// The currency the item had when the editor opened, kept at the top of
  /// the list when it is not a preset.
  late final String _initialCurrency;

  FieldTextBinding<EquipmentItem, String?> _bind(
    EditField<EquipmentItem, String?> field,
  ) => FieldTextBinding<EquipmentItem, String?>.plain(
    session: _session,
    field: field,
    format: (v) => v ?? '',
  );

  @override
  void initState() {
    super.initState();
    _brand = _bind(gearBrandField);
    _model = _bind(gearModelField);
    _serial = _bind(gearSerialField);
    final price = _session.valueOf(gearPriceField);
    _initialCurrency = price.currency;
    // The field opens on the last readable price, so nothing unreadable is
    // left in it: a flag left by an earlier opening would block the Save
    // with no error to see.
    _session.remember(_priceUnreadableKey, null);
    // Seeded in the diver's decimal convention, read back the same way, so
    // an untouched price is not misread (#1091).
    _price = TextEditingController(
      text: price.price == null ? '' : formatDecimalForInput(price.price!),
    )..addListener(_priceTyped);
    _currency = TextEditingController(text: price.currency)
      ..addListener(_currencyTyped);
  }

  @override
  void dispose() {
    _brand.dispose();
    _model.dispose();
    _serial.dispose();
    _price.dispose();
    _currency.dispose();
    super.dispose();
  }

  /// The diver's default currency, for a currency left blank.
  String get _fallbackCurrency =>
      normalizeCurrencyCode(ref.read(defaultCurrencyProvider), fallback: 'USD');

  /// A readable price is the item's; blank is none; unreadable text keeps
  /// the last readable one and blocks the Save until it is fixed.
  void _priceTyped() {
    final now = _session.valueOf(gearPriceField);
    switch (readNumber(_price.text)) {
      case NumberValue(:final value):
        _session
          ..remember(_priceUnreadableKey, null)
          ..set(gearPriceField, (price: value, currency: now.currency));
      case NumberBlank():
        _session
          ..remember(_priceUnreadableKey, null)
          ..set(gearPriceField, (price: null, currency: now.currency));
      case NumberInvalid():
        _session.remember(_priceUnreadableKey, true);
    }
    setState(() {});
  }

  void _currencyTyped() {
    final now = _session.valueOf(gearPriceField);
    _session.set(gearPriceField, (
      price: now.price,
      currency: gearCurrencyOrDefault(
        _currency.text,
        _fallbackCurrency,
        unresolved: _initialCurrency.trim().isEmpty
            ? _fallbackCurrency
            : _initialCurrency,
      ),
    ));
  }

  Future<void> _pickPurchaseDate() async {
    final date = await showAppDatePicker(
      context: context,
      initialDate: _session.valueOf(gearPurchaseDateField) ?? DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
    );
    if (date != null) _session.set(gearPurchaseDateField, date);
  }

  /// The catalogue attributes the sitting holds, by key, for the item's
  /// type.
  Map<String, EquipmentAttribute> _attributes(EquipmentType type) => {
    for (final def in EquipmentAttributeCatalog.attributesFor(type))
      def.key: ?_session.valueOf(gearAttributeField(def.key)),
  };

  void _attributeChanged(EquipmentAttribute attr) =>
      _session.set(gearAttributeField(attr.key), attr);

  void _attributeCleared(String key) =>
      _session.set(gearAttributeField(key), null);

  /// Holds the set's own first-stage values for [stages], once the diver
  /// has settled what to keep where the two differ.
  Future<void> _moveToFirstStage(List<EquipmentItem> stages) async {
    final targets = await chooseFirstStageMove(
      context,
      set: _session.working,
      stages: stages,
    );
    if (targets != null) holdFirstStageMove(_session, targets);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final catalogue = ref.watch(equipmentCatalogueProvider).value;
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final working = _session.working;
        final type = working.type;
        final wanted = working.isWanted;
        // Hides all that belongs to owning it (issue #3326).
        final notOwned = working.isRental;
        final attributes = _attributes(type);
        final purchaseDate = _session.valueOf(gearPurchaseDateField);
        final estimateOffers = <String, GearValueEstimate>{};
        final estimatedFrom = <String, String>{};
        for (final key in gearEstimableKeys) {
          if (isGearValueEstimated(working, key)) {
            final from = working.catalogueAnswers.estimates[key]!.from;
            estimatedFrom[key] = switch (catalogue?.byId(from)) {
              final record? => gearEstimateModelName(record),
              null => from,
            };
          } else if (catalogue != null && !notOwned) {
            if (estimateGearValue(working, catalogue, key) case final offer?) {
              estimateOffers[key] = offer;
            }
          }
        }
        Widget attributeSection(
          AttributeGroup group, {
          Set<String> hiddenKeys = const {},
        }) => EquipmentAttributeFormSection(
          // A catalogue review sets values the inputs took once: a new
          // revision rebuilds them (issue #5118).
          key: ValueKey(
            'gear-attrs-${group.name}-${type.name}-'
            '${gearCatalogueRevision(_session)}',
          ),
          type: type,
          group: group,
          values: attributes,
          units: units,
          onChanged: _attributeChanged,
          onCleared: _attributeCleared,
          estimateOffers: estimateOffers,
          estimatedFrom: estimatedFrom,
          onUseEstimate: (estimate) =>
              holdGearValueEstimate(_session, estimate),
          hiddenKeys: hiddenKeys,
          fieldOverrides: {
            // Who sold it: a buddy, a dive centre or a typed name
            // (issue #5140).
            EquipmentAttrKeys.retailer: EquipmentSellerField(
              value: _session.valueOf(gearSellerField),
              onChanged: (v) => _session.set(gearSellerField, v),
            ),
          },
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CalculatedRows(
              item: working,
              counted: !_session.isNew && !working.isFillCard,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<EquipmentStatus>(
              key: const ValueKey('gear-edit-status'),
              initialValue: _session.valueOf(gearStatusField),
              decoration: InputDecoration(
                labelText: l10n.equipment_edit_statusLabel,
                prefixIcon: const Icon(Icons.flag),
                // What a rental is, said where it is chosen (issue #5838).
                helperText: notOwned
                    ? l10n.equipment_edit_statusRentalHelper
                    : null,
                helperMaxLines: 4,
              ),
              items: [
                for (final status in EquipmentStatus.values)
                  // Gear not owned is retired by the switch below (#3326).
                  if (!notOwned || status != EquipmentStatus.retired)
                    DropdownMenuItem(
                      value: status,
                      child: Text(status.localizedName(l10n)),
                    ),
              ],
              // With it when the item left the diver's hands (issue #5588).
              onChanged: (value) {
                if (value != null) setGearStatus(_session, value);
              },
            ),
            GearOwnershipEndField(session: _session, units: units),
            if (notOwned) ...[
              const SizedBox(height: Spacing.s8),
              KeepWithGearSwitch(
                key: const ValueKey('gear-edit-keep-with-gear'),
                value: _session.valueOf(gearKeptField),
                onChanged: (kept) => _session.set(gearKeptField, kept),
              ),
              const SizedBox(height: Spacing.s8),
              BorrowedFromField(
                value: working.borrowedFrom ?? '',
                onChanged: (from) => _attributeChanged(
                  EquipmentAttribute.curated(
                    equipmentId: working.id,
                    key: EquipmentAttrKeys.borrowedFrom,
                    valueText: from.trim(),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            // What the item is fitted to, for the child types only (v202).
            // Gear outside the diver's kit (#2025, #3326) is fitted into
            // nothing of theirs.
            if (!working.isOutsideKit && parentTypesFor(type).isNotEmpty) ...[
              _ParentPicker(session: _session, type: type),
              const SizedBox(height: 16),
            ],
            GearCatalogueNameRow(
              type: type,
              brand: _brand.controller,
              model: _model.controller,
              // An existing item keeps its type, so it browses only a type
              // the catalogue has models of (final review of #5301).
              onBrowse:
                  _session.isNew ||
                      (ref
                              .watch(equipmentCatalogueProvider)
                              .value
                              ?.typeCounts
                              .containsKey(type) ??
                          false)
                  ? () => pickGearFromCatalogue(context, ref, _session)
                  : null,
            ),
            // The catalogue has the model typed (issue #5118).
            GearCatalogueOfferLine(session: _session),
            const SizedBox(height: 16),
            // A regulator set has its first stage's connection, ports and
            // ratings, read only, in place of the inputs (issue #5807).
            FirstStagesBuilder(
              item: working,
              session: _session,
              builder: (context, stages) {
                final firstStages = stages ?? const <EquipmentItem>[];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    attributeSection(
                      AttributeGroup.spec,
                      hiddenKeys: {
                        if (firstStages.isNotEmpty) ...kFirstStageSpecKeys,
                      },
                    ),
                    if (firstStages.isNotEmpty) ...[
                      FirstStageSpecsSection(
                        set: working,
                        stages: firstStages,
                        units: units,
                        onMove: () => _moveToFirstStage(firstStages),
                      ),
                      const SizedBox(height: Spacing.s16),
                    ],
                  ],
                );
              },
            ),
            // The item's colour and its place on the figure (#2326, #4493).
            attributeSection(AttributeGroup.appearance),
            // A serial once the gear is the diver's (#2025, #3326).
            if (working.isOwnGear)
              TextField(
                key: const ValueKey('gear-edit-serial'),
                controller: _serial.controller,
                decoration: InputDecoration(
                  labelText: l10n.equipment_edit_serialNumberLabel,
                  prefixIcon: const Icon(Icons.numbers),
                ),
              ),
            // The firmware it runs and its maker's firmware page (#5104).
            if (EquipmentAttributeCatalog.hasFirmware(type)) ...[
              const SizedBox(height: 16),
              attributeSection(AttributeGroup.firmware),
            ],
            // Gear the diver does not own (issues #3326, #5838) has no purchase
            // to record; values stored before stay as they are.
            if (!notOwned) ...[
              const SizedBox(height: 24),
              Text(
                l10n.equipment_edit_purchaseInfoTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              // A purchase date waits for the purchase (#2025); a date set
              // stays and comes back when the status changes.
              if (!wanted) ...[
                OutlinedButton.icon(
                  key: const ValueKey('gear-edit-purchase-date'),
                  onPressed: _pickPurchaseDate,
                  icon: const Icon(Icons.calendar_today),
                  label: Text(
                    purchaseDate != null
                        ? units.formatDate(purchaseDate)
                        : l10n.equipment_edit_selectDate,
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
                if (purchaseDate != null)
                  TextButton(
                    onPressed: () => _session.set(gearPurchaseDateField, null),
                    child: Text(l10n.equipment_edit_clearDate),
                  ),
                const SizedBox(height: 16),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _currency,
                      builder: (context, value, _) {
                        final symbol = moneySymbol(value.text);
                        return TextField(
                          key: const ValueKey('equipment-purchase-price'),
                          controller: _price,
                          decoration: InputDecoration(
                            labelText: wanted
                                ? l10n.equipment_edit_expectedPriceLabel
                                : l10n.equipment_edit_purchasePriceLabel,
                            prefixText: symbol.isEmpty ? null : '$symbol ',
                            errorText: invalidNumberText(context, _price.text),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    // Every ISO currency, the diver's preferred ones first,
                    // searchable by code or name; any other code can still be
                    // typed. The stored code leads the list when it is not a
                    // preferred one, so it stays visible and re-selectable.
                    child: DropdownMenu<String>(
                      controller: _currency,
                      expandedInsets: EdgeInsets.zero,
                      requestFocusOnTap: true,
                      enableFilter: true,
                      filterCallback: filterCurrencyMenuEntries,
                      searchCallback: searchCurrencyMenuEntries,
                      label: Text(l10n.equipment_edit_currencyLabel),
                      dropdownMenuEntries: currencyMenuEntries(
                        allCurrencyCodesWith(
                          _initialCurrency,
                          preferred: ref.watch(preferredCurrencyCodesProvider),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // The receipt trail (#1517), kept with the date and price.
              attributeSection(AttributeGroup.purchase),
              const SizedBox(height: 16),
            ] else
              const SizedBox(height: Spacing.s16),
            EquipmentCustomFieldsSection(
              fields: _session.valueOf(gearCustomFieldsField),
              onChanged: (fields) =>
                  _session.set(gearCustomFieldsField, fields),
            ),
            EquipmentSharingRow(equipment: working, editing: _session),
          ],
        );
      },
    );
  }
}

/// The item it is fitted to, among the active items whose type can hold
/// one of [type]. The stored parent stays while they load.
class _ParentPicker extends ConsumerWidget {
  const _ParentPicker({required this.session, required this.type});

  final EditSession<EquipmentItem> session;
  final EquipmentType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final parentId = session.valueOf(gearParentField);
    final candidates = [
      for (final e
          in ref.watch(activeEquipmentProvider).valueOrNull ??
              const <EquipmentItem>[])
        if (e.id != session.stored.id && parentTypesFor(type).contains(e.type))
          e,
    ];
    final known = candidates.any((e) => e.id == parentId);
    return DropdownButtonFormField<String?>(
      key: const Key('equipment-parent-picker'),
      initialValue: known ? parentId : null,
      decoration: InputDecoration(
        labelText: l10n.equipment_edit_parentLabel,
        prefixIcon: const Icon(Icons.account_tree_outlined),
      ),
      items: [
        DropdownMenuItem<String?>(
          value: null,
          child: Text(l10n.equipment_edit_parentNone),
        ),
        for (final e in candidates)
          DropdownMenuItem<String?>(
            value: e.id,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ServiceStatusIndicatorFor(
                  equipmentId: e.id,
                  density: ServiceIndicatorDensity.dot,
                ),
                const SizedBox(width: 6),
                Flexible(child: Text(e.name, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
      ],
      onChanged: (value) => session.set(gearParentField, value),
    );
  }
}

/// The card's calculated rows, read only: the dives, time and trips the
/// item has been on, unless it is not [counted] (a new item, which nothing
/// is stored under yet), and how long it has been owned.
class _CalculatedRows extends ConsumerWidget {
  const _CalculatedRows({required this.item, required this.counted});

  final EquipmentItem item;
  final bool counted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final dives = counted
        ? ref.watch(equipmentDiveCountProvider(item.id)).value
        : null;
    final trips = counted
        ? ref.watch(equipmentTripCountProvider(item.id)).value
        : null;
    final owned = item.ownershipDuration;
    return DetailRowGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dives != null)
            DetailRow.text(
              label: l10n.equipment_detail_divesLabel,
              value: dives == 1
                  ? l10n.equipment_detail_divesCountSingular(dives)
                  : l10n.equipment_detail_divesCountPlural(dives),
            ),
          if (counted) EquipmentDiveTimeRow(equipmentId: item.id),
          if (trips != null)
            DetailRow.text(
              label: l10n.equipment_detail_tripsLabel,
              value: trips == 1
                  ? l10n.equipment_detail_tripsCountSingular(trips)
                  : l10n.equipment_detail_tripsCountPlural(trips),
            ),
          if (owned != null)
            DetailRow.text(
              label: l10n.equipment_detail_ownedForLabel,
              value: equipmentOwnedForText(l10n, owned),
            ),
        ],
      ),
    );
  }
}
