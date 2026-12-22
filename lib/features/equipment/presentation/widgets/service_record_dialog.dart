import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/built_ins/visible_built_ins.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/default_service_cost_resolver.dart';
import 'package:submersion/features/equipment/domain/services/service_time_of_day.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/service_category_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_date_time_fields.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Service Record Dialog for Add/Edit
class ServiceRecordDialog extends ConsumerStatefulWidget {
  final String equipmentId;
  final ServiceRecord? existingRecord;

  /// Pre-selects which service clock this record fulfills.
  final String? serviceKindId;

  /// Takes the record: an item page's sitting holds it until its Save
  /// (issue #4527, phase 3).
  final Future<void> Function(ServiceRecord) onSave;

  /// The clock this service is logged for as an item page's sitting holds
  /// it, unsaved: its intervals, not the stored clock's, say whether the
  /// service has a time of day (issue #5851). Null reads the stored clocks.
  final ServiceSchedule? heldClock;

  const ServiceRecordDialog({
    super.key,
    required this.equipmentId,
    this.existingRecord,
    this.serviceKindId,
    this.heldClock,
    required this.onSave,
  });

  @override
  ConsumerState<ServiceRecordDialog> createState() =>
      _ServiceRecordDialogState();
}

class _ServiceRecordDialogState extends ConsumerState<ServiceRecordDialog> {
  final _formKey = GlobalKey<FormState>();
  late ServiceCategory _serviceCategory;
  late DateTime _serviceDate;

  /// The service's time of day, when stated (issue #5851). A new record
  /// starts at the current minute; [_timeTouched] keeps a time the diver
  /// set or cleared from being reset when the date changes.
  ({int hour, int minute})? _serviceTime;
  bool _timeTouched = false;

  /// Whether the chosen clock counts usage, so the time is offered and
  /// saved; set on each build.
  bool _timeApplies = false;
  final _providerController = TextEditingController();
  final _costController = TextEditingController();
  final _currencyController = TextEditingController();
  final _notesController = TextEditingController();

  /// The version a firmware update installed (issue #5104).
  final _firmwareController = TextEditingController();
  DateTime? _nextServiceDue;
  String? _serviceKindId;

  /// The kind the record had when the dialog opened, offered even when
  /// hidden (issue #401) so picking another one can be undone.
  String? _initialServiceKindId;
  bool _isSaving = false;

  /// Diver preference for the service-type dropdown: narrow it to the kinds
  /// with a configured schedule on this item, or show every service type.
  /// Local to this dialog instance, not persisted across dialog openings.
  bool _showAllServiceTypes = false;

  /// Set as soon as the diver types in the cost field. Once set, the default
  /// price never writes over it again, including when the clock selection
  /// changes and re-resolves.
  bool _costTouched = false;

  /// The same guard for the currency, tracked separately: the two fields are
  /// edited independently, so typing a price must not forfeit a currency the
  /// diver picked, and vice versa.
  bool _currencyTouched = false;

  /// The same guard for the category: it is prefilled from the chosen service
  /// type, so without this flag changing the type would silently overwrite a
  /// category the diver had already picked.
  bool _categoryTouched = false;

  /// The code this dialog opened with: the record's stored currency when
  /// editing, the diver's default for a new record. Currency is free text, so
  /// this can be outside the presets; keeping it lets the dropdown offer it.
  String _initialCurrencyCode = '';

  bool get isEditing => widget.existingRecord != null;

