import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_dive_start.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_start.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where the Trim Calculator's rig comes from (issue #5028).
enum TrimStart {
  /// The rig shared with the Weight Calculator, for planning.
  gear,

  /// A logged dive's rig, to see how the diver trimmed.
  dive,
}

/// The Trim Calculator, a Planning tool (issue #5028): one page with two
/// starts. From your gear plans a rig shared with the Weight Calculator;
/// From a dive shows a logged dive's. It opens on From your gear, or on
/// From a dive with [diveId], as the dive page's Check trim links it. Each
/// start keeps its own edits while the page is open; nothing is saved.
class TrimCalculatorPage extends StatefulWidget {
  const TrimCalculatorPage({super.key, this.diveId, this.embedded = false});

  final String? diveId;

  /// Renders without its own Scaffold and AppBar, for the Planning detail
  /// pane. See [PlanningToolPane].
  final bool embedded;

  static const startKey = ValueKey('trim-calculator-start');
  static const changeDiveKey = TrimDiveStart.changeDiveKey;
  static const resetKey = TrimDiveStart.resetKey;
  static const double maxContentWidth = kTrimCalculatorMaxContentWidth;

  @override
  State<TrimCalculatorPage> createState() => _TrimCalculatorPageState();
}

class _TrimCalculatorPageState extends State<TrimCalculatorPage> {
  late TrimStart _start = widget.diveId == null
      ? TrimStart.gear
      : TrimStart.dive;

  /// The starts shown so far: each is built the first time it is chosen,
  /// then kept, so switching back finds its edits.
  late final Set<TrimStart> _built = {_start};

  @override
  void didUpdateWidget(TrimCalculatorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A link to a dive opens From a dive; the bare route opens From your
    // gear, as the page always opens without one.
    if (widget.diveId != oldWidget.diveId) {
      _choose(widget.diveId == null ? TrimStart.gear : TrimStart.dive);
    }
  }

  void _choose(TrimStart start) => setState(() {
    _start = start;
    _built.add(start);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = l10n.planning_card_trimCalculator_title;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s16,
            0,
          ),
          child: Center(
            child: SegmentedButton<TrimStart>(
              key: TrimCalculatorPage.startKey,
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: TrimStart.gear,
                  icon: const Icon(Icons.backpack_outlined),
                  label: Text(l10n.trim_start_gear),
                ),
                ButtonSegment(
                  value: TrimStart.dive,
                  icon: const Icon(Icons.scuba_diving),
                  label: Text(l10n.trim_start_dive),
                ),
              ],
              selected: {_start},
              onSelectionChanged: (s) => _choose(s.single),
            ),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              for (final start in TrimStart.values)
                if (_built.contains(start))
                  // Kept alive while hidden, so its edits stay; out of
                  // sight, it takes no keyboard focus either.
                  Offstage(
                    offstage: start != _start,
                    child: TickerMode(
                      enabled: start == _start,
                      child: ExcludeFocus(
                        excluding: start != _start,
                        child: switch (start) {
                          TrimStart.gear => const TrimGearStart(),
                          TrimStart.dive => TrimDiveStart(
                            diveId: widget.diveId,
                          ),
                        },
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
    if (widget.embedded) {
      return PlanningToolPane(title: title, child: content);
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: content,
    );
  }
}
