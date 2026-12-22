import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_section.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_stage.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weights_section.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_workbench_bar.dart';

export 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart'
    show TrimMoment;

/// The Trim Calculator's page under its app bar (issue #5249): a pinned
/// bar, the stage (the two divers and their sliders) and what the diver
/// carries (the rig, weights and gear), with no widest width.
///
/// - From [wideFrom]: the stage, with the sections in a panel beside it
///   that scrolls on its own, so a weight is typed with the diver in
///   sight.
/// - From [mediumFrom]: one scroll, the two divers side by side at their
///   full size, then the sections. Nothing scrolls inside the divers, so
///   nothing in them is cut off (issue #5249).
/// - Narrower (a phone): one scroll, the side view, Arms and Knees, the
///   rear view, then the sections.
///
/// With no [controller] yet (loading, no cylinder, a dive that cannot be
/// weighed), [placeholder] stands where the stage would, and the bar and
/// the rig still work. Nothing here is saved.
class TrimWorkbench extends StatefulWidget {
  const TrimWorkbench({
    super.key,
    required this.startSwitch,
    required this.units,
    this.controller,
    this.moments = const [],
    this.suggestedLeadKg,
    this.header,
    this.rig,
    this.placeholder,
    this.caption,
  });

  /// The page's From your gear | From a dive control.
  final Widget startSwitch;
  final UnitFormatter units;
  final TrimTryoutController? controller;
  final List<TrimMoment> moments;

  /// From your gear: the weight the diver's history suggests.
  final double? suggestedLeadKg;

  /// From a dive: which dive it is, and Change dive.
  final Widget? header;

  /// From your gear: the rig's editor, first in the panel.
  final Widget? rig;

  /// What stands in the stage's place while there is no scene.
  final Widget? placeholder;

  /// What the verdict is for, under the stage.
  final String? caption;

  static const double wideFrom = 1100;
  static const double mediumFrom = 600;
  static const double panelWidth = 360;

  static const panelKey = ValueKey('trim-workbench-panel');
  static const stageKey = ValueKey('trim-workbench-stage');
  static const resetKey = ValueKey('trim-calculator-reset');

  @override
  State<TrimWorkbench> createState() => _TrimWorkbenchState();
}

class _TrimWorkbenchState extends State<TrimWorkbench> {
  final _panelKey = GlobalKey();
  String? _shownSelection;

