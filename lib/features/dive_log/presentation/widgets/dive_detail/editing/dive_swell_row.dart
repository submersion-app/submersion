import 'package:flutter/material.dart';

import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/formatters/swell_display.dart';
import 'package:submersion/features/dive_log/presentation/providers/swell_input_mode_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_input.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';
import 'package:submersion/shared/widgets/record_editing/record_field_marks.dart';
import 'package:submersion/shared/widgets/record_editing/record_number_row.dart';
import 'package:submersion/shared/widgets/record_editing/reveal_answering.dart';
import 'package:submersion/shared/widgets/record_editing/text_keeping_caret.dart';

/// The swell input of the Environment card: a band or a height, bound to the
/// sitting (issue #5197). Built like the visibility row.
///
/// The sitting holds swell as one value ([diveSwellField]), and whatever was
/// set last is what is saved. The Range and Precise switch only chooses
/// which input is on show; it sets nothing.
///
/// A height is typed in the diver's depth unit at one decimal. A number the
/// row put on show itself stands for the value behind it, so a swell stored
/// as 0.79 m and shown as 2.6 ft is not rewritten by typing 2.6. Emptying the
/// number means no height: a dive stored with a range goes back to it.
class DiveSwellRow extends ConsumerStatefulWidget {
  const DiveSwellRow({super.key, required this.session});

  final EditSession<Dive> session;

  @override
  ConsumerState<DiveSwellRow> createState() => _DiveSwellRowState();
}

class _DiveSwellRowState extends ConsumerState<DiveSwellRow>
    with RevealAnswering<DiveSwellRow>, RecordFieldMarks<Dive, DiveSwellRow> {
  late UnitFormatter _units = ref.read(unitFormatterProvider);
  late SwellInputMode _mode =
      widget.session.valueOf(diveSwellField).naturalMode ?? _rememberedMode();

  /// The remembered mode is a convenience: where it cannot be read (no
  /// preferences on this device), the card still opens, in Range.
  SwellInputMode _rememberedMode() {
    try {
      return ref.read(swellInputModeProvider);
    } catch (_) {
      return SwellInputMode.range;
    }
  }

  /// Made when the row first needs it, never on the way out.
  FieldTextBinding<Dive, StoredSwell>? _bound;

  FieldTextBinding<Dive, StoredSwell> get _binding => _bound ??= _bind();

  /// The height whose number this row last put on show itself.
  double? _onShowMeters;

  @override
  String get markCardId => diveSwellField.cardId;

  @override
  String get markFieldId => diveSwellField.id;

  FieldTextBinding<Dive, StoredSwell> _bind() => FieldTextBinding(
    session: widget.session,
    field: diveSwellField,
    format: _show,
    parse: _parse,
    onUnreadableChanged: reportUnreadable,
  );

  String _show(StoredSwell value) {
    _onShowMeters = value.meters;
    return _format(value.meters);
  }

  /// The height in the diver's unit at one decimal, or nothing.
  String _format(double? meters) => meters == null
      ? ''
      : formatRoundedForInput(_units.convertDepth(meters), 1);

  double? _shownNumber(double meters) => switch (readNumber(_format(meters))) {
    NumberValue(:final value) => value,
    NumberBlank() || NumberInvalid() => null,
  };

  FieldInput<StoredSwell> _parse(String text) {
    final session = widget.session;
    final current = session.valueOf(diveSwellField);
    final stored = StoredSwell.of(session.stored);
    switch (readNumber(text, allowNegative: false)) {
      case NumberBlank():
        // Emptying a height means none: a dive stored with a range goes
        // back to it.
        if (current.meters == null) return FieldValue(current);
        return FieldValue(stored.meters == null ? stored : StoredSwell.none);
      case NumberInvalid():
        return const FieldUnreadable();
      case NumberValue(value: final typed):
        return FieldValue(
          StoredSwell(
            meters: storedValueOfTyped(
              typed,
              onShow: _onShowMeters,
              stored: stored.meters,
              shownNumber: _shownNumber,
              fromDisplay: _units.depthToMeters,
            ),
          ),
        );
    }
  }

  void _setMode(SwellInputMode mode) {
    if (mode == _mode) return;
    if (_binding.isUnreadable) {
      _binding.controller.replaceTextKeepingCaret(
        _show(widget.session.valueOf(diveSwellField)),
      );
    }
    setState(() => _mode = mode);
  }

  /// What the sitting holds that the input on show cannot say: the band a
  /// height falls in, the range a chip or an import stands for, or, in
  /// Range, a height no chip can show.
  String? _caption(StoredSwell value, UnitFormatter units) {
    final l10n = context.l10n;
    if (value.meters case final meters?) {
      return switch (_mode) {
        SwellInputMode.precise => swellBandName(
          swellBandForShown(meters, units.settings.depthUnit),
          l10n,
        ),
        SwellInputMode.range => formatSwellHeight(meters, l10n, units),
      };
    }
    if (value.range case final range?) {
      return formatSwellRange(range, l10n, units);
    }
    return null;
  }

  @override
  void didUpdateWidget(DiveSwellRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session == widget.session) return;
    withdrawMark();
    _bound?.dispose();
    _bound = null;
    _mode = widget.session.valueOf(diveSwellField).naturalMode ?? _mode;
  }

  @override
  void dispose() {
    _bound?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(unitFormatterProvider, (_, units) {
      _units = units;
      _bound?.resync();
    });
    final units = ref.watch(unitFormatterProvider);
    final session = widget.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final value = session.valueOf(diveSwellField);
        final range = value.range;
        return SwellInput(
          mode: _mode,
          onModeChanged: _setMode,
          controller: _binding.controller,
          depthSymbol: units.depthSymbol,
          inputValidator: numberValidator(context, allowNegative: false),
          onPreciseChanged: (_) {},
          band: range == null ? null : swellBandMatching(range),
          onBandChanged: (picked) => session.set(
            diveSwellField,
            picked == null
                ? StoredSwell.none
                : StoredSwell(range: picked.range),
          ),
          caption: _caption(value, units),
        );
      },
    );
  }
}
