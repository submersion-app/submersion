import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/switch_depth_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The lowest and highest setpoint a stage takes, in bar: the diver's CCR
/// ppO2 limits (issue #2368).
const double ccrAscentStageSetpointMin = 0.5;
const double ccrAscentStageSetpointMax = 1.6;

/// The shallowest and deepest stage depth, in meters. A stage at the surface
/// would never apply; 100 m is as deep as a switch depth goes.
const double ccrAscentStageDepthMin = 1.0;
const double ccrAscentStageDepthMax = 100.0;

/// [stages] as one line of text, deepest first: "1.4 bar from 21 m, 1.5 bar
/// from 6 m", or [AppLocalizations.ccrAscentStages_none] for none.
String formatAscentStages(
  AppLocalizations l10n,
  UnitFormatter units,
  List<SetpointStage> stages,
) {
  final sorted = SetpointStage.normalize(stages);
  if (sorted.isEmpty) return l10n.ccrAscentStages_none;
  return [
    for (final stage in sorted)
      l10n.ccrAscentStages_item(
        formatFixedForDisplay(stage.setpointBar, 1),
        formatSwitchDepth(units, stage.depthMeters),
      ),
  ].join(', ');
}

/// Edits a list of CCR ascent setpoint stages (issue #5923): each row is a
/// setpoint and the depth it applies from, with a button to remove it, and
/// "Add switch" adds a row.
///
/// Rows keep their place while the diver types, so a row never jumps away
/// from the box being edited; they are sorted deepest first once focus
/// leaves the editor, and whenever [stages] changes from outside.
///
/// Depths are meters in and out, shown in the diver's depth unit.
class CcrAscentStagesEditor extends StatefulWidget {
  const CcrAscentStagesEditor({
    super.key,
    required this.stages,
    required this.units,
    required this.onChanged,
  });

  final List<SetpointStage> stages;
  final UnitFormatter units;

  /// The stages in the order the rows show them.
  final ValueChanged<List<SetpointStage>> onChanged;

  /// The row "Add switch" appends after [stages]: 6 m at 1.4 bar for the
  /// first, then 3 m shallower than the shallowest and 0.1 bar richer, held
  /// to the depth and setpoint limits. When that depth is taken it goes 3 m
  /// deeper than the deepest and 0.1 bar leaner instead, and failing that to
  /// the first free whole depth, so it never replaces a row.
  static SetpointStage nextStage(List<SetpointStage> stages) {
    if (stages.isEmpty) {
      return const SetpointStage(depthMeters: 6, setpointBar: 1.4);
    }
    final taken = {for (final stage in stages) stage.depthMeters};
    final shallowest = stages.reduce(
      (a, b) => a.depthMeters <= b.depthMeters ? a : b,
    );
    final shallower = math.max(
      shallowest.depthMeters - 3,
      math.min(3.0, shallowest.depthMeters),
    );
    if (!taken.contains(shallower)) {
      return SetpointStage(
        depthMeters: shallower,
        setpointBar: _onGrid(shallowest.setpointBar + 0.1),
      );
    }
    final deepest = stages.reduce(
      (a, b) => a.depthMeters >= b.depthMeters ? a : b,
    );
    final deeper = deepest.depthMeters + 3;
    if (deeper <= ccrAscentStageDepthMax) {
      return SetpointStage(
        depthMeters: deeper,
        setpointBar: _onGrid(deepest.setpointBar - 0.1),
      );
    }
    for (
      var depth = ccrAscentStageDepthMin;
      depth <= ccrAscentStageDepthMax;
      depth++
    ) {
      if (!taken.contains(depth)) {
        return SetpointStage(
          depthMeters: depth,
          setpointBar: shallowest.setpointBar,
        );
      }
    }
    return shallowest;
  }

  static double _onGrid(double setpoint) => ((setpoint * 10).round() / 10)
      .clamp(ccrAscentStageSetpointMin, ccrAscentStageSetpointMax)
      .toDouble();

  @override
  State<CcrAscentStagesEditor> createState() => CcrAscentStagesEditorState();
}

/// Public so a form that saves without moving focus can reach [commit]
/// through a `GlobalKey<CcrAscentStagesEditorState>`.
class CcrAscentStagesEditorState extends State<CcrAscentStagesEditor> {
  /// Each row's stage and a key that follows it when the rows are sorted.
  late List<(int, SetpointStage)> _rows;
  var _nextKey = 0;

  /// Each row's two boxes, by row key, so [commit] can reach them.
  final _fields = <int, List<GlobalKey<PlanNumberFieldState>>>{};

  List<GlobalKey<PlanNumberFieldState>> _fieldsFor(int key) =>
      _fields.putIfAbsent(key, () => [GlobalKey(), GlobalKey()]);

  /// Commits every box, as leaving it would: on a touch screen tapping a
  /// Save button does not take focus from the box, so a value typed past a
  /// limit would otherwise never be clamped and reported. A box that changes
  /// reports through [CcrAscentStagesEditor.onChanged] before this returns.
  void commit() {
    for (final (key, _) in [..._rows]) {
      for (final field in _fields[key] ?? const []) {
        field.currentState?.commit();
      }
    }
  }

  /// Below this width a row stacks its two fields, so neither label is cut.
  static const double _sideBySideMinWidth = 480;

  @override
  void initState() {
    super.initState();
    _rows = _sortedRows(widget.stages);
  }

