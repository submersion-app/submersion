import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/gas_switch_time_suggestions.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/gas_switch_time_chips.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_append_row.dart';
import 'package:submersion/shared/widgets/forms/form_caption.dart';
import 'package:submersion/shared/widgets/forms/form_overline.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';
import 'package:submersion/shared/widgets/forms/minutes_seconds_field.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// Which part of a switch the diver changed, so the page knows whether to
/// refill the depth from the profile (a time change) or leave a depth the
/// diver typed alone.
enum GasSwitchField { time, tank, depth }

/// The gas switch list under the cylinders on the dive edit page (issue
/// #32): one row per switch, each with the time from the start of the
/// dive, the cylinder switched to and the depth, plus a line naming the
/// cylinder the dive starts on. The page owns the order: rows are shown as
/// given, and [onTimeSettled] tells the page a time field was left so it
/// can re-sort then, not while a time is still being typed. Validation
/// runs through the enclosing [Form], which is how the page blocks Save.
class GasSwitchesEditor extends StatelessWidget {
  const GasSwitchesEditor({
    super.key,
    required this.switches,
    required this.tanks,
    required this.units,
    required this.maxTimestamp,
    required this.startingTank,
    required this.removedWithTankCount,
    required this.onChanged,
    required this.onRemove,
    required this.onAdd,
    this.minTimestamp = 0,
    this.onTimeSettled,
    this.breathStarts = const {},
    this.onPickTime,
    this.detectedEditCount = 0,
    this.onFillDetected,
    this.invalidAsStoredIds = const {},
  });

  /// The switches in the order to show them.
  final List<GasSwitch> switches;

  /// The dive's cylinders in editor order, which numbers them.
  final List<DiveTank> tanks;

  final UnitFormatter units;

  /// The dive's runtime in seconds; null when nothing says how long it was.
  final int? maxTimestamp;

  /// The earliest second a switch may fall on: 0, or the profile's first
  /// sample when a computer started before the primary one (#4296, #4335).
  final int minTimestamp;

  /// The cylinder the dive starts on; null hides the line.
  final DiveTank? startingTank;

  /// Switches dropped because their cylinder was removed, shown until the
  /// next edit.
  final int removedWithTankCount;

  final void Function(GasSwitch updated, GasSwitchField field) onChanged;
  final ValueChanged<String> onRemove;
  final VoidCallback onAdd;

  /// A time field was left; the argument is the switch id.
  final ValueChanged<String>? onTimeSettled;

  /// When each cylinder started being breathed, by tank id, which a row
  /// offers as one-tap fills for its time.
  final Map<String, List<int>> breathStarts;

  /// Opens the profile picker for a row; null when there is no profile to
  /// pick on, which hides the control.
  final ValueChanged<GasSwitch>? onPickTime;

  /// How many rows [onFillDetected] adds or changes to match the cylinder
  /// pressures (issue #4335); the action shows only when it is positive.
  final int detectedEditCount;

  /// Fills in the switches the cylinder pressures show.
  final VoidCallback? onFillDetected;

  /// Switches saved already outside the dive or on a shared second, and not
  /// changed since (issue #4527): each row says so in a note that does not
  /// fail the form, so an old import never blocks an unrelated edit.
  final Set<String> invalidAsStoredIds;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final start = startingTank;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormOverline(label: l10n.diveLog_edit_overline_gasSwitches),
        FormCaption(l10n.diveLog_edit_gasSwitches_caption),
        if (start != null)
          FormCaption(
            l10n.diveLog_edit_gasSwitches_startsOn(
              gasSwitchTankLabel(l10n, tanks, start),
            ),
          ),
        if (removedWithTankCount > 0)
          FormCaption(
            l10n.diveLog_edit_gasSwitches_removedWithTank(removedWithTankCount),
          ),
        for (final sw in switches)
          _GasSwitchRow(
            key: ValueKey('gas-switch-row-${sw.id}'),
            gasSwitch: sw,
            tanks: tanks,
            units: units,
            minTimestamp: minTimestamp,
            maxTimestamp: maxTimestamp,
            otherTimestamps: {
              for (final other in switches)
                if (other.id != sw.id) other.timestamp,
            },
            suggestedTimes: gasSwitchTimeSuggestions(
              row: sw,
              tank: tanks.where((t) => t.id == sw.tankId).firstOrNull,
              starts: breathStarts[sw.tankId] ?? const [],
              switches: switches,
              maxTimestamp: maxTimestamp,
            ),
            onChanged: onChanged,
            onRemove: onRemove,
            onTimeSettled: onTimeSettled,
            onPickTime: onPickTime,
            invalidAsStored: invalidAsStoredIds.contains(sw.id),
          ),
        if (onFillDetected case final fill? when detectedEditCount > 0)
          FormAppendRow(
            label: l10n.diveLog_edit_gasSwitches_fillDetected(
              detectedEditCount,
            ),
            onTap: fill,
          ),
        FormAppendRow(label: l10n.diveLog_edit_gasSwitches_add, onTap: onAdd),
      ],
    );
  }
}

