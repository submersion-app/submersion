import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_prices_sitting.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Opens the sheet for one centre price (issue #5286): [editing], or a new
/// one of [kind] when null. Pops with the change to hold in the page's
/// sitting, or null when cancelled; nothing is written here.
Future<PriceEdit?> showPriceEditSheet(
  BuildContext context, {
  required String diveCenterId,
  DiveCenterPrice? editing,
  PriceKind kind = PriceKind.singleDive,
  required String currency,
}) => showModalBottomSheet<PriceEdit>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => PriceEditSheet(
    diveCenterId: diveCenterId,
    editing: editing,
    kind: kind,
    currency: currency,
  ),
);

/// The form of [showPriceEditSheet].
class PriceEditSheet extends StatefulWidget {
  const PriceEditSheet({
    super.key,
    required this.diveCenterId,
    this.editing,
    this.kind = PriceKind.singleDive,
    required this.currency,
  });

  final String diveCenterId;
  final DiveCenterPrice? editing;

  /// The kind a new price starts as.
  final PriceKind kind;

  /// The currency a new price starts in, and the one shown for an
  /// [editing] price that has none (the diver's default).
  final String currency;

  @override
  State<PriceEditSheet> createState() => _PriceEditSheetState();
}

class _PriceEditSheetState extends State<PriceEditSheet> {
  late PriceKind _kind;
  late PriceUnit _unit;
  late String _currency;

  /// Whether the diver picked a currency: an edited price with none keeps
  /// none (the diver's default) unless they did.
  bool _currencyPicked = false;
  late final TextEditingController _label;
  late final TextEditingController _diveCount;
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  String? _amountError;
  String? _diveCountError;

  @override
  void initState() {
    super.initState();
    final p = widget.editing;
    _kind = p?.kind ?? widget.kind;
    _unit = p?.unit ?? _kind.defaultUnit;
    _currency = p?.currency ?? widget.currency;
    _label = TextEditingController(text: p?.label ?? '');
    _diveCount = TextEditingController(text: p?.diveCount?.toString() ?? '');
    _amount = TextEditingController(
      text: p == null ? '' : formatRoundedForInput(p.amount, 2),
    );
    _notes = TextEditingController(text: p?.notes ?? '');
  }

  @override
  void dispose() {
    _label.dispose();
    _diveCount.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _setKind(PriceKind kind) => setState(() {
    // The unit follows the kind until the diver picks one of their own; a
    // single dive and a package always take theirs.
    if (kind.fixesUnit || _unit == _kind.defaultUnit) {
      _unit = kind.defaultUnit;
    }
    _kind = kind;
  });

  void _save() {
    final l10n = context.l10n;
    final amount = switch (readNumber(_amount.text)) {
      NumberValue(:final value) when value >= 0 => value,
      _ => null,
    };
    final isPackage = _kind == PriceKind.divePackage;
    final readDives = !isPackage
        ? null
        : switch (readNumber(_diveCount.text, integer: true)) {
            NumberValue(:final value) when value >= 1 => value.round(),
            _ => null,
          };
    final tooMany = readDives != null && readDives > maxPackageDives;
    final dives = tooMany ? null : readDives;
    setState(() {
      _amountError = amount == null
          ? l10n.diveCenters_prices_amountInvalid
          : null;
      _diveCountError = !isPackage || dives != null
          ? null
          : tooMany
          ? l10n.diveCenters_prices_diveCountTooMany(maxPackageDives)
          : l10n.diveCenters_prices_diveCountInvalid;
    });
    if (amount == null || (isPackage && dives == null)) return;
    final now = DateTime.now().toUtc();
    final label = _label.text.trim();
    final base =
        widget.editing ??
        DiveCenterPrice(
          id: const Uuid().v4(),
          diveCenterId: widget.diveCenterId,
          kind: _kind,
          unit: _unit,
          amount: amount,
          createdAt: now,
          updatedAt: now,
        );
    final price = base.copyWith(
      kind: _kind,
      label: label.isEmpty ? null : label,
      diveCount: dives,
      unit: _kind.fixesUnit ? _kind.defaultUnit : _unit,
      amount: amount,
      currency:
          widget.editing != null &&
              widget.editing!.currency == null &&
              !_currencyPicked
          ? null
          : _currency,
      notes: _notes.text.trim(),
    );
    Navigator.of(context).pop((price: price, removed: false));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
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
                  ? l10n.diveCenters_prices_sheetTitleNew
                  : l10n.diveCenters_prices_sheetTitleEdit,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: Spacing.s12),
            DropdownButtonFormField<PriceKind>(
              key: const ValueKey('price-kind'),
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
                if (kind != null) _setKind(kind);
              },
            ),
            const SizedBox(height: Spacing.s12),
            TextField(
              key: const ValueKey('price-label'),
              controller: _label,
              decoration: InputDecoration(
                labelText: l10n.diveCenters_prices_labelLabel,
              ),
            ),
            if (_kind == PriceKind.divePackage) ...[
              const SizedBox(height: Spacing.s12),
              TextField(
                key: const ValueKey('price-dive-count'),
                controller: _diveCount,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.diveCenters_prices_diveCountLabel,
                  errorText: _diveCountError,
                ),
              ),
            ],
            const SizedBox(height: Spacing.s12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('price-amount'),
                    controller: _amount,
                    keyboardType: decimal,
                    decoration: InputDecoration(
                      labelText: l10n.diveCenters_prices_amountLabel,
                      errorText: _amountError,
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.s12),
                SizedBox(
                  width: _currencyWidth,
                  child: CurrencyPickerField(
                    key: const ValueKey('price-currency'),
                    value: _currency,
                    label: l10n.diveCenters_prices_currencyLabel,
                    onChanged: (code) {
                      if (code == null) return;
                      setState(() {
                        _currency = code;
                        _currencyPicked = true;
                      });
                    },
                  ),
                ),
              ],
            ),
            if (!_kind.fixesUnit) ...[
              const SizedBox(height: Spacing.s12),
              DropdownButtonFormField<PriceUnit>(
                key: const ValueKey('price-unit'),
                initialValue: _unit,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.diveCenters_prices_unitLabel,
                ),
                items: [
                  for (final unit in PriceUnit.values)
                    DropdownMenuItem(
                      value: unit,
                      child: Text(priceUnitSuffix(l10n, unit)),
                    ),
                ],
                onChanged: (unit) {
                  if (unit != null) setState(() => _unit = unit);
                },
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
                if (widget.editing case final price?)
                  TextButton(
                    key: const ValueKey('price-delete'),
                    onPressed: () => Navigator.of(
                      context,
                    ).pop((price: price, removed: true)),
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
                  key: const ValueKey('price-save'),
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

/// Wide enough for a three-letter code and the picker's arrow, as the fill
/// sheet's currency field is.
const double _currencyWidth = 120;
