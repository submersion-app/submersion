import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_rows.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// What the segment editor needs to know of the route around the segment it
/// edits (issue #6156).
class SegmentRouteContext {
  const SegmentRouteContext({
    required this.route,
    required this.knownLabels,
    required this.at,
  });

  /// What the segment carries so far.
  final SegmentRoute route;

  /// The Ts reached before it, where it can start.
  final List<String> knownLabels;

  /// Where the segment begins and what it takes over there, when it starts
  /// at the T given or, with null, carries on from the last point.
  final ({double startDepth, ResolvedSegmentRoute resolved}) Function(
    String? startsAt,
  )
  at;
}

/// Which current the diver gives a segment.
enum _CurrentChoice { asBefore, none, againstMe, withMe }

/// The route fields of the segment editor, in the order dived: where the
/// segment starts, its heading and its current.
class OverheadSegmentFields extends StatefulWidget {
  const OverheadSegmentFields({
    super.key,
    required this.route,
    required this.context,
    required this.units,
    required this.onChanged,
  });

  final SegmentRoute route;
  final SegmentRouteContext context;
  final OverheadUnits units;
  final ValueChanged<SegmentRoute> onChanged;

  @override
  State<OverheadSegmentFields> createState() => _OverheadSegmentFieldsState();
}

class _OverheadSegmentFieldsState extends State<OverheadSegmentFields> {
  late final _heading = TextEditingController(
    text: switch (widget.route.headingDeg) {
      final heading? => formatDecimalForInput(heading.roundToDouble() % 360),
      null => '',
    },
  );

  /// The current's speed in metres per minute as stored, until the diver types
  /// another: read back from the field it would be rounded.
  late double? _metersPerMinute = switch (widget.route.againstMetersPerMinute) {
    final against? when against != 0 => against.abs(),
    _ => null,
  };
  late final _speed = TextEditingController(
    text: switch (_metersPerMinute) {
      final speed? => formatRoundedForInput(
        widget.units.speedDisplay(speed),
        1,
      ),
      null => '',
    },
  );
  late _CurrentChoice _choice = switch (widget.route.againstMetersPerMinute) {
    null => _CurrentChoice.asBefore,
    0 => _CurrentChoice.none,
    > 0 => _CurrentChoice.againstMe,
    _ => _CurrentChoice.withMe,
  };

  @override
  void dispose() {
    _heading.dispose();
    _speed.dispose();
    super.dispose();
  }

  ResolvedSegmentRoute get _takenOver =>
      widget.context.at(widget.route.startsAt).resolved;

  void _setHeading(NumberRead read) => widget.onChanged(switch (read) {
    NumberValue(:final value) when value <= 360 => widget.route.copyWith(
      headingDeg: value % 360,
    ),
    NumberBlank() => widget.route.copyWith(clearHeading: true),
    // The field shows what is wrong, and the form does not save.
    _ => widget.route,
  });

  void _setSpeed(NumberRead read) {
    _metersPerMinute = switch (read) {
      NumberValue(:final value) => widget.units.speedMetersPerMin(value),
      NumberBlank() || NumberInvalid() => null,
    };
    _setCurrent(_choice);
  }

  void _setCurrent(_CurrentChoice choice) {
    setState(() => _choice = choice);
    final speed = _metersPerMinute;
    widget.onChanged(switch (choice) {
      _CurrentChoice.asBefore => widget.route.copyWith(clearCurrent: true),
      _CurrentChoice.none => widget.route.copyWith(againstMetersPerMinute: 0),
      _CurrentChoice.againstMe when speed != null => widget.route.copyWith(
        againstMetersPerMinute: speed,
      ),
      _CurrentChoice.withMe when speed != null => widget.route.copyWith(
        againstMetersPerMinute: -speed,
      ),
      _ => widget.route,
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final takenOver = _takenOver;
    final before = takenOver.inheritedAgainst;
    final labels = widget.context.knownLabels;
    final startsAt = widget.route.startsAt;
    // Without a current before it, a segment left alone has none.
    final shown = before == null && _choice == _CurrentChoice.asBefore
        ? _CurrentChoice.none
        : _choice;
    Widget choice(_CurrentChoice value, String label) => ChoiceChip(
      key: Key('overheadCurrent-${value.name}'),
      label: Text(label),
      selected: shown == value,
      onSelected: (_) => _setCurrent(value),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (labels.isNotEmpty || startsAt != null) ...[
          InputDecorator(
            decoration: InputDecoration(
              labelText: l10n.plannerOverhead_startsAt,
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                key: const Key('overheadStartsAt'),
                value: startsAt,
                isExpanded: true,
                isDense: true,
                items: [
                  DropdownMenuItem(
                    child: Text(l10n.plannerOverhead_startsLast),
                  ),
                  for (final label in {...labels, ?startsAt})
                    DropdownMenuItem(value: label, child: Text(label)),
                ],
                onChanged: (label) => widget.onChanged(
                  label == null
                      ? widget.route.copyWith(clearStartsAt: true)
                      : widget.route.copyWith(startsAt: label),
                ),
              ),
            ),
          ),
          const SizedBox(height: Spacing.s16),
        ],
        NumberField(
          key: const Key('overheadHeading'),
          controller: _heading,
          integer: true,
          decoration: InputDecoration(
            labelText: l10n.plannerOverhead_heading,
            suffixText: '°',
            helperText: switch (takenOver.headingDeg) {
              final heading?
                  when widget.route.headingDeg == null &&
                      !widget.route.headingUnknown =>
                l10n.plannerOverhead_headingAsBefore(
                  widget.units.heading(heading),
                ),
              _ => null,
            },
          ),
          check: (value) => value > 360 ? '0–359°' : null,
          onChanged: _setHeading,
        ),
        const SizedBox(height: Spacing.s16),
        Text(l10n.plannerOverhead_current, style: theme.textTheme.titleSmall),
        const SizedBox(height: Spacing.s4),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s4,
          children: [
            if (before != null)
              choice(
                _CurrentChoice.asBefore,
                l10n.plannerOverhead_current_asBefore(
                  overheadCurrentText(l10n, widget.units, before),
                ),
              ),
            choice(_CurrentChoice.none, l10n.plannerOverhead_current_none),
            choice(
              _CurrentChoice.againstMe,
              l10n.plannerOverhead_current_against,
            ),
            choice(_CurrentChoice.withMe, l10n.plannerOverhead_current_with),
          ],
        ),
        if (shown == _CurrentChoice.againstMe ||
            shown == _CurrentChoice.withMe) ...[
          const SizedBox(height: Spacing.s12),
          NumberField(
            key: const Key('overheadCurrentSpeed'),
            controller: _speed,
            required: true,
            check: (value) => value <= 0 ? l10n.numberInput_required : null,
            decoration: InputDecoration(
              labelText: l10n.plannerOverhead_current,
              suffixText: widget.units.speedSymbol,
            ),
            onChanged: _setSpeed,
          ),
        ],
        if (takenOver.needsCurrentCheck &&
            shown == _CurrentChoice.asBefore) ...[
          const SizedBox(height: Spacing.s4),
          Text(
            l10n.plannerOverhead_current_check,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
