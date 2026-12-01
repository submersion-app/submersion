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
/// - From [mediumFrom]: the two divers pinned under the bar, the sliders
///   and the sections scrolling under them.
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

  /// The share of the height the pinned divers take at most, mid width.
  static const double pinnedShare = 0.4;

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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TrimWorkbenchBar(
        startSwitch: widget.startSwitch,
        header: widget.header,
        controller: widget.controller,
        units: widget.units,
        resetKey: TrimWorkbench.resetKey,
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            _wide = width >= TrimWorkbench.wideFrom;
            if (_wide) return _wideLayout(context);
            if (width >= TrimWorkbench.mediumFrom) {
              return _mediumLayout(context, constraints.maxHeight);
            }
            return _phoneLayout(context);
          },
        ),
      ),
    ],
  );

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

  Widget _mediumLayout(BuildContext context, double height) {
    final c = widget.controller;
    final pinned = height * TrimWorkbench.pinnedShare;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s8,
              Spacing.s16,
              0,
            ),
            child: ConstrainedBox(
              key: TrimWorkbench.stageKey,
              constraints: BoxConstraints(maxHeight: pinned - Spacing.s8),
              // A long column of rear labels scrolls inside its share.
              child: SingleChildScrollView(
                child: TrimStage(
                  controller: c,
                  moments: widget.moments,
                  units: widget.units,
                  showSliders: false,
                  maxTileHeight: (pinned - _tileChrome).clamp(
                    _leastDiver,
                    double.infinity,
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (c == null)
                  _waiting()
                else ...[
                  TrimStageSliders(
                    controller: c,
                    moments: widget.moments,
                    units: widget.units,
                  ),
                  ?_caption(context),
                  const Divider(height: Spacing.s32),
                ],
                ..._mediumSections(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// From 640, Weights and Gear side by side under the rig.
  List<Widget> _mediumSections(BuildContext context) {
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

  Widget _phoneLayout(BuildContext context) {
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
          if (c == null)
            _waiting()
          else ...[
            KeyedSubtree(
              key: TrimWorkbench.stageKey,
              child: TrimStage(
                controller: c,
                moments: widget.moments,
                units: widget.units,
                stacked: true,
              ),
            ),
            ?_caption(context),
            const Divider(height: Spacing.s32),
          ],
          ..._sections(context),
        ],
      ),
    );
  }

  /// What a tile carries besides its diver: caption, gauge and padding.
  static const double _tileChrome = 130;

  /// The least a pinned diver is drawn, however short the window.
  static const double _leastDiver = 100;

  /// From this width Weights and Gear sit side by side, mid width.
  static const double _sideBySideFrom = 640;
}
