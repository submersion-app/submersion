import 'package:flutter/material.dart';

import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// A compact numeric row for one planner setting: the label on the left, a
/// fixed-width number box, and the unit outside the box so every row in the
/// planner lines up on the same two columns.
///
/// This is the planner's only numeric control. Rates, gradient factors and the
/// quick plan used to be sliders, which cost a diver the precision these
/// numbers need - one m/min of ascent rate is a pixel or two of travel on a
/// phone - and left three sections of one page looking like three apps.
///
/// An empty field reports `null` to [onChanged]; the caller decides what that
/// means (clear an override, or reset to a concrete default) - this widget
/// only handles text <-> number.
class PlanNumberField extends StatefulWidget {
  const PlanNumberField({
    super.key,
    required this.label,
    required this.value,
    required this.hintValue,
    required this.suffixText,
    required this.onChanged,
    this.decimals = 1,
    this.isInteger = false,
    this.min,
    this.max,
    this.snap,
    this.allowEmpty = true,
    this.positiveOnly = false,
    this.semanticsLabel,
    this.helperText,
    this.rangeText,
    this.outOfRangeText,
    this.onUnreadableChanged,
  });

  /// Current value in display units; null shows the hint only.
  final double? value;

  /// The effective/default value in display units, shown as a placeholder.
  final double hintValue;

  final String label;
  final String suffixText;
  final int decimals;
  final bool isInteger;

  /// Bounds of the accepted band, in display units. Text outside the band
  /// marks the box and never reaches [onChanged]; moving focus away clamps it
  /// to the nearest end, since a diver who types 99 m/min wants the fastest
  /// rate the planner allows, not a red box and no change. A field with an
  /// [outOfRangeText] refuses such text instead.
  final double? min;
  final double? max;

  /// Puts a typed value on the grid the setting is kept on, for a field that
  /// has one. The box then shows what [onChanged] got, not what was typed.
  final double Function(double value)? snap;

  /// Whether an empty box is a value in its own right. Gas options use it to
  /// clear a per-plan override; a setting the plan always has (a rate, a
  /// gradient factor) sets this false, and an emptied box comes back to the
  /// value the plan still holds when focus leaves.
  final bool allowEmpty;

  /// Reject zero without clamping to an arbitrary minimum. Preserve the
  /// precision of a positive factor even when it is smaller than 0.1.
  final bool positiveOnly;

  final String? semanticsLabel;
  final String? helperText;

  /// The accepted band in words ("5 to 150 m"), shown under the row.
  final String? rangeText;

  /// Set for a value the nearest end of the band is no substitute for, such
  /// as the depth of the dive being planned (#6016). Text outside the band
  /// then stays as typed with this message under it, and still reaches
  /// [onChanged]: the owner holds what the box shows and must not act on it
  /// while it is out of range. Text that is no number stays in the box too;
  /// see [onUnreadableChanged].
  ///
  /// Unless [allowEmpty], emptying the box reports the value from before the
  /// edit rather than null, and leaving it puts that value back.
  final String? outOfRangeText;

  /// Told when a field with an [outOfRangeText] comes to hold text that is no
  /// number, and when that text is gone. [onChanged] is silent about it, so
  /// the owner holds a value the box does not show and must not act on it.
  final ValueChanged<bool>? onUnreadableChanged;

  // Same box size as the planner altitude field. The unit sits outside
  // so every number box lines up; tweak [unitWidth] if a suffix clips.
  static const double fieldWidth = 80;
  static const double unitWidth = 48;

  /// Receives the parsed display-unit value, or null when the field is
  /// cleared.
  final ValueChanged<double?> onChanged;

  @override
  State<PlanNumberField> createState() => PlanNumberFieldState();
}

/// Public so a form that submits without moving focus can reach [commit]
/// through a `GlobalKey<PlanNumberFieldState>`.
class PlanNumberFieldState extends State<PlanNumberField> {
  late TextEditingController _controller;
  late FocusNode _focusNode;
  bool _outOfRange = false;

  /// The text cannot be read as a number. Unlike [_outOfRange], this gets a
  /// message under the row: a red border alone says something is wrong but
  /// not what (#1900).
  bool _unreadable = false;