/// "Tank 2 · Deco · EAN50": the cylinder's number in [tanks], its role and
/// its gas, the way the cylinder rows name it.
String gasSwitchTankLabel(
  AppLocalizations l10n,
  List<DiveTank> tanks,
  DiveTank tank,
) {
  final number = tanks.indexWhere((t) => t.id == tank.id) + 1;
  return '${l10n.diveLog_edit_tankCard_title(number)} · '
      '${tank.role.localizedName(l10n)} · ${tank.gasMix.localizedName(l10n)}';
}

class _GasSwitchRow extends StatefulWidget {
  const _GasSwitchRow({
    super.key,
    required this.gasSwitch,
    required this.tanks,
    required this.units,
    required this.minTimestamp,
    required this.maxTimestamp,
    required this.otherTimestamps,
    required this.suggestedTimes,
    required this.onChanged,
    required this.onRemove,
    required this.onTimeSettled,
    required this.onPickTime,
    required this.invalidAsStored,
  });

  final GasSwitch gasSwitch;
  final List<DiveTank> tanks;
  final UnitFormatter units;
  final int minTimestamp;
  final int? maxTimestamp;
  final Set<int> otherTimestamps;
  final List<int> suggestedTimes;
  final void Function(GasSwitch updated, GasSwitchField field) onChanged;
  final ValueChanged<String> onRemove;
  final ValueChanged<String>? onTimeSettled;
  final ValueChanged<GasSwitch>? onPickTime;

  /// Saved this way and untouched: its problem is a note, not an error.
  final bool invalidAsStored;

  @override
  State<_GasSwitchRow> createState() => _GasSwitchRowState();
}

class _GasSwitchRowState extends State<_GasSwitchRow> {
  late final TextEditingController _depth = TextEditingController(
    text: _depthText(widget.gasSwitch.depth),
  );

  String _depthText(double? meters) => meters == null
      ? ''
      : widget.units.convertDepth(meters).toStringAsFixed(1);

  double? _parseDepth(String text) =>
      switch (readNumber(text, allowNegative: false)) {
        NumberValue(:final value) => widget.units.depthToMeters(value),
        _ => null,
      };

