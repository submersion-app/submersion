import 'package:flutter/material.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_dive_choice.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_dives_field.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_dives_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// One change from the line sheet: [cost] added or replaced, or taken out
/// when [removed].
typedef TripCostEdit = ({TripCost cost, bool removed});

/// Opens the sheet for one cost line of [trip] (issue #5286): [editing], or
/// a new paid line when null. Pops with the change for the page to hold in
/// its sitting, or null when cancelled; nothing is written here.
///
/// [dives] are the trip's logged dives, for a line that covers some, and
/// [otherLines] the lines they may be on already (issue #5959). Null dives
/// could not be read: the line keeps those it has, and none can be chosen.
Future<TripCostEdit?> showTripCostLineSheet(
  BuildContext context, {
  required Trip trip,
  required String diverId,
  TripCost? editing,
  required String currency,
  List<TripCostDive>? dives = const [],
  List<TripCost> otherLines = const [],
}) => showModalBottomSheet<TripCostEdit>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => TripCostLineSheet(
    trip: trip,
    diverId: diverId,
    editing: editing,
    currency: currency,
    dives: dives,
    otherLines: otherLines,
  ),
);

/// The form of [showTripCostLineSheet].
class TripCostLineSheet extends ConsumerStatefulWidget {
  const TripCostLineSheet({
    super.key,
    required this.trip,
    required this.diverId,
    this.editing,
    required this.currency,
    this.dives = const [],
    this.otherLines = const [],
  });

  final Trip trip;
  final String diverId;
  final TripCost? editing;
  final String currency;
  final List<TripCostDive>? dives;
  final List<TripCost> otherLines;

  @override
  ConsumerState<TripCostLineSheet> createState() => _TripCostLineSheetState();
}

class _TripCostLineSheetState extends ConsumerState<TripCostLineSheet> {
  /// What a new line is saved under.
  late final String _newId = const Uuid().v4();
  late PriceKind _kind;
  late TripCostStatus _status;
  late String _currency;
  String? _centerId;
  DateTime? _paidOn;
  late final TextEditingController _description;
  late final TextEditingController _quantity;
  late final TextEditingController _unitAmount;
  late final TextEditingController _notes;
  late final TextEditingController _divesEach;
  late List<String> _diveIds;
  String? _courseId;

  /// The name picking a course filled in, so picking another one may
  /// replace it; null once there is none.
  String? _filledName;
  String? _quantityError;
  String? _divesEachError;
  String? _amountError;

  @override
  void initState() {
    super.initState();
    final c = widget.editing;
    _kind = c?.kind ?? PriceKind.custom;
    _status = c?.status ?? TripCostStatus.paid;
    _currency = c?.currency ?? widget.currency;
    _centerId = c?.diveCenterId;
    // A line added as paid was paid when the trip began (today for a trip
    // with no dates, issue #5287), and a planned line made paid here was
    // paid today, unless the diver says otherwise.
    _paidOn =
        c?.paidOn ??
        _day(c == null ? widget.trip.startDate ?? clock.now() : clock.now());
    _description = TextEditingController(text: c?.description ?? '');
    _quantity = TextEditingController(
      text: formatRoundedForInput(c?.quantity ?? 1, 2),
    );
    _unitAmount = TextEditingController(
      text: c == null ? '' : formatRoundedForInput(c.unitAmount, 2),
    );
    _notes = TextEditingController(text: c?.notes ?? '');
    _divesEach = TextEditingController(text: c?.divesEach?.toString() ?? '');
    _diveIds = c?.diveIds ?? const [];
    _courseId = c?.courseId;
  }

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  @override
  void dispose() {
    _description.dispose();
    _quantity.dispose();
    _unitAmount.dispose();
    _notes.dispose();
    _divesEach.dispose();
    super.dispose();
  }

