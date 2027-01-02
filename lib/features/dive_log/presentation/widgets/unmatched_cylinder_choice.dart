import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/data/services/unmatched_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The cylinders a merge found no match for on the primary dive, each ticked
/// to be added or not (issue #6410). Shows nothing when there are none.
///
/// A backup computer's start unticked unless they hold something recorded;
/// every other starts ticked, as a merge without this choice adds it.
class UnmatchedCylinderChoice extends StatefulWidget {
  const UnmatchedCylinderChoice({
    super.key,
    required this.plan,
    required this.load,
    required this.ticks,
    required this.onTicked,
    required this.onChanged,
  });

  final DiveConsolidationPlan plan;
  final Future<List<UnmatchedCylinder>> Function(DiveConsolidationPlan plan)
  load;

  /// The cylinders the diver ticked or unticked, by id. The parent keeps
  /// them, so they outlive this list and whatever it loads; every other
  /// cylinder shows its default.
  final Map<String, bool> ticks;

  /// Told [ticks] with the diver's latest one.
  final ValueChanged<Map<String, bool>> onTicked;

  /// Told the cylinders to leave out, or null while they are not known, when
  /// the merge follows each computer's own setting.
  final ValueChanged<Set<String>?> onChanged;

  @override
  State<UnmatchedCylinderChoice> createState() =>
      _UnmatchedCylinderChoiceState();
}

class _UnmatchedCylinderChoiceState extends State<UnmatchedCylinderChoice> {
  List<UnmatchedCylinder> _cylinders = const [];

  static bool _isAdded(UnmatchedCylinder c, Map<String, bool> ticks) =>
      ticks[c.tankId] ?? !c.leftOutByDefault;

  Set<String> _leftOut(Map<String, bool> ticks) => {
    for (final c in _cylinders)
      if (!_isAdded(c, ticks)) c.tankId,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(UnmatchedCylinderChoice old) {
    super.didUpdateWidget(old);
    if (!_matchesSame(old.plan, widget.plan)) _load();
  }

  /// Whether [a] and [b] match the same cylinders, so the list still stands.
  /// Another primary does not; another alignment only moves the recordings in
  /// time.
  static bool _matchesSame(DiveConsolidationPlan a, DiveConsolidationPlan b) =>
      identical(a, b) ||
      (a.primary.id == b.primary.id &&
          const SetEquality<String>().equals(
            {for (final d in a.secondaries) d.id},
            {for (final d in b.secondaries) d.id},
          ) &&
          const SetEquality<String>().equals(a.duplicateIds, b.duplicateIds) &&
          const MapEquality<String, String>().equals(
            a.tankMerges,
            b.tankMerges,
          ));

  Future<void> _load() async {
    final plan = widget.plan;
    _cylinders = const [];
    widget.onChanged(null);
    final List<UnmatchedCylinder> cylinders;
    try {
      cylinders = await widget.load(plan);
    } catch (_) {
      // The merge still runs, by each computer's setting.
      return;
    }
    if (!mounted || !_matchesSame(plan, widget.plan)) return;
    setState(() => _cylinders = cylinders);
    widget.onChanged(_leftOut(widget.ticks));
  }

  void _set(String tankId, bool add) {
    final ticks = {...widget.ticks, tankId: add};
    widget.onTicked(ticks);
    widget.onChanged(_leftOut(ticks));
  }

  @override
  Widget build(BuildContext context) {
    if (_cylinders.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final tanks = {
      for (final dive in widget.plan.secondaries)
        for (final tank in dive.tanks) tank.id: (tank, dive),
    };
    String title(DiveTank tank, Dive dive) => [
      tank.role.localizedName(l10n),
      tank.gasMix.name,
      if (dive.diveComputerModel case final model? when model.isNotEmpty) model,
    ].join(' \u00b7 ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: Spacing.s16),
        Text(
          l10n.diveLog_consolidate_unmatchedTitle,
          style: theme.textTheme.labelMedium?.copyWith(color: muted),
        ),
        const SizedBox(height: Spacing.s4),
        Text(
          l10n.diveLog_consolidate_unmatchedHint,
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        for (final c in _cylinders)
          if (tanks[c.tankId] case (final tank, final dive))
            CheckboxListTile(
              key: ValueKey('unmatched_${c.tankId}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(title(tank, dive), style: theme.textTheme.bodyMedium),
              subtitle: switch (c.hold) {
                null => null,
                CylinderHold.readings => Text(
                  l10n.diveLog_consolidate_unmatchedReadings,
                ),
                CylinderHold.diver => Text(
                  l10n.diveLog_consolidate_unmatchedEdited,
                ),
              },
              value: _isAdded(c, widget.ticks),
              onChanged: (add) => _set(c.tankId, add ?? false),
            ),
      ],
    );
  }
}