  @override
  void didUpdateWidget(CcrAscentStagesEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Our own report comes back unchanged; anything else replaces the rows.
    if (!_sameStages(widget.stages, _stages)) {
      _rows = _sortedRows(widget.stages);
    }
  }

  List<SetpointStage> get _stages => [for (final (_, stage) in _rows) stage];

  static bool _sameStages(List<SetpointStage> a, List<SetpointStage> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<(int, SetpointStage)> _sortedRows(List<SetpointStage> stages) =>
      _deepestFirst([for (final stage in stages) (_nextKey++, stage)]);

  /// [rows] deepest first; rows at one depth keep their order, so the one
  /// the engine uses (the later) stays the later.
  static List<(int, SetpointStage)> _deepestFirst(
    List<(int, SetpointStage)> rows,
  ) {
    final indexed = [...rows.indexed]
      ..sort((a, b) {
        final byDepth = b.$2.$2.depthMillimeters.compareTo(
          a.$2.$2.depthMillimeters,
        );
        return byDepth != 0 ? byDepth : a.$1.compareTo(b.$1);
      });
    return [for (final (_, row) in indexed) row];
  }

  /// Whether a later row has row [index]'s depth, so the engine uses that
  /// one instead.
  bool _shadowed(int index) {
    final depth = _rows[index].$2.depthMillimeters;
    return _rows.skip(index + 1).any((row) => row.$2.depthMillimeters == depth);
  }

  void _report() => widget.onChanged(_stages);

  void _sortWhenDone(bool hasFocus) {
    if (hasFocus) return;
    final sorted = _deepestFirst(_rows);
    if (_sameStages([for (final (_, s) in sorted) s], _stages)) return;
    setState(() => _rows = sorted);
    _report();
  }

  void _replace(int key, SetpointStage stage) {
    setState(() {
      _rows = [for (final row in _rows) row.$1 == key ? (key, stage) : row];
    });
    _report();
  }

  void _remove(int key) {
    _fields.remove(key);
    setState(() => _rows = [..._rows.where((row) => row.$1 != key)]);
    _report();
  }

  void _add() {
    setState(() {
      _rows = [
        ..._rows,
        (_nextKey++, CcrAscentStagesEditor.nextStage(_stages)),
      ];
    });
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = widget.units;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _sortWhenDone,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sideBySide = constraints.maxWidth >= _sideBySideMinWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, (key, stage)) in _rows.indexed) ...[
                if (i > 0 && !sideBySide) const Divider(height: Spacing.s16),
                _StageRow(
                  key: ValueKey(key),
                  stage: stage,
                  units: units,
                  sideBySide: sideBySide,
                  shadowed: _shadowed(i),
                  fieldKeys: _fieldsFor(key),
                  onChanged: (s) => _replace(key, s),
                  onRemove: () => _remove(key),
                ),
              ],
              TextButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: Text(l10n.ccrAscentStages_add),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StageRow extends StatelessWidget {
  const _StageRow({
    super.key,
    required this.stage,
    required this.units,
    required this.sideBySide,
    required this.shadowed,
    required this.fieldKeys,
    required this.onChanged,
    required this.onRemove,
  });

  final SetpointStage stage;
  final UnitFormatter units;
  final bool sideBySide;

  /// A later row has this depth and is used in its place.
  final bool shadowed;

  /// The setpoint box's key, then the depth box's.
  final List<GlobalKey<PlanNumberFieldState>> fieldKeys;
  final ValueChanged<SetpointStage> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final setpoint = PlanNumberField(
      key: fieldKeys[0],
      label: l10n.ccrAscentStages_setpoint,
      value: stage.setpointBar,
      hintValue: stage.setpointBar,
      suffixText: 'bar',
      decimals: 1,
      min: ccrAscentStageSetpointMin,
      max: ccrAscentStageSetpointMax,
      allowEmpty: false,
      // The plan never runs a setpoint finer than the box shows.
      snap: CcrAscentStagesEditor._onGrid,
      onChanged: (v) {
        if (v != null) onChanged(stage.copyWith(setpointBar: v));
      },
    );
    final depth = PlanNumberField(
      key: fieldKeys[1],
      label: l10n.ccrAscentStages_depth,
      value: units.convertDepth(stage.depthMeters),
      hintValue: units.convertDepth(stage.depthMeters),
      suffixText: units.depthSymbol,
      decimals: 1,
      min: units.convertDepth(ccrAscentStageDepthMin),
      max: units.convertDepth(ccrAscentStageDepthMax),
      allowEmpty: false,
      onChanged: (v) {
        if (v != null) {
          onChanged(stage.copyWith(depthMeters: units.depthToMeters(v)));
        }
      },
    );
    final remove = IconButton(
      tooltip: l10n.ccrAscentStages_remove,
      icon: const Icon(Icons.remove_circle_outline),
      onPressed: onRemove,
    );

    final fields = sideBySide
        ? Row(
            children: [
              Expanded(child: setpoint),
              const SizedBox(width: Spacing.s16),
              Expanded(child: depth),
              remove,
            ],
          )
        : Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [setpoint, depth],
                ),
              ),
              remove,
            ],
          );
    if (!shadowed) return fields;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        fields,
        _ShadowedNote(text: l10n.ccrAscentStages_duplicateDepth),
      ],
    );
  }
}

/// Says a row is not used because a later one has its depth.
class _ShadowedNote extends StatelessWidget {
  const _ShadowedNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s4),
      child: Row(
        children: [
          Icon(Icons.warning_amber, size: 16, color: color),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