  Future<void> _pickPaidOn() async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _paidOn ?? clock.now(),
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _paidOn = _day(picked));
  }

  double? get _readQuantity => switch (readNumber(_quantity.text)) {
    NumberValue(:final value) when value > 0 => value,
    _ => null,
  };

  double? get _readAmount => switch (readNumber(_unitAmount.text)) {
    NumberValue(:final value) when value >= 0 => value,
    _ => null,
  };

  /// The dives in each and whether they can be saved: blank is none, and
  /// only a package has any.
  ({int? count, bool valid}) get _readDivesEach {
    if (_kind != PriceKind.divePackage || _divesEach.text.trim().isEmpty) {
      return (count: null, valid: true);
    }
    return switch (readNumber(_divesEach.text, integer: true)) {
      NumberValue(:final value) when value >= 1 => (
        count: value.round(),
        valid: true,
      ),
      _ => (count: null, valid: false),
    };
  }

  /// The line as the fields read now, with every dive still on it; null
  /// while a number cannot be read.
  TripCost? _draft() {
    final quantity = _readQuantity;
    final amount = _readAmount;
    final each = _readDivesEach;
    if (quantity == null || amount == null || !each.valid) return null;
    final now = clock.now().toUtc();
    final base =
        widget.editing ??
        TripCost(
          id: _newId,
          tripId: widget.trip.id,
          diverId: widget.diverId,
          kind: _kind,
          unitAmount: amount,
          status: _status,
          createdAt: now,
          updatedAt: now,
        );
    return base.copyWith(
      kind: _kind,
      description: _description.text.trim(),
      diveCenterId: _centerId,
      quantity: quantity,
      unitAmount: amount,
      currency: _currency,
      status: _status,
      paidOn: _status == TripCostStatus.paid ? (_paidOn ?? _day(now)) : null,
      notes: _notes.text.trim(),
      divesEach: each.count,
      courseId: _kind == PriceKind.course ? _courseId : null,
      diveIds: _diveIds,
    );
  }

  void _save() {
    final l10n = context.l10n;
    final draft = _draft();
    final tooMany =
        draft != null &&
        draft.kind == PriceKind.divePackage &&
        draft.divesCovered > maxPackageDives;
    setState(() {
      _quantityError = _readQuantity == null
          ? l10n.trips_costs_quantityInvalid
          : null;
      _amountError = _readAmount == null
          ? l10n.diveCenters_prices_amountInvalid
          : null;
      _divesEachError = !_readDivesEach.valid
          ? l10n.trips_costs_divesEachInvalid
          : tooMany
          ? l10n.diveCenters_prices_diveCountTooMany(maxPackageDives)
          : null;
    });
    if (draft == null || tooMany) return;
    Navigator.of(context).pop((
      // A line that covers no dives holds none.
      cost: draft.divesCovered > 0 ? draft : draft.copyWith(diveIds: const []),
      removed: false,
    ));
  }

  Future<void> _chooseDives() async {
    final draft = _draft();
    final dives = widget.dives;
    if (draft == null || dives == null) return;
    final l10n = context.l10n;
    final chosen = await showTripCostDivesSheet(
      context,
      line: draft,
      lineTitle: tripCostTitle(l10n, draft),
      dives: assignableDives(draft, dives, tabTripId: widget.trip.id),
      otherLines: widget.otherLines,
      titleOf: (cost) => tripCostTitle(l10n, cost),
    );
    if (chosen != null && mounted) setState(() => _diveIds = chosen);
  }

  /// Pays for [course], giving the line its name while it has none of the
  /// diver's own. The name of the course it replaces, one of [courses], is
  /// not the diver's own either, on a line saved with it.
  void _pickCourse(Course? course, List<Course> courses) => setState(() {
    final replaced = courses.where((c) => c.id == _courseId).firstOrNull;
    _courseId = course?.id;
    final name = _description.text.trim();
    final filled = {'', ?_filledName?.trim(), ?replaced?.name.trim()};
    if (!filled.contains(name)) return;
    _description.text = course?.name ?? '';
    _filledName = course?.name;
  });

  /// The dives of the centre price the line was made from.
  int? _priceCount() {
    final made = widget.editing;
    final centerId = made?.diveCenterId;
    if (made?.sourcePriceId == null || centerId == null) return null;
    final prices =
        ref.watch(diveCenterPricesProvider(centerId)).value ??
        const <DiveCenterPrice>[];
    for (final price in prices) {
      if (price.id == made!.sourcePriceId) return price.diveCount;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final centers = ref.watch(allDiveCentersProvider).value ?? const [];
    final courses = _kind == PriceKind.course
        ? ref.watch(allCoursesProvider).value ?? const <Course>[]
        : const <Course>[];
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: EdgeInsets.only(
        left: Spacing.s16,
        right: Spacing.s16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Spacing.s16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.editing == null
                  ? l10n.trips_costs_sheetTitleNew
                  : l10n.trips_costs_sheetTitleEdit,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: Spacing.s12),
            SegmentedButton<TripCostStatus>(
              key: const ValueKey('cost-status'),
              segments: [
                for (final s in TripCostStatus.values)
                  ButtonSegment(
                    value: s,
                    icon: Icon(
                      s == TripCostStatus.paid
                          ? Icons.check_circle_outline
                          : Icons.schedule,
                    ),
                    label: Text(tripCostStatusName(l10n, s)),
                  ),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() => _status = s.first),
            ),
            const SizedBox(height: Spacing.s12),
            TextField(
              key: const ValueKey('cost-description'),
              controller: _description,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.trips_costs_descriptionLabel,
              ),
            ),
            const SizedBox(height: Spacing.s12),
            DropdownButtonFormField<PriceKind>(
              initialValue: _kind,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.diveCenters_prices_kindLabel,
              ),
              items: [
                for (final kind in PriceKind.values)
                  DropdownMenuItem(
                    value: kind,
                    child: Text(priceKindName(l10n, kind)),
                  ),
              ],
              onChanged: (kind) {
                if (kind != null) setState(() => _kind = kind);
              },
            ),
            if (_kind == PriceKind.course) ...[
              const SizedBox(height: Spacing.s12),
              DropdownButtonFormField<String?>(
                // Built again once the courses have loaded, as the centre
                // field below is.
                key: courses.isEmpty
                    ? const ValueKey('cost-course-loading')
                    : const ValueKey('cost-course'),
                initialValue: courses.any((c) => c.id == _courseId)
                    ? _courseId
                    : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.trips_costs_courseLabel,
                ),
                items: [
                  DropdownMenuItem<String?>(
                    child: Text(l10n.trips_costs_noCourse),
                  ),
                  for (final c in courses)
                    DropdownMenuItem<String?>(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => _pickCourse(
                  courses.where((c) => c.id == id).firstOrNull,
                  courses,
                ),
              ),
            ],
            const SizedBox(height: Spacing.s12),
            DropdownButtonFormField<String?>(
              // The field reads its value once: built again once the
              // centres have loaded, so a line's centre is not shown as none.
              key: ValueKey(('cost-center', centers.isEmpty)),
              initialValue: centers.any((c) => c.id == _centerId)
                  ? _centerId
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.trips_costs_centerLabel,
              ),
              items: [
                DropdownMenuItem<String?>(
                  child: Text(l10n.trips_costs_noCenter),
                ),
                for (final c in centers)
                  DropdownMenuItem<String?>(
                    value: c.id,
                    child: Text(c.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) => setState(() => _centerId = id),
            ),
            const SizedBox(height: Spacing.s12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _quantityWidth,
                  child: TextField(
                    key: const ValueKey('cost-quantity'),
                    controller: _quantity,
                    keyboardType: decimal,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: l10n.trips_costs_quantityLabel,
                      errorText: _quantityError,
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.s12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('cost-amount'),
                    controller: _unitAmount,
                    keyboardType: decimal,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: l10n.trips_costs_unitAmountLabel,
                      errorText: _amountError,
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.s12),
                SizedBox(
                  width: _currencyWidth,
                  child: CurrencyPickerField(
                    key: const ValueKey('cost-currency'),
                    value: _currency,
                    label: l10n.diveCenters_prices_currencyLabel,
                    onChanged: (code) {
                      if (code != null) setState(() => _currency = code);
                    },
                  ),
                ),
              ],
            ),
            TripCostDivesField(
              kind: _kind,
              divesEach: _divesEach,
              divesEachError: _divesEachError,
              priceCount: _priceCount(),
              line: _draft(),
              currency: _currency,
              onChanged: () => setState(() => _divesEachError = null),
              onChoose: widget.dives == null ? null : _chooseDives,
            ),
            if (_status == TripCostStatus.paid) ...[
              const SizedBox(height: Spacing.s12),
              ListTile(
                key: const ValueKey('cost-paid-on'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(l10n.trips_costs_paidOnLabel),
                subtitle: Text(
                  _paidOn == null ? '' : units.formatDate(_paidOn),
                ),
                onTap: _pickPaidOn,
              ),
            ],
            const SizedBox(height: Spacing.s12),
            TextField(
              controller: _notes,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l10n.diveCenters_prices_notesLabel,
              ),
            ),
            const SizedBox(height: Spacing.s12),
            Row(
              children: [
                if (widget.editing case final cost?)
                  TextButton(
                    key: const ValueKey('cost-delete'),
                    onPressed: () =>
                        Navigator.of(context).pop((cost: cost, removed: true)),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    child: Text(l10n.common_action_delete),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.common_action_cancel),
                ),
                const SizedBox(width: Spacing.s8),
                FilledButton(
                  key: const ValueKey('cost-save'),
                  onPressed: _save,
                  child: Text(l10n.common_action_save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Wide enough for a quantity such as "12.5".
const double _quantityWidth = 88;

/// Wide enough for a three-letter code and the picker's arrow, as the fill
/// sheet's currency field is.
const double _currencyWidth = 120;
