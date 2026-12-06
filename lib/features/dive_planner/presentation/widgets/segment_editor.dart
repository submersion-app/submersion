import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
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

  /// Callback when segment is saved.
  final ValueChanged<PlanSegment> onSave;

  const SegmentEditor({
    super.key,
    this.segment,
    this.startDepth = 0,
    required this.availableTanks,
    this.tankLocked = false,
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
      text: formatDecimalForInput(segment?.targetDepth ?? widget.startDepth),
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

  /// A field's value for saving. Blank is 0 (a surface target, or an
  /// instantaneous leg), as before; unreadable text never gets here because
  /// [_save] validates first.
  double _savedValue(
    TextEditingController controller, {
    bool integer = false,
  }) => switch (readNumber(controller.text, integer: integer)) {
    NumberValue(:final value) => value,
    NumberBlank() => 0,
    NumberInvalid() => 0, // unreachable: validate() blocked the save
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
      content: SingleChildScrollView(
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

              // Target depth
              NumberField(
                controller: _depthController,
                decoration: InputDecoration(
                  labelText: context.l10n.divePlanner_segmentEditor_depth(
                    units.depthSymbol,
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),

              // Duration input
              NumberField(
                controller: _durationController,
                integer: true,
                decoration: InputDecoration(
                  labelText: context.l10n.divePlanner_segmentEditor_duration,
                ),
                onChanged: (_) => setState(() {}),
              ),
              // The longest duration within every gas limit (#5426).
              MaxDurationHint(
                request: _maxDurationRequest(units),
                currentMinutes: _summaryValue(
                  _durationController,
                  integer: true,
                ).toInt(),
                onApply: (minutes) => setState(() {
                  _durationController.text = '$minutes';
                }),
              ),

              // Only meaningful when this segment actually changes depth --
              // a level leg has no travel portion for a rate to govern.
              if (_targetMeters(units, _summaryValue(_depthController)) !=
                  widget.startDepth)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _splitAtConfiguredRate,
                  title: Text(
                    context.l10n.divePlanner_segmentEditor_splitAtRate,
                  ),
                  subtitle: Text(
                    context.l10n.divePlanner_segmentEditor_splitAtRateHint,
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
                        widget.availableTanks.first.gasMix.name,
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
                      items: widget.availableTanks.map((tank) {
                        return DropdownMenuItem(
                          value: tank.id,
                          child: Text(tank.name ?? tank.gasMix.name),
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
    final targetMeters = _targetMeters(units, _summaryValue(_depthController));
    final durationMinutes = _summaryValue(
      _durationController,
      integer: true,
    ).toInt();
    final startDisplay = units.formatDepth(widget.startDepth, decimals: 0);
    final targetDisplay = units.formatDepth(targetMeters, decimals: 0);

    if (targetMeters == widget.startDepth) {
      return l10n.divePlanner_segmentEditor_derivedLevel(targetDisplay);
    }

    // A rate needs a duration to divide by; without one the leg is an
    // instantaneous depth change and only its direction is known.
    final rateDisplay = durationMinutes > 0
        ? units.formatDepthRate(
            (targetMeters - widget.startDepth).abs() / durationMinutes,
            decimals: 1,
          )
        : null;

    if (targetMeters > widget.startDepth) {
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

  /// Convert controller values from meters to user's preferred units.
  void _convertControllersToUserUnits(UnitFormatter units) {
    // The seed is always readable; it came from formatDecimalForInput.
    final depthMeters = _summaryValue(_depthController);
    _depthController.text = formatDecimalForInput(
      units.convertDepth(depthMeters).roundToDouble(),
    );
  }

  /// The target depth in metres for [depthUserUnits] in the diver's unit.
  /// The start depth itself when the field holds it as the dialog shows it,
  /// rounded to a whole unit, so a leg left at its start depth stays level
  /// (100 ft is 30.48 m, which a whole foot reads back only approximately).
  double _targetMeters(UnitFormatter units, double depthUserUnits) =>
      depthUserUnits == units.convertDepth(widget.startDepth).roundToDouble()
      ? widget.startDepth
      : units.depthToMeters(depthUserUnits);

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
    if (depth.value <= 0) return null;
    final level = _targetMeters(units, depth.value) == widget.startDepth;
    if (!level && !_splitAtConfiguredRate) return null;
    return (
      segment: _segmentFrom(units, depth.value, duration.value.toInt()),
      isNew: widget.segment == null,
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);

    // Parse values in user's units and convert to meters for storage
    final depthUserUnits = _savedValue(_depthController);
    final durationMinutes = _savedValue(
      _durationController,
      integer: true,
    ).toInt();

    widget.onSave(_segmentFrom(units, depthUserUnits, durationMinutes));
    Navigator.pop(context);
  }

  /// The segment the fields describe, with [depthUserUnits] in the diver's
  /// depth unit.
  PlanSegment _segmentFrom(
    UnitFormatter units,
    double depthUserUnits,
    int durationMinutes,
  ) {
    final selectedTank = widget.availableTanks.firstWhere(
      (t) => t.id == _selectedTankId,
    );
    final existing = widget.segment;
    return PlanSegment(
      id: existing?.id ?? _newId,
      targetDepth: _targetMeters(units, depthUserUnits),
      durationSeconds: durationMinutes * 60,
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