  @override
  void initState() {
    super.initState();
    if (isEditing) {
      final record = widget.existingRecord!;
      _serviceCategory = record.serviceCategory;
      _serviceDate = record.serviceDate;
      final minutes = record.serviceTimeMinutes;
      _serviceTime = minutes == null ? null : serviceTimeOf(minutes);
      // A record's own time was stated, not prefilled: a date change keeps it.
      _timeTouched = true;
      _providerController.text = record.provider ?? '';
      // Seeded in the diver's locale to match how the field is read back;
      // see formatDecimalForInput for why the two halves must agree.
      final cost = record.cost;
      _costController.text = cost == null ? '' : formatDecimalForInput(cost);
      _initialCurrencyCode = record.currency;
      _notesController.text = record.notes;
      _firmwareController.text = record.firmwareVersion ?? '';
      _nextServiceDue = record.nextServiceDue;
      _serviceKindId = record.serviceKindId;
    } else {
      _serviceCategory = ServiceCategory.annual;
      final now = DateTime.now();
      _serviceDate = DateTime(now.year, now.month, now.day);
      _serviceTime = (hour: now.hour, minute: now.minute);
      _serviceKindId = widget.serviceKindId;
      _initialCurrencyCode = _fallbackCurrencyCode();
    }
    _currencyController.text = _initialCurrencyCode;
    _initialServiceKindId = _serviceKindId;
  }

  /// The code to store when the currency field is left blank: the diver's
  /// default, or USD if that is somehow unset (the column is NOT NULL).
  String _fallbackCurrencyCode() {
    final code = ref.read(defaultCurrencyProvider).trim().toUpperCase();
    return code.isEmpty ? 'USD' : code;
  }

  @override
  void dispose() {
    _providerController.dispose();
    _costController.dispose();
    _currencyController.dispose();
    _notesController.dispose();
    _firmwareController.dispose();
    super.dispose();
  }

  /// Fills the cost, currency and category fields from their defaults.
  ///
  /// A convenience, not a binding value: it only ever fills an untouched
  /// field on a NEW record. Editing must never re-prefill, or a cost the
  /// diver deliberately cleared would silently come back.
  ///
  /// This cannot live in initState, because the kinds and schedules arrive
  /// from FutureProviders that have not resolved when the dialog is built.
  void _maybePrefillFromKind(
    List<ServiceKind> kinds,
    List<ServiceSchedule> schedules,
  ) {
    if (isEditing) return;
    // Guarded on its own flag for the same reason as the currency below: this
    // runs on every build, so a category the diver picked must survive any
    // later setState, including changing the service type.
    if (!_categoryTouched) {
      final category = resolveDefaultServiceCategory(
        serviceKindId: _serviceKindId,
        kinds: kinds,
      );
      if (category != null && category != _serviceCategory) {
        _serviceCategory = category;
      }
    }
    // A firmware update fulfils no service type (#5104), so it takes no
    // type's or clock's default price.
    final resolved = resolveDefaultServiceCost(
      serviceKindId: _isFirmwareUpdate ? null : _serviceKindId,
      schedules: schedules,
      kinds: kinds,
    );
    if (!_costTouched) {
      final text = resolved.cost == null
          ? ''
          : formatDecimalForInput(resolved.cost!);
      if (_costController.text != text) _costController.text = text;
    }
    // Guarded on its own flag: this runs on every build, so without it any
    // later setState (changing the type, date or clock) would silently revert
    // a currency the diver had already chosen.
    if (!_currencyTouched && resolved.currency != null) {
      if (_currencyController.text != resolved.currency) {
        _currencyController.text = resolved.currency!;
      }
    }
  }