  @override
  void didUpdateWidget(_GasSwitchRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A depth filled in from the profile replaces the text; a depth the
    // diver typed, which already reads as the new value, stays as typed.
    final depth = widget.gasSwitch.depth;
    if (depth != oldWidget.gasSwitch.depth &&
        _parseDepth(_depth.text) != depth) {
      // After the frame: a controller write here notifies the Form while
      // the editor is still building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _depth.text = _depthText(depth);
      });
    }
  }

  @override
  void dispose() {
    _depth.dispose();
    super.dispose();
  }

  String? _timeError(AppLocalizations l10n, int seconds) {
    final max = widget.maxTimestamp;
    if (seconds < widget.minTimestamp || (max != null && seconds > max)) {
      return l10n.diveLog_edit_gasSwitches_timeRangeError;
    }
    if (widget.otherTimestamps.contains(seconds)) {
      return l10n.diveLog_edit_gasSwitches_duplicateError;
    }
    return null;
  }

  /// A chip stands in for typing [seconds] and leaving the field.
  void _useTime(int seconds) {
    final sw = widget.gasSwitch;
    widget.onChanged(sw.copyWith(timestamp: seconds), GasSwitchField.time);
    widget.onTimeSettled?.call(sw.id);
  }

  /// Below this width the three fields no longer fit on one line with their
  /// labels, so the cylinder picker, the widest, takes a line of its own.
  static const double _oneLineMinWidth = 520;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sw = widget.gasSwitch;
    // A suit inflation bottle is not breathed, so it is offered as a switch
    // target only when a downloaded switch already names it (issue #4243).
    final targets = [
      for (final t in widget.tanks)
        if (t.role.isBreathingGas || t.id == sw.tankId) t,
    ];
    final tankIds = {for (final t in targets) t.id};
    final onPickTime = widget.onPickTime;

    final time = MinutesSecondsField(
      key: ValueKey('gas-switch-time-${sw.id}'),
      seconds: sw.timestamp,
      label: l10n.diveLog_edit_gasSwitches_time,
      formatErrorText: l10n.diveLog_edit_gasSwitches_timeFormatError,
      validator: (seconds) =>
          widget.invalidAsStored ? null : _timeError(l10n, seconds),
      helperText: widget.invalidAsStored
          ? _timeError(l10n, sw.timestamp)
          : null,
      onSettled: () => widget.onTimeSettled?.call(sw.id),
      suffixIcon: onPickTime == null
          ? null
          : IconButton(
              key: ValueKey('gas-switch-pick-${sw.id}'),
              icon: const Icon(Icons.show_chart),
              tooltip: l10n.diveLog_edit_gasSwitches_pickOnProfile,
              onPressed: () => onPickTime(sw),
            ),
      onChanged: (seconds) {
        if (seconds == null) return;
        widget.onChanged(sw.copyWith(timestamp: seconds), GasSwitchField.time);
      },
    );
    final picker = DropdownButtonFormField<String>(
      key: ValueKey('gas-switch-tank-${sw.id}'),
      initialValue: tankIds.contains(sw.tankId) ? sw.tankId : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.diveLog_edit_gasSwitches_switchTo,
        isDense: true,
      ),
      items: [
        for (final tank in targets)
          DropdownMenuItem(
            value: tank.id,
            child: Text(
              gasSwitchTankLabel(l10n, widget.tanks, tank),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (id) {
        if (id == null) return;
        widget.onChanged(sw.copyWith(tankId: id), GasSwitchField.tank);
      },
    );
    final depth = NumberField(
      key: ValueKey('gas-switch-depth-${sw.id}'),
      controller: _depth,
      decoration: InputDecoration(
        labelText: l10n.diveLog_edit_gasSwitches_depth,
        suffixText: widget.units.depthSymbol,
        isDense: true,
      ),
      onChanged: (read) => switch (read) {
        NumberValue(:final value) => widget.onChanged(
          sw.copyWith(depth: widget.units.depthToMeters(value)),
          GasSwitchField.depth,
        ),
        NumberBlank() => widget.onChanged(
          sw.copyWith(clearDepth: true),
          GasSwitchField.depth,
        ),
        // The field shows why the text cannot be read and blocks the
        // save; the stored depth stands until it can.
        NumberInvalid() => null,
      },
    );
    final remove = IconButton(
      key: ValueKey('gas-switch-remove-${sw.id}'),
      icon: const Icon(Icons.remove_circle_outline),
      tooltip: l10n.diveLog_edit_gasSwitches_remove,
      onPressed: () => widget.onRemove(sw.id),
    );

    final fields = _buildFields(
      time: time,
      picker: picker,
      depth: depth,
      remove: remove,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        FormStyle.rowPadding.left,
        FormStyle.rowPadding.top,
        6,
        FormStyle.rowPadding.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          fields,
          if (widget.suggestedTimes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: FormStyle.fieldGap),
              child: GasSwitchTimeChips(
                times: widget.suggestedTimes,
                onSelected: _useTime,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFields({
    required Widget time,
    required Widget picker,
    required Widget depth,
    required Widget remove,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _oneLineMinWidth) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: time),
              const SizedBox(width: 8),
              // The widest field: its closed label names the cylinder,
              // its role and its gas, which is what the diver picks by.
              Expanded(flex: 5, child: picker),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: depth),
              remove,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: time),
                const SizedBox(width: 8),
                Expanded(child: depth),
                remove,
              ],
            ),
            const SizedBox(height: FormStyle.fieldGap),
            picker,
          ],
        );
      },
    );
  }
}
