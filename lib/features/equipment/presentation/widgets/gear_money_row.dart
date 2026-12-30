import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/currency_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// The least width the currency field shows a three-letter code whole in.
const _minCurrencyWidth = 132.0;

/// An amount and its currency on one row: what a gear item cost, or what it
/// sold for (issue #6254).
///
/// Opens on [value] and holds the text from then on. A readable amount is
/// passed to [onChanged], and a blank one as none; unreadable text keeps the
/// last readable amount and is told to [onUnreadable], so a save can wait for
/// it. A row built again opens on the last readable amount, and says so.
///
/// The currency follows [value] when its owner changes it (a sale starts in
/// what the item was bought in) until the diver picks one here, so what is
/// shown is always what [onChanged] is told.
class GearMoneyRow extends ConsumerStatefulWidget {
  const GearMoneyRow({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    required this.onUnreadable,
    required this.priceKey,
    this.currencyKey,
    this.allowNegative = true,
  });

  final GearPrice value;
  final String label;
  final ValueChanged<GearPrice> onChanged;

  /// Never notifies the sitting itself: it is called while the row is built.
  final ValueChanged<bool> onUnreadable;
  final Key priceKey;
  final Key? currencyKey;

  /// Whether an amount below zero is readable.
  final bool allowNegative;

  @override
  ConsumerState<GearMoneyRow> createState() => _GearMoneyRowState();
}

class _GearMoneyRowState extends ConsumerState<GearMoneyRow> {
  late final TextEditingController _price;
  late final TextEditingController _currency;

  /// The currency the row opened on or followed to, kept at the top of the
  /// list when it is not a preset.
  late String _initialCurrency;

  /// What [GearMoneyRow.onChanged] was last told, or the row opened on. Set
  /// in initState, never lazily: read first at a keystroke, it would take a
  /// value the fields do not show.
  late GearPrice _value;

  /// Whether the diver has picked a currency here.
  bool _currencyPicked = false;

  @override
  void initState() {
    super.initState();
    _value = widget.value;
    _initialCurrency = widget.value.currency;
    // The field opens on the last readable price, so nothing unreadable is
    // left in it: a flag left by an earlier opening would block the Save
    // with no error to see.
    widget.onUnreadable(false);
    // Seeded in the diver's decimal convention, read back the same way, so
    // an untouched price is not misread (#1091).
    final price = widget.value.price;
    _price = TextEditingController(
      text: price == null ? '' : formatDecimalForInput(price),
    )..addListener(_priceTyped);
    _currency = TextEditingController(text: widget.value.currency)
      ..addListener(_currencyTyped);
  }

  @override
  void didUpdateWidget(GearMoneyRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currency = widget.value.currency;
    if (_currencyPicked ||
        currency == oldWidget.value.currency ||
        currency == _value.currency) {
      return;
    }
    _value = (price: _value.price, currency: currency);
    _initialCurrency = currency;
    // Shown, not typed: nothing to tell the owner of its own value.
    _currency
      ..removeListener(_currencyTyped)
      ..text = currency
      ..addListener(_currencyTyped);
  }

  @override
  void dispose() {
    _price.dispose();
    _currency.dispose();
    super.dispose();
  }

  void _priceTyped() {
    switch (readNumber(_price.text, allowNegative: widget.allowNegative)) {
      case NumberValue(:final value):
        widget.onUnreadable(false);
        _emit((price: value, currency: _value.currency));
      case NumberBlank():
        widget.onUnreadable(false);
        _emit((price: null, currency: _value.currency));
      case NumberInvalid():
        widget.onUnreadable(true);
    }
    setState(() {});
  }

  void _currencyTyped() {
    // A tap moves the caret, which is told here too, and picks nothing.
    if (_currency.text != _value.currency) _currencyPicked = true;
    // The diver's default currency, for a currency left blank.
    final fallback = normalizeCurrencyCode(
      ref.read(defaultCurrencyProvider),
      fallback: 'USD',
    );
    _emit((
      price: _value.price,
      currency: gearCurrencyOrDefault(
        _currency.text,
        fallback,
        unresolved: _initialCurrency.trim().isEmpty
            ? fallback
            : _initialCurrency,
      ),
    ));
  }

  void _emit(GearPrice value) {
    _value = value;
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _row(
      context,
      // A third of the row, more on a narrow phone or with large text, and
      // never more than half: the amount is there to be read.
      currencyWidth: math.min(
        constraints.maxWidth / 2,
        math.max(
          (constraints.maxWidth - Spacing.s16) / 3,
          MediaQuery.textScalerOf(context).scale(_minCurrencyWidth),
        ),
      ),
    ),
  );

  Widget _row(BuildContext context, {required double currencyWidth}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _currency,
            builder: (context, value, _) {
              final symbol = moneySymbol(value.text);
              return TextField(
                key: widget.priceKey,
                controller: _price,
                decoration: InputDecoration(
                  labelText: widget.label,
                  prefixText: symbol.isEmpty ? null : '$symbol ',
                  errorText: invalidNumberText(
                    context,
                    _price.text,
                    allowNegative: widget.allowNegative,
                  ),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              );
            },
          ),
        ),
        const SizedBox(width: Spacing.s16),
        SizedBox(
          width: currencyWidth,
          // Every ISO currency, the diver's preferred ones first,
          // searchable by code or name; any other code can still be
          // typed. The stored code leads the list when it is not a
          // preferred one, so it stays visible and re-selectable.
          child: DropdownMenu<String>(
            key: widget.currencyKey,
            controller: _currency,
            expandedInsets: EdgeInsets.zero,
            requestFocusOnTap: true,
            enableFilter: true,
            filterCallback: filterCurrencyMenuEntries,
            searchCallback: searchCurrencyMenuEntries,
            label: Text(context.l10n.equipment_edit_currencyLabel),
            dropdownMenuEntries: currencyMenuEntries(
              allCurrencyCodesWith(
                _initialCurrency,
                preferred: ref.watch(preferredCurrencyCodesProvider),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
