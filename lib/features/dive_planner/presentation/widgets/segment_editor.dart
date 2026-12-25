import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/minutes_seconds.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_segment_fields.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/features/planner/presentation/providers/max_segment_duration_provider.dart';
import 'package:submersion/features/planner/presentation/widgets/max_duration_hint.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

const _uuid = Uuid();

/// Dialog for creating and editing dive plan segments.
///
/// A segment is a waypoint: a depth to reach and a time to spend. It has no
/// declared type, so there is no type picker and no field that a type choice
/// could rewrite. Whether the leg reads as a descent, a level or an ascent
/// follows from [startDepth] and the depth entered, and is shown back to the
/// diver as they type.
class SegmentEditor extends ConsumerStatefulWidget {
  /// Segment to edit (null for a new segment).
  final PlanSegment? segment;

  /// Where this leg begins, in meters: the previous segment's target depth, or
  /// 0 for the first segment in the plan.
  ///
  /// Not editable. It is a property of the segment's position in the profile,
  /// so the only way to change it is to change the segment before this one.
  final double startDepth;

  /// Available tanks for gas selection. On a CCR plan the caller passes the
  /// diluents only: a loop segment never breathes bailout (#3220).
  final List<DiveTank> availableTanks;

  /// The segment can only breathe the one tank in [availableTanks] -- a CCR
  /// plan with a single diluent -- so the picker is replaced by that tank's
  /// name, and the segment is saved on it (#3220).
  final bool tankLocked;

  /// The plan's resolved descent and ascent rates in m/min: the ones
  /// `expandRateSplitSegments` flies a rate-split leg at, so the checkbox
  /// and the summary line name the same rate the profile uses (#5424).
  final double descentRate;
  final double ascentRate;

  /// The route around the segment on an overhead plan, which shows its
  /// route fields and then sets where the segment starts (issue #6156).
  /// Null on any other plan.
  final SegmentRouteContext? routeContext;

  /// Callback when segment is saved, with what it carries of the route on
  /// an overhead plan.
  final void Function(PlanSegment segment, SegmentRoute? route) onSave;

  const SegmentEditor({
    super.key,
    this.segment,
    this.startDepth = 0,
    required this.descentRate,
    required this.ascentRate,
    required this.availableTanks,
    this.tankLocked = false,
    this.routeContext,
    required this.onSave,
  });

  @override
  ConsumerState<SegmentEditor> createState() => _SegmentEditorState();
}

class _SegmentEditorState extends ConsumerState<SegmentEditor> {
  late TextEditingController _depthController;
  late TextEditingController _durationController;
  late String _selectedTankId;
  bool _unitsInitialized = false;

  /// Whether the chart and the deco computation should read this segment as
  /// travel (at the plan's configured descent/ascent rate) followed by a
  /// hold at the target depth for whatever time remains of the duration
  /// entered below, instead of stretching the whole duration linearly
  /// across the depth change (#3264). The segment itself is unaffected --
  /// one entry in the list, the same authored duration either way.
  late bool _splitAtConfiguredRate;

  /// Whether the diver has typed in the depth or duration field. Until
  /// then the segment's own values stand, not the rounded ones the fields
  /// show (#5431).
  bool _depthEdited = false;
  bool _durationEdited = false;

  /// The route fields as they stand, on an overhead plan.
  late SegmentRoute? _route = widget.routeContext?.route;

  /// Where the leg begins: at the T the diver starts it at, else as the
  /// caller says.
  double get _startDepth {
    final context = widget.routeContext;
    return context == null
        ? widget.startDepth
        : context.at(_route?.startsAt).startDepth;
  }

  void _setRoute(SegmentRoute route, UnitFormatter units) => setState(() {
    final moved = route.startsAt != _route?.startsAt;
    _route = route;
    // A new segment starts out level, wherever it starts.
    if (moved && widget.segment == null && !_depthEdited) {
      _depthController.text = formatDecimalForInput(
        units.convertDepth(_startDepth).roundToDouble(),
      );
    }
  });

  @override
  void initState() {
    super.initState();
    final segment = widget.segment;

    // Initialize with raw meter values - will convert in first build.
    // Every seed goes through formatDecimalForInput so the diver's locale
    // decides the separator and the parse half can read it back (#1091).
    // A new segment seeds at the depth it starts from, which makes it a level
    // leg until the diver changes it. Unrounded here: the first build rounds
    // it in the diver's unit, and rounding in metres first would land a feet
    // start depth on a different whole foot (_targetMeters).
    _depthController = TextEditingController(
      text: formatDecimalForInput(segment?.targetDepth ?? _startDepth),
    );
    _durationController = TextEditingController(
      text: formatDecimalForInput(
        segment != null ? (segment.durationSeconds ~/ 60).toDouble() : 20,
      ),
    );
    // A segment authored on a tank the editor no longer offers (a CCR plan's
    // bailout, say, from before the segment's tank stopped being diluent)
    // opens on the first offered tank rather than on a value the picker
    // cannot show.
    final current = segment?.tankId;
    _selectedTankId =
        current != null && widget.availableTanks.any((t) => t.id == current)
        ? current
        : widget.availableTanks.first.id;
    _splitAtConfiguredRate = segment?.splitAtConfiguredRate ?? false;
  }