  /// Whether the layout now is the wide one, where a pick scrolls the
  /// panel to its row.
  bool _wide = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onController);
  }

  @override
  void didUpdateWidget(TrimWorkbench oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onController);
      widget.controller?.addListener(_onController);
      _shownSelection = null;
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onController);
    super.dispose();
  }

  /// A piece picked on a diver is brought into sight in the wide panel,
  /// unless its row is already in view. A row picked in the panel stays
  /// where it is, under the pointer.
  void _onController() {
    final c = widget.controller;
    final id = c?.selectedId;
    if (id == _shownSelection) return;
    _shownSelection = id;
    if (id == null || !_wide || c == null || !c.selectedOnStage) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final panel = _panelKey.currentContext;
      if (panel == null) return;
      final row =
          _find(panel as Element, TrimWeightsSection.rowKey(id)) ??
          _find(panel, TrimGearSection.rowKey(id));
      if (row == null) return;
      final rowBox = row.renderObject as RenderBox?;
      final viewport = panel.findRenderObject() as RenderBox?;
      if (rowBox != null && viewport != null) {
        final top = rowBox.localToGlobal(Offset.zero, ancestor: viewport).dy;
        if (top >= 0 && top + rowBox.size.height <= viewport.size.height) {
          return;
        }
      }
      Scrollable.ensureVisible(
        row,
        alignment: 0.5,
        duration: const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
      );
    });
  }

  static Element? _find(Element root, Key key) {
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget.key == key) {
        found = e;
        return;
      }
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final bar = TrimWorkbenchBar(
      startSwitch: widget.startSwitch,
      header: widget.header,
      controller: widget.controller,
      units: widget.units,
      resetKey: TrimWorkbench.resetKey,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final phone = width < TrimWorkbench.mediumFrom;
        // At large text on a phone a pinned bar would take most of the
        // screen: it scrolls away with the page instead.
        if (phone &&
            MediaQuery.textScalerOf(context).scale(1) >=
                _scrollingBarFromScale) {
          return _scrollingLayout(context, sideBySide: false, leading: bar);
        }
        _wide = width >= TrimWorkbench.wideFrom;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            Expanded(
              child: _wide
                  ? _wideLayout(context)
                  : _scrollingLayout(context, sideBySide: !phone),
            ),
          ],
        );
      },
    );
  }

  /// The text size from which a phone's bar scrolls with the page.
  static const double _scrollingBarFromScale = 1.5;

  /// The sections under their rule, in order: the rig, weights, gear.
  List<Widget> _sections(BuildContext context) {
    final c = widget.controller;
    final parts = [
      ?widget.rig,
      if (c != null) ...[
        TrimWeightsSection(
          controller: c,
          units: widget.units,
          suggestedKg: widget.suggestedLeadKg,
        ),
        TrimGearSection(controller: c, units: widget.units),
      ],
    ];
    return [
      for (final (i, part) in parts.indexed) ...[
        if (i > 0) const Divider(height: Spacing.s32),
        part,
      ],
    ];
  }

  Widget? _caption(BuildContext context) {
    final text = widget.caption;
    if (text == null) return null;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s12,
        Spacing.s4,
        Spacing.s12,
        0,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _waiting() => Padding(
    padding: const EdgeInsets.all(Spacing.s24),
    child: Center(child: widget.placeholder),
  );

  Widget _wideLayout(BuildContext context) {
    final c = widget.controller;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: c == null
              ? _waiting()
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(Spacing.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KeyedSubtree(
                        key: TrimWorkbench.stageKey,
                        child: TrimStage(
                          controller: c,
                          moments: widget.moments,
                          units: widget.units,
                        ),
                      ),
                      ?_caption(context),
                    ],
                  ),
                ),
        ),
        const VerticalDivider(width: 1),
        SizedBox(
          key: TrimWorkbench.panelKey,
          width: TrimWorkbench.panelWidth,
          child: SingleChildScrollView(
            key: _panelKey,
            padding: const EdgeInsets.all(Spacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: _sections(context),
            ),
          ),
        ),
      ],
    );
  }

  /// Narrower than [TrimWorkbench.wideFrom]: one scroll, the divers at
  /// their full size with their gauges and sliders, then the sections.
  /// With [sideBySide] the two divers stand side by side and Weights and
  /// Gear share a row from [_sideBySideFrom]; without (a phone) the divers
  /// are stacked, the side view's sliders right under it.
  Widget _scrollingLayout(
    BuildContext context, {
    required bool sideBySide,
    Widget? leading,
  }) {
    final c = widget.controller;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        // Clear of the keyboard while a weight is typed.
        MediaQuery.viewInsetsOf(context).bottom + Spacing.s16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ?leading,
          if (c == null)
            _waiting()
          else ...[
            KeyedSubtree(
              key: TrimWorkbench.stageKey,
              child: TrimStage(
                controller: c,
                moments: widget.moments,
                units: widget.units,
                stacked: !sideBySide,
              ),
            ),
            ?_caption(context),
            const Divider(height: Spacing.s32),
          ],
          if (sideBySide)
            ..._pairedSections(context)
          else
            ..._sections(context),
        ],
      ),
    );
  }

  /// The rig, then Weights and Gear side by side once there is room.
  List<Widget> _pairedSections(BuildContext context) {
    final c = widget.controller;
    if (c == null) return [?widget.rig];
    return [
      if (widget.rig case final rig?) ...[
        rig,
        const Divider(height: Spacing.s32),
      ],
      LayoutBuilder(
        builder: (context, constraints) {
          final weights = TrimWeightsSection(
            controller: c,
            units: widget.units,
            suggestedKg: widget.suggestedLeadKg,
          );
          final gear = TrimGearSection(controller: c, units: widget.units);
          if (constraints.maxWidth < _sideBySideFrom) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                weights,
                const Divider(height: Spacing.s32),
                gear,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: weights),
              const SizedBox(width: Spacing.s24),
              Expanded(child: gear),
            ],
          );
        },
      ),
    ];
  }

  /// From this width Weights and Gear sit side by side, mid width.
  static const double _sideBySideFrom = 640;
}