  /// The last value inside the band when an edit began. A refusing field
  /// reports every digit, so by the time backspace has emptied the box its
  /// owner holds a leftover "1" of 18; this is what an emptied box restores.
  double? _beforeEdit;

  bool get _refusesOutOfRange => widget.outOfRangeText != null;

  String _seed(double value) => widget.positiveOnly
      ? formatDecimalForInput(value)
      : widget.isInteger
      ? formatDecimalForInput(value.roundToDouble())
      : formatRoundedForInput(value, widget.decimals);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.value != null ? _seed(widget.value!) : '',
    );
    if (_refusesOutOfRange) _outOfRange = _holdsOutOfRange(_controller.text);
    _rememberBeforeEdit();
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant PlanNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another unit makes the remembered number another value: 18 m put back
    // as 18 ft. The owner converts what it holds, so that takes its place.
    if (oldWidget.suffixText != widget.suffixText) {
      _beforeEdit = null;
      _rememberBeforeEdit();
    }
    if (oldWidget.value != widget.value) {
      final seeded = widget.value != null ? _seed(widget.value!) : '';
      if (!_keepsText(seeded)) {
        final newText = reseededText(_controller.text, seeded);
        if (_controller.text != newText) _controller.text = newText;
        // A red border belonged to the text before this value; what the box
        // shows now is the value the plan holds. build() follows, so no
        // setState.
        _outOfRange = false;
        _unreadable = false;
      }
    }
    // A clamping field settles its text on commit; a refusing one keeps it,
    // so the mark has to follow a band or a value that moves under the text.
    if (_refusesOutOfRange) _outOfRange = _holdsOutOfRange(_controller.text);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  double? _parse(String text) => switch (readNumber(
    text,
    integer: widget.isInteger,
    // Every planner setting is zero or more; the filter keeps a typed
    // minus, so a negative is refused here, not read as positive.
    allowNegative: false,
  )) {
    NumberValue(:final value) =>
      widget.positiveOnly && value == 0 ? null : value,
    // Blank is handled before parsing; unreadable text is marked by
    // [_onChanged] and put back by [commit].
    NumberBlank() || NumberInvalid() => null,
  };

  bool _inRange(double value) =>
      (widget.min == null || value >= widget.min!) &&
      (widget.max == null || value <= widget.max!);

  /// Whether a refusing field's text stays when its value changes to one that
  /// seeds as [seeded]. It does when it is that value in another spelling: the
  /// field reports every number typed, so its owner answers "00" (100 on the
  /// way to 200) with 0, and reseeding would take the caret mid-edit.
  bool _keepsText(String seeded) {
    if (!_refusesOutOfRange) return false;
    // An empty box stands for the value and is refilled on commit.
    if (_controller.text.trim().isEmpty) return true;
    final typed = _parse(_controller.text);
    // Text that is no number is the diver's to correct. Clearing it here, in
    // the middle of a build, could not be reported to the owner either.
    return typed == null || _seed(typed) == seeded;
  }

  /// Whether [text], or the held value an empty box stands for, is outside
  /// the band.
  bool _holdsOutOfRange(String text) {
    final held = text.trim().isEmpty ? widget.value : _parse(text);
    return held != null && !_inRange(held);
  }

  void _setOutOfRange(bool value) {
    if (_outOfRange != value) setState(() => _outOfRange = value);
  }

  void _setUnreadable(bool value) {
    if (_unreadable == value) return;
    setState(() => _unreadable = value);
    widget.onUnreadableChanged?.call(value);
  }

  void _onChanged(String text) {
    if (text.trim().isEmpty) {
      final restored = _refusesOutOfRange && !widget.allowEmpty
          ? _beforeEdit ?? widget.value
          : null;
      _setOutOfRange(restored != null && !_inRange(restored));
      _setUnreadable(false);
      widget.onChanged(restored);
      return;
    }
    final parsed = _parse(text);
    // Half-typed text ("1." on the way to "1.5") already reads as a number,
    // so what is left here is genuinely unreadable. The plan keeps its value
    // and the commit below puts it back in the box.
    _setUnreadable(parsed == null);
    if (parsed == null) return;
    if (!_inRange(parsed)) {
      _setOutOfRange(true);
      if (_refusesOutOfRange) widget.onChanged(parsed);
      return;
    }
    _setOutOfRange(false);
    final value = widget.snap?.call(parsed) ?? parsed;
    // Written here, not left to didUpdateWidget: a value that snaps to the
    // one the plan holds changes nothing there.
    if (value != parsed) _controller.text = _seed(value);
    widget.onChanged(value);
  }

  void _handleFocusChange() {
    if (_focusNode.hasFocus) {
      _rememberBeforeEdit();
    } else {
      commit();
    }
  }

  void _rememberBeforeEdit() {
    final value = widget.value;
    if (value != null && _inRange(value)) _beforeEdit = value;
  }

  /// Commits the box: out-of-range text settles on the nearest legal value,
  /// and text that is not a number at all falls back to the value the plan
  /// still holds, so no box is left showing something the plan does not have.
  /// A field with an [PlanNumberField.outOfRangeText] keeps both as typed,
  /// marked, and only refills an emptied box.
  ///
  /// Leaving the field does this on its own. A submit button has to call it
  /// first, because on a touch screen tapping a button does not take focus
  /// from the box.
  void commit() {
    final text = _controller.text;
    if (text.trim().isEmpty) {
      if (widget.allowEmpty || widget.value == null) return;
      _controller.text = _seed(widget.value!);
      if (!_refusesOutOfRange) _setOutOfRange(false);
      return;
    }
    if (_refusesOutOfRange) return;

    final parsed = _parse(text);
    if (parsed == null) {
      _controller.text = widget.value != null ? _seed(widget.value!) : '';
      _setOutOfRange(false);
      _setUnreadable(false);
      return;
    }
    if (_inRange(parsed)) {
      // Text left half-typed ("1.") settles on the usual spelling. Text with
      // more decimals than the box shows is a different number, and stays.
      final settled = _seed(parsed);
      if (text != settled && _parse(settled) == parsed) {
        _controller.text = settled;
      }
      return;
    }

    // A missing bound is open, not the typed value: clamp(min, parsed)
    // throws when the text is below a field that has only a minimum.
    final clamped = parsed
        .clamp(
          widget.min ?? double.negativeInfinity,
          widget.max ?? double.infinity,
        )
        .toDouble();
    _controller.text = _seed(clamped);
    _setOutOfRange(false);
    widget.onChanged(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(widget.label)),
          const SizedBox(width: 8),
          SizedBox(
            width: PlanNumberField.fieldWidth,
            child: Semantics(
              label: widget.semanticsLabel ?? widget.label,
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  hintText: _seed(widget.hintValue),
                  // Tinted to read as "this is the Settings default, not
                  // your value" at a glance (issue #3552) - the hint only
                  // ever shows while the box is empty, so no typed value is
                  // ever recolored by this.
                  hintStyle: TextStyle(color: theme.colorScheme.primary),
                  // A bare red border: the row has no space for a message and
                  // an error line would shift every row below it.
                  errorText: _outOfRange || _unreadable ? '' : null,
                  errorStyle: const TextStyle(height: 0, fontSize: 0),
                ),
                keyboardType: TextInputType.numberWithOptions(
                  decimal: !widget.isInteger,
                ),
                // Separators are kept even for whole numbers: a digits-only
                // filter turned "5.5" into 55, where readNumber now reports
                // a fraction as unreadable (#1900 review).
                inputFormatters: numberInputFormatters(),
                onChanged: _onChanged,
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: PlanNumberField.unitWidth,
            child: Text(widget.suffixText),
          ),
        ],
      ),
    );
    final message = _unreadable
        ? invalidNumberText(
            context,
            _controller.text,
            integer: widget.isInteger,
            allowNegative: false,
          )
        : _outOfRange
        ? widget.outOfRangeText
        : null;
    final note = message ?? widget.rangeText;
    // Always the same Column, with the note as an optional last child:
    // swapping the root widget would remount the field and close its input
    // connection mid-typing. Without a band to show, the rows below shift
    // only for as long as the diver has something to fix.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        if (widget.helperText != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 4),
            child: Text(
              widget.helperText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (note != null)
          Text(
            note,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall?.copyWith(
              color: message != null
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