  final _formKey = GlobalKey<FormState>();

  /// A field's value for the summary line: blank or unreadable text reads
  /// as 0, the same as before, and the field shows its own error.
  double _summaryValue(
    TextEditingController controller, {
    bool integer = false,
  }) => switch (readNumber(controller.text, integer: integer)) {
    NumberValue(:final value) => value,
    NumberBlank() || NumberInvalid() => 0,
  };

  @override
  void dispose() {
    _depthController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.segment == null;
    final units = ref.watch(unitFormatterProvider);

    // Convert meter values to user's preferred units on first build
    if (!_unitsInitialized) {
      _unitsInitialized = true;
      _convertControllersToUserUnits(units);
    }

    return AlertDialog(
      title: Text(
        isNew
            ? context.l10n.divePlanner_segmentEditor_addTitle
            : context.l10n.divePlanner_segmentEditor_editTitle,
      ),
      // A fixed width, so the summary line wraps rather than widening the
      // dialog: the split summary is far longer than the average one, and
      // ticking the box used to make the whole dialog jump (#5424). Narrow
      // screens still clamp it to what fits.
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // What the numbers below add up to. Shown rather than asked, so
                // the inference is visible instead of magic.
                _DerivedPhaseLine(summary: _phaseSummary(units)),
                const SizedBox(height: 16),

                // Where it starts, its heading and its current come first,
                // in the order dived (issue #6156).
                if (widget.routeContext case final routeContext?) ...[
                  OverheadSegmentFields(
                    route: _route!,
                    context: routeContext,
                    units: OverheadUnits(units),
                    onChanged: (route) => _setRoute(route, units),
                  ),
                  const SizedBox(height: 16),
                ],

                // Target depth
                NumberField(
                  controller: _depthController,
                  decoration: InputDecoration(
                    labelText: context.l10n.divePlanner_segmentEditor_depth(
                      units.depthSymbol,
                    ),
                  ),
                  onChanged: (_) => setState(() => _depthEdited = true),
                ),
                const SizedBox(height: 16),

                // Duration input
                NumberField(
                  controller: _durationController,
                  integer: true,
                  decoration: InputDecoration(
                    labelText: context.l10n.divePlanner_segmentEditor_duration,
                  ),
                  onChanged: (_) => setState(() => _durationEdited = true),
                ),
                // The longest duration within every gas limit (#5426).
                MaxDurationHint(
                  request: _maxDurationRequest(units),
                  currentMinutes: _summaryValue(
                    _durationController,
                    integer: true,
                  ).toInt(),
                  // Marked as edited, so the save takes the applied minutes
                  // rather than the segment's own duration (#5431).
                  onApply: (minutes) => setState(() {
                    _durationController.text = '$minutes';
                    _durationEdited = true;
                  }),
                ),

                // Only meaningful when this segment actually changes depth --
                // a level leg has no travel portion for a rate to govern.
                if (_targetMeters(units) != _startDepth)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _splitAtConfiguredRate,
                    // Names the direction and the rate itself, and where the
                    // time the travel leaves over is spent (#5424).
                    title: Text(_splitTitle(units)),
                    subtitle: Text(
                      context.l10n.divePlanner_segmentEditor_splitRemainder(
                        units.formatDepth(_targetMeters(units), decimals: 0),
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    onChanged: (value) {
                      setState(() => _splitAtConfiguredRate = value ?? false);
                    },
                  ),
                const SizedBox(height: 16),

                // Tank selection -- or, with one tank the segment can
                // breathe, just that tank's name.
                if (widget.tankLocked)
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: context.l10n.divePlanner_segmentEditor_tankGas,
                    ),
                    child: Text(
                      widget.availableTanks.first.name ??
                          widget.availableTanks.first.gasMix.localizedName(
                            context.l10n,
                          ),
                    ),
                  )
                else
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: context.l10n.divePlanner_segmentEditor_tankGas,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedTankId,
                        isExpanded: true,
                        isDense: true,
                        items: widget.availableTanks.inGasOrder.map((tank) {
                          return DropdownMenuItem(
                            value: tank.id,
                            child: Text(
                              tank.name ??
                                  tank.gasMix.localizedName(context.l10n),
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() => _selectedTankId = value);
                          }
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(context.l10n.common_action_save),
        ),
      ],
    );
  }

  /// The phase and rate implied by the fields as they currently stand.
  ///
  /// Only descent, ascent and level are distinguishable here: telling a deco
  /// stop from the bottom needs the rest of the profile, so the segment list
  /// makes that call, not this dialog.
  String _phaseSummary(UnitFormatter units) {
    final l10n = context.l10n;
    final targetMeters = _targetMeters(units);
    final durationSeconds = _durationSeconds();
    final decimals = _summaryDepthDecimals(units, targetMeters);
    final startDisplay = units.formatDepth(_startDepth, decimals: decimals);
    final targetDisplay = units.formatDepth(targetMeters, decimals: decimals);

    if (targetMeters == _startDepth) {
      return l10n.divePlanner_segmentEditor_derivedLevel(targetDisplay);
    }

    final descending = targetMeters > _startDepth;
    final rate = _configuredRate(descending: descending);
    // Checked, the leg is flown the way expandRateSplitSegments flies it:
    // travel at the configured rate, then a hold for whatever time is left,
    // or the travel alone, stretched, when the duration is too short for it.
    if (_splitAtConfiguredRate && rate > 0) {
      final travelSeconds = PlanSegment.travelSeconds(
        metres: targetMeters - _startDepth,
        ratePerMinute: rate,
      );
      final holdSeconds = durationSeconds - travelSeconds;
      final rateText = _formatRate(units, rate);
      final travel = formatMinutesSeconds(travelSeconds);
      if (holdSeconds <= 0) {
        return descending
            ? l10n.divePlanner_segmentEditor_derivedDescentTravelOnly(
                startDisplay,
                targetDisplay,
                rateText,
                travel,
              )
            : l10n.divePlanner_segmentEditor_derivedAscentTravelOnly(
                startDisplay,
                targetDisplay,
                rateText,
                travel,
              );
      }
      final hold = formatMinutesSeconds(holdSeconds);
      return descending
          ? l10n.divePlanner_segmentEditor_derivedDescentSplit(
              startDisplay,
              targetDisplay,
              rateText,
              travel,
              hold,
            )
          : l10n.divePlanner_segmentEditor_derivedAscentSplit(
              startDisplay,
              targetDisplay,
              rateText,
              travel,
              hold,
            );
    }

    // A rate needs a duration to divide by; without one the leg is an
    // instantaneous depth change and only its direction is known.
    final rateDisplay = durationSeconds > 0
        ? units.formatDepthRate(
            (targetMeters - _startDepth).abs() / (durationSeconds / 60),
            decimals: 1,
          )
        : null;

    if (targetMeters > _startDepth) {
      return rateDisplay == null
          ? l10n.divePlanner_segmentEditor_derivedDescentNoRate(
              startDisplay,
              targetDisplay,
            )
          : l10n.divePlanner_segmentEditor_derivedDescent(
              startDisplay,
              targetDisplay,
              rateDisplay,
            );
    }
    return rateDisplay == null
        ? l10n.divePlanner_segmentEditor_derivedAscentNoRate(
            startDisplay,
            targetDisplay,
          )
        : l10n.divePlanner_segmentEditor_derivedAscent(
            startDisplay,
            targetDisplay,
            rateDisplay,
          );
  }

  /// The target depth in meters (#5431).
  ///
  /// The field shows a whole number in the diver's unit, so reading it back
  /// would move an untouched 23.4 m to 23 m, or an imperial 60 m to 60.05 m.
  /// Until the diver edits the field, the segment's own depth stands.
  /// Typed as a whole number, a value that is exactly how the segment's own
  /// depth or the start depth is shown means that exact depth, so typing
  /// the shown value back changes nothing and a level leg stays level in
  /// any unit. A typed decimal ("23.0") is taken as typed, and a blank field
  /// is the surface, as it always was.
  double _targetMeters(UnitFormatter units) {
    final own = widget.segment?.targetDepth ?? _startDepth;
    if (!_depthEdited) return own;
    final text = _depthController.text;
    final typed = switch (readNumber(text)) {
      NumberValue(:final value) => value,
      // Blank is the surface; unreadable text shows its own error and
      // never gets saved, so 0 only feeds the summary meanwhile.
      NumberBlank() || NumberInvalid() => null,
    };
    if (typed == null) return 0;
    if (!typedDecimalSeparator(text)) {
      for (final exact in [own, _startDepth]) {
        if (typed == units.convertDepth(exact).roundToDouble()) return exact;
      }
    }
    return units.depthToMeters(typed);
  }

  /// The duration in seconds (#5431): the segment's own, to the second,
  /// until the diver changes the minutes the field shows. A logged dive
  /// taken into the planner or a DPV mission carries seconds the field
  /// cannot show, and typing the shown minutes back keeps them.
  int _durationSeconds() {
    final segment = widget.segment;
    final minutes = _summaryValue(_durationController, integer: true).toInt();
    if (segment != null &&
        (!_durationEdited || minutes == segment.durationSeconds ~/ 60)) {
      return segment.durationSeconds;
    }
    return minutes * 60;
  }

  /// Decimals for the summary's depths: none, unless the start and the
  /// target differ by less than one shown unit, which would otherwise read
  /// "Descent 23m → 23m".
  int _summaryDepthDecimals(UnitFormatter units, double targetMeters) {
    if (targetMeters == _startDepth) return 0;
    final start = units.formatDepth(_startDepth, decimals: 0);
    final target = units.formatDepth(targetMeters, decimals: 0);
    return start == target ? 1 : 0;
  }

  /// The rate a rate-split leg in this direction is flown at, in m/min.
  double _configuredRate({required bool descending}) =>
      descending ? widget.descentRate : widget.ascentRate;

  /// "Descend at 18m/min" or "Ascend at 9m/min", by the leg's direction.
  String _splitTitle(UnitFormatter units) {
    final descending = _targetMeters(units) > _startDepth;
    final rate = _formatRate(units, _configuredRate(descending: descending));
    return descending
        ? context.l10n.divePlanner_segmentEditor_splitDescendAt(rate)
        : context.l10n.divePlanner_segmentEditor_splitAscendAt(rate);
  }

  /// A configured rate in the diver's units: whole when it is whole in
  /// those units ("18m/min"), one decimal otherwise ("4.5m/min",
  /// "29.5ft/min").
  String _formatRate(UnitFormatter units, double metersPerMin) {
    final shown = units.convertDepth(metersPerMin);
    final whole = (shown - shown.roundToDouble()).abs() < 0.05;
    return units.formatDepthRate(metersPerMin, decimals: whole ? 0 : 1);
  }

  /// Convert controller values from meters to user's preferred units.
  void _convertControllersToUserUnits(UnitFormatter units) {
    // The seed is always readable; it came from formatDecimalForInput.
    final depthMeters = _summaryValue(_depthController);
    _depthController.text = formatDecimalForInput(
      units.convertDepth(depthMeters).roundToDouble(),
    );
  }

  /// The id a new segment is saved under, fixed for the dialog's life so the
  /// max-duration hint and the save name the same segment.
  late final String _newId = _uuid.v4();

  /// What the max-duration hint works out for: the segment as the fields
  /// stand, while they can be read and it holds time at its depth (a level
  /// leg, or one split into travel and a hold). Null otherwise.
  MaxDurationRequest? _maxDurationRequest(UnitFormatter units) {
    final depth = readNumber(_depthController.text);
    final duration = readNumber(_durationController.text, integer: true);
    if (depth is! NumberValue || duration is! NumberValue) return null;
    // A hold at the surface is no part of the dive's gas.
    final targetMeters = _targetMeters(units);
    if (targetMeters <= 0) return null;
    final level = targetMeters == _startDepth;
    if (!level && !_splitAtConfiguredRate) return null;
    return (
      segment: _segmentFrom(units),
      isNew: widget.segment == null,
      route: _route,
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);

    widget.onSave(_segmentFrom(units), _route);
    Navigator.pop(context);
  }

  /// The segment the fields describe. validate() has passed when this saves,
  /// so a field reads as its number or, blank, as 0 (a surface target, or an
  /// instantaneous leg). An untouched field keeps the segment's exact value
  /// rather than the rounded one it shows (#5431).
  PlanSegment _segmentFrom(UnitFormatter units) {
    final selectedTank = widget.availableTanks.firstWhere(
      (t) => t.id == _selectedTankId,
    );
    final existing = widget.segment;
    return PlanSegment(
      id: existing?.id ?? _newId,
      targetDepth: _targetMeters(units),
      durationSeconds: _durationSeconds(),
      tankId: _selectedTankId,
      gasMix: selectedTank.gasMix,
      // Carried through rather than dropped: the old editor rebuilt the
      // segment from the fields alone and lost the CCR setpoint and the
      // dive-mode override on every edit round-trip.
      setpointBar: existing?.setpointBar,
      diveModeOverride: existing?.diveModeOverride,
      splitAtConfiguredRate: _splitAtConfiguredRate,
      order: existing?.order ?? 0,
    );
  }
}

class _DerivedPhaseLine extends StatelessWidget {
  const _DerivedPhaseLine({required this.summary});

  final String summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        summary,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