  /// Codes the currency dropdown offers: every catalog code, the diver's
  /// preferred ones first.
  ///
  /// [allCurrencyCodesWith] leads with the stored code when it is not a
  /// preferred one; the live value is added too, because a default resolved
  /// from a kind or schedule can be a code outside the catalog, and it must
  /// remain visible and re-selectable rather than silently missing.
  List<String> _currencyOptions() {
    final codes = allCurrencyCodesWith(
      _initialCurrencyCode,
      preferred: ref.watch(preferredCurrencyCodesProvider),
    );
    final live = resolveTypedCurrency(_currencyController.text);
    if (live == null || codes.contains(live)) return codes;
    return [live, ...codes];
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(unitFormatterProvider);

    final schedules =
        ref
            .watch(serviceSchedulesForEquipmentProvider(widget.equipmentId))
            .valueOrNull ??
        const <ServiceSchedule>[];

    // The diver's own kinds plus any kind this item's schedules use: a
    // shared item's schedule can use its owner's custom kind (issue #2046).
    final allKinds = ref.watch(allServiceKindsByIdProvider).value ?? const {};
    final hiddenKinds = ref.watch(
      hiddenBuiltInIdsProvider(BuiltInCatalog.serviceKinds),
    );
    // Hidden built-in kinds leave the dropdown (issue #401), except the one
    // this record uses; any kind this item's own clocks use is re-added below.
    List<ServiceKind> offered(List<ServiceKind> scoped) {
      final shown = visibleBuiltIns(
        scoped,
        hiddenKinds,
        isBuiltIn: (k) => k.isBuiltIn,
        idOf: (k) => k.id,
        keep: [_serviceKindId, _initialServiceKindId],
      );
      return [
        ...shown,
        for (final s in schedules)
          if (allKinds[s.serviceKindId] case final k?)
            if (!shown.any((e) => e.id == k.id)) k,
      ];
    }

    // Resolved every build while the field is untouched, so switching the
    // clock re-prices the record.
    _maybePrefillFromKind(
      offered(
        ref.watch(serviceKindsProvider).valueOrNull ?? const <ServiceKind>[],
      ),
      schedules,
    );

    // A paused schedule is off for the clocks engine (see
    // scrubber_margin_providers.dart), so it does not count as "configured"
    // here either.
    final configuredKindIds = {
      for (final schedule in schedules)
        if (schedule.enabled) schedule.serviceKindId,
    };
    // Nothing configured yet (a freshly added item) would otherwise narrow
    // the dropdown down to just "Not set", so the filter has nothing useful
    // to narrow and defaults to showing everything.
    final effectiveShowAllServiceTypes =
        _showAllServiceTypes || configuredKindIds.isEmpty;

    final chosenKind = _isFirmwareUpdate ? null : allKinds[_serviceKindId];
    final held = widget.heldClock;
    _timeApplies =
        chosenKind != null &&
        clockCountsUsage(
          chosenKind,
          schedule: held != null && held.serviceKindId == chosenKind.id
              ? held
              : schedules
                    .where((s) => s.serviceKindId == chosenKind.id)
                    .firstOrNull,
        );

    return AlertDialog(
      title: Text(
        isEditing
            ? context.l10n.equipment_serviceDialog_editTitle
            : context.l10n.equipment_serviceDialog_addTitle,
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The service type this record fulfills, which is also the
                // clock it resets. Leads the form: it is the one thing the
                // diver must choose, and the category below follows from it.
                // A firmware update resets no clock (#5104), so it has none.
                if (!_isFirmwareUpdate)
                  ref
                      .watch(serviceKindsProvider)
                      .whenData(offered)
                      .maybeWhen(
                        data: (kinds) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DropdownButtonFormField<String?>(
                              key: const Key('service-record-service-type'),
                              initialValue:
                                  kinds.any((k) => k.id == _serviceKindId)
                                  ? _serviceKindId
                                  : null,
                              decoration: InputDecoration(
                                labelText: context
                                    .l10n
                                    .equipment_serviceDialog_serviceTypeLabel,
                                helperText: context
                                    .l10n
                                    .equipment_serviceDialog_serviceTypeHelper,
                                helperMaxLines: 2,
                                prefixIcon: const Icon(Icons.build),
                              ),
                              // Required when creating, optional when editing:
                              // forcing a pick on an existing record would
                              // attach a clock and move its anchor.
                              validator: (value) => !isEditing && value == null
                                  ? context
                                        .l10n
                                        .equipment_serviceDialog_serviceTypeRequired
                                  : null,
                              items: [
                                DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text(
                                    context
                                        .l10n
                                        .equipment_serviceDialog_serviceTypeNotSet,
                                  ),
                                ),
                                for (final kind in kinds)
                                  // The current selection stays offered even
                                  // when it falls outside the narrowed list
                                  // (e.g. its schedule got paused since), in
                                  // both add and edit mode, so switching the
                                  // filter can never silently drop it.
                                  if (effectiveShowAllServiceTypes ||
                                      configuredKindIds.contains(kind.id) ||
                                      kind.id == _serviceKindId)
                                    DropdownMenuItem<String?>(
                                      value: kind.id,
                                      child: Text(kind.name),
                                    ),
                              ],
                              onChanged: (value) {
                                setState(() => _serviceKindId = value);
                              },
                            ),
                            SwitchListTile(
                              key: const Key(
                                'service-record-filter-configured-types',
                              ),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(
                                context
                                    .l10n
                                    .equipment_serviceDialog_filterToConfiguredTypes,
                              ),
                              value: !effectiveShowAllServiceTypes,
                              onChanged: (value) =>
                                  setState(() => _showAllServiceTypes = !value),
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: TextButton(
                                onPressed: () =>
                                    context.pushNamed('manageServiceTypes'),
                                child: Text(
                                  context
                                      .l10n
                                      .equipment_serviceDialog_manageServiceTypes,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ),
                        orElse: () => const SizedBox.shrink(),
                      ),

                // What kind of work it was. Secondary to the service type
                // above, and prefilled from it.
                DropdownButtonFormField<ServiceCategory>(
                  key: const Key('service-record-category'),
                  initialValue: _serviceCategory,
                  decoration: InputDecoration(
                    labelText:
                        context.l10n.equipment_serviceDialog_categoryLabel,
                    helperText:
                        context.l10n.equipment_serviceDialog_categoryHelper,
                    prefixIcon: const Icon(Icons.category_outlined),
                  ),
                  items: _offeredCategories(ref).map((category) {
                    return DropdownMenuItem(
                      value: category,
                      child: Text(category.label(context.l10n)),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      _categoryTouched = true;
                      setState(() => _serviceCategory = value);
                    }
                  },
                ),
                const SizedBox(height: 16),

                // A firmware update names the version it installed (#5104).
                if (_serviceCategory == ServiceCategory.firmwareUpdate) ...[
                  TextFormField(
                    key: const Key('service-record-firmware-version'),
                    controller: _firmwareController,
                    maxLength: 60,
                    decoration: InputDecoration(
                      labelText: context.l10n.firmware_log_version,
                      prefixIcon: const Icon(Icons.memory),
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? context.l10n.firmware_log_versionRequired
                        : null,
                  ),
                  const SizedBox(height: 16),
                ],

                // Service date, and its time on a clock that counts usage.
                ServiceDateTimeFields(
                  date: _serviceDate,
                  time: _serviceTime,
                  showTime: _timeApplies,
                  onPickDate: _pickServiceDate,
                  onPickTime: _pickServiceTime,
                  onClearTime: () => setState(() {
                    _serviceTime = null;
                    _timeTouched = true;
                  }),
                ),
                const SizedBox(height: 16),

                // Provider field
                TextFormField(
                  key: const Key('service-record-provider'),
                  controller: _providerController,
                  decoration: InputDecoration(
                    labelText:
                        context.l10n.equipment_serviceDialog_providerLabel,
                    prefixIcon: const Icon(Icons.store),
                    hintText: context.l10n.equipment_serviceDialog_providerHint,
                  ),
                ),
                const SizedBox(height: 16),

                // Cost field, with the currency it is priced in.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      // Rebuild the cost field when the currency changes so
                      // its prefix shows the right symbol (EUR -> €, ...).
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _currencyController,
                        builder: (context, value, _) {
                          final symbol = moneySymbol(value.text);
                          return TextFormField(
                            key: const Key('service-record-cost'),
                            controller: _costController,
                            onChanged: (_) => _costTouched = true,
                            decoration: InputDecoration(
                              labelText: context
                                  .l10n
                                  .equipment_serviceDialog_costLabel,
                              prefixText: symbol.isEmpty ? null : '$symbol ',
                              hintText:
                                  context.l10n.equipment_serviceDialog_costHint,
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            validator: numberValidator(
                              context,
                              check: (cost) => cost < 0
                                  ? context
                                        .l10n
                                        .equipment_serviceDialog_costValidation
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      // Editable dropdown over every ISO currency, the
                      // diver's preferred ones first, searchable by code or
                      // name; any other code can still be typed. The stored
                      // code leads the list when it is not a preferred one.
                      child: DropdownMenu<String>(
                        controller: _currencyController,
                        expandedInsets: EdgeInsets.zero,
                        requestFocusOnTap: true,
                        enableFilter: true,
                        filterCallback: filterCurrencyMenuEntries,
                        searchCallback: searchCurrencyMenuEntries,
                        label: Text(
                          context.l10n.equipment_serviceDialog_currencyLabel,
                        ),
                        onSelected: (_) => _currencyTouched = true,
                        dropdownMenuEntries: currencyMenuEntries(
                          _currencyOptions(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Next service due date picker
                Semantics(
                  button: true,
                  label: context
                      .l10n
                      .equipment_serviceDialog_nextServiceDueSemanticLabel,
                  child: InkWell(
                    onTap: () => _pickNextServiceDate(),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: context
                            .l10n
                            .equipment_serviceDialog_nextServiceDueLabel,
                        prefixIcon: const Icon(Icons.event),
                        suffixIcon: _nextServiceDue != null
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                tooltip: context
                                    .l10n
                                    .equipment_serviceDialog_clearNextServiceDateTooltip,
                                onPressed: () =>
                                    setState(() => _nextServiceDue = null),
                              )
                            : null,
                      ),
                      child: Text(
                        _nextServiceDue != null
                            ? units.formatDate(_nextServiceDue)
                            : context
                                  .l10n
                                  .equipment_serviceDialog_nextServiceNotSet,
                        style: TextStyle(
                          color: _nextServiceDue == null
                              ? Theme.of(context).colorScheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Notes field
                TextFormField(
                  controller: _notesController,
                  decoration: InputDecoration(
                    labelText: context.l10n.equipment_serviceDialog_notesLabel,
                    prefixIcon: const Icon(Icons.notes),
                    alignLabelWithHint: true,
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: Text(context.l10n.equipment_serviceDialog_cancelButton),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  isEditing
                      ? context.l10n.equipment_serviceDialog_updateButton
                      : context.l10n.equipment_serviceDialog_addButton,
                ),
        ),
      ],
    );
  }

  Future<void> _pickServiceDate() async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _serviceDate,
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _serviceDate = picked;
        // The time prefilled when the dialog opened is the current one: it
        // says nothing about another day's service.
        if (!_timeTouched && !DateUtils.isSameDay(picked, DateTime.now())) {
          _serviceTime = null;
        }
      });
    }
  }

  Future<void> _pickServiceTime() async {
    final now = DateTime.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _serviceTime?.hour ?? now.hour,
        minute: _serviceTime?.minute ?? now.minute,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _serviceTime = (hour: picked.hour, minute: picked.minute);
      _timeTouched = true;
    });
  }

  Future<void> _pickNextServiceDate() async {
    // firstDate deliberately reaches into the past, matching the service-date
    // picker. A next-due date that has already passed is normal data rather
    // than a corrupt state -- ServiceRecord.isOverdue exists for exactly that,
    // and a diver back-filling an old service enters one directly. Pinning
    // firstDate to today made an overdue record's initialDate precede it,
    // which trips showDatePicker's assert and crashes the picker.
    final picked = await showAppDatePicker(
      context: context,
      initialDate:
          _nextServiceDue ?? DateTime.now().add(const Duration(days: 365)),
      firstDate: DateTime(1950),
      lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
    );
    if (picked != null) {
      setState(() => _nextServiceDue = picked);
    }
  }

  /// Every category, except a firmware update for gear whose type records
  /// no firmware (issue #5104), unless the record already is one. While the
  /// item loads every category is offered.
  List<ServiceCategory> _offeredCategories(WidgetRef ref) {
    final type = ref
        .watch(equipmentItemProvider(widget.equipmentId))
        .value
        ?.type;
    final keepFirmware =
        type == null ||
        EquipmentAttributeCatalog.hasFirmware(type) ||
        widget.existingRecord?.serviceCategory ==
            ServiceCategory.firmwareUpdate;
    return [
      for (final c in ServiceCategory.values)
        if (keepFirmware || c != ServiceCategory.firmwareUpdate) c,
    ];
  }

  bool get _isFirmwareUpdate =>
      _serviceCategory == ServiceCategory.firmwareUpdate;

  /// An edit that keeps the record's clock: its stored time stays even when
  /// that clock no longer counts usage (issue #5851).
  bool get _keepsStoredTime {
    final existing = widget.existingRecord;
    return existing != null &&
        !_isFirmwareUpdate &&
        _serviceKindId == existing.serviceKindId;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final now = DateTime.now();
      final record = ServiceRecord(
        id: widget.existingRecord?.id ?? '',
        equipmentId: widget.equipmentId,
        serviceCategory: _serviceCategory,
        serviceKindId: _isFirmwareUpdate ? null : _serviceKindId,
        serviceDate: serviceDay(_serviceDate),
        // A time only on a clock that counts usage, or the one an edit found
        // on a record whose clock it left alone: the field is hidden then,
        // so the time cannot have changed, and it must not vanish.
        serviceTimeMinutes: switch (_serviceTime) {
          final time? when _timeApplies || _keepsStoredTime =>
            serviceTimeMinutesOf(time),
          _ => null,
        },
        provider: _providerController.text.trim().isEmpty
            ? null
            : _providerController.text.trim(),
        // Blank is "no cost"; validate() stopped unreadable text.
        cost: switch (readNumber(_costController.text)) {
          NumberValue(:final value) => value,
          NumberBlank() || NumberInvalid() => null,
        },
        // A name is never stored as a code: text naming several currencies
        // or none keeps the code the dialog opened with.
        currency: _currencyController.text.trim().isEmpty
            ? _fallbackCurrencyCode()
            : resolveTypedCurrency(_currencyController.text) ??
                  (_initialCurrencyCode.trim().isEmpty
                      ? _fallbackCurrencyCode()
                      : _initialCurrencyCode.trim().toUpperCase()),
        nextServiceDue: _nextServiceDue,
        notes: _notesController.text.trim(),
        firmwareVersion: _serviceCategory == ServiceCategory.firmwareUpdate
            ? _firmwareController.text.trim()
            : null,
        createdAt: widget.existingRecord?.createdAt ?? now,
        updatedAt: now,
      );

      await widget.onSave(record);

      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.equipment_serviceDialog_snackbar_error('$e'),
            ),
          ),
        );
        setState(() => _isSaving = false);
      }
    }
  }
}

/// Logs a service for [equipmentId], fulfilling [serviceKindId]'s clock when
/// given, from a clock in an item page's sitting (issue #4527, phase 3): the
/// record is handed to [onHold] and written with the Save.
Future<void> showLogServiceDialog(
  BuildContext context,
  WidgetRef ref, {
  required String equipmentId,
  String? serviceKindId,
  ServiceSchedule? heldClock,
  required void Function(ServiceRecord record) onHold,
}) => showDialog<void>(
  context: context,
  builder: (context) => ServiceRecordDialog(
    equipmentId: equipmentId,
    serviceKindId: serviceKindId,
    heldClock: heldClock,
    onSave: (record) async => onHold(record),
  ),
);
