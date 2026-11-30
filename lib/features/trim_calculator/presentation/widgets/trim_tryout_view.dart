import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_view.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_chip_layout.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_chip_pan_recognizer.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_fixes_list.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gauges.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_lead_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_test_item_form.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weights_list.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

export 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart'
    show TrimMoment;

/// The trim calculator's working area (issue #5028): the side view (drag a
/// chip to move it, tap it to change its side) and the behind view (drag a
/// weight across to change its side), then the results (gauges, moments,
/// what would level you) and the controls (sliders, a test item, the
/// Weights and gear list, Reset). A wide window sets the two views side by
/// side and the results and controls in two columns. Nothing in it is
/// saved.
class TrimTryoutView extends StatefulWidget {
  const TrimTryoutView({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
    this.caption,
    this.suggestedLeadKg,
  });

  final TrimTryoutController controller;

  /// From your gear: the lead the diver's history suggests for the rig,
  /// shown beside Your lead's total.
  final double? suggestedLeadKg;

  /// What the verdict is for, shown under the diver card's title.
  final String? caption;
  final List<TrimMoment> moments;
  final UnitFormatter units;

  static const armsKey = TrimTryoutSliders.armsKey;
  static const kneesKey = TrimTryoutSliders.kneesKey;
  static const timeKey = TrimTryoutSliders.timeKey;
  static const tankKey = TrimTryoutSliders.tankKey;

  /// From this width the behind view sits beside the side view.
  static const double sideBySideWidth = 600;

  /// From this width the results and the controls take a column each.
  static const double twoColumnWidth = 840;

  @override
  State<TrimTryoutView> createState() => _TrimTryoutViewState();
}

class _TrimTryoutViewState extends State<TrimTryoutView> {
  TrimFigureGeometry? _geometry;
  TrimChipLayout? _chips;
  String? _dragId;
  Offset? _downAt;
  Offset? _dragAt;

  /// The pointer was cancelled (the system took the gesture): the drag ends
  /// where it started, with no tap and no move.
  bool _cancelled = false;

  TrimTryoutController get _c => widget.controller;

  String? _chipAt(Offset p) {
    for (final chip
        in (_chips?.chips ?? const <TrimChipPlacement>[]).reversed) {
      if (chip.rect.inflate(4).contains(p)) return chip.elementId;
    }
    return null;
  }

  TrimElement? get _dragged => _dragId == null
      ? null
      : _c.scene.elements.where((x) => x.id == _dragId).firstOrNull;

  bool get _moving =>
      _dragAt != null &&
      _downAt != null &&
      (_dragAt! - _downAt!).distance >= kTouchSlop;

  /// The anchor of the spot a dragged chip would land on.
  Offset? _dragTargetAnchor() {
    final e = _dragged;
    final geometry = _geometry;
    if (e == null || geometry == null || !_moving || !_c.canMove(e)) {
      return null;
    }
    return geometry.anchorOf(geometry.nearestSpot(_dragAt!, _c.spotsFor(e)));
  }

  /// The dragged chip's outline, following the finger.
  Rect? _dragGhostRect() {
    final e = _dragged;
    if (!_moving || e == null || !_c.canMove(e)) return null;
    final chip = _chips?.chips.where((c) => c.elementId == _dragId).firstOrNull;
    return chip?.rect.shift(_dragAt! - _downAt!);
  }

  /// A finger lifted near where it landed taps the chip (its side cycles);
  /// further away, the chip drops on the nearest spot it may use.
  void _drop() {
    final id = _dragId;
    final at = _dragAt;
    final down = _downAt;
    final geometry = _geometry;
    final cancelled = _cancelled;
    _dragId = null;
    _dragAt = null;
    _downAt = null;
    _cancelled = false;
    setState(() {});
    if (cancelled) return;
    if (id == null || at == null || down == null || geometry == null) return;
    if ((at - down).distance < kTouchSlop) {
      _c.cycleSide(id);
      return;
    }
    final e = _c.scene.elements.where((x) => x.id == id).firstOrNull;
    if (e == null || !_c.canMove(e)) return;
    _c.move(id, geometry.nearestSpot(at, _c.spotsFor(e)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final l10n = context.l10n;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Inside a card's own padding.
            final inner = width - 2 * Spacing.s16;
            final found = _c.fixes(trimLeadStepKg(widget.units));
            final results = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _trimCard(context),
                if (found.isNotEmpty) ...[
                  const SizedBox(height: Spacing.s12),
                  TrimFixesList(fixes: found, units: widget.units),
                ],
              ],
            );
            final change = _changeCard(context);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TrimLeadCard(
                  controller: _c,
                  units: widget.units,
                  suggestedKg: widget.suggestedLeadKg,
                ),
                const SizedBox(height: Spacing.s12),
                TrimSectionCard(
                  icon: Icons.accessibility_new,
                  title: l10n.trim_section_diver,
                  help: [?widget.caption, l10n.trim_tryout_hint],
                  child: _figures(context, inner),
                ),
                const SizedBox(height: Spacing.s12),
                if (width >= TrimTryoutView.twoColumnWidth)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: results),
                      const SizedBox(width: Spacing.s12),
                      Expanded(child: change),
                    ],
                  )
                else ...[
                  results,
                  const SizedBox(height: Spacing.s12),
                  change,
                ],
                const SizedBox(height: Spacing.s12),
                TrimSectionCard(
                  icon: Icons.scale_outlined,
                  title: l10n.trim_weights_title,
                  child: TrimWeightsList(controller: _c, units: widget.units),
                ),
                const SizedBox(height: Spacing.s16),
              ],
            );
          },
        ),
      );
    },
  );

  /// The behind view's width beside the side view, and its widest when it
  /// stands alone on a phone.
  static const double _behindMinWidth = 180;
  static const double _behindMaxWidth = 260;

  Widget _figures(BuildContext context, double width) {
    final behind = TrimBehindView(controller: _c, units: widget.units);
    // The pose sliders sit right under the side view, so the diver moves in
    // sight as they are dragged, on a phone too.
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _sideView(context),
        const SizedBox(height: Spacing.s8),
        TrimGauge.pitch(result: _c.result),
        const SizedBox(height: Spacing.s8),
        TrimTryoutSliders(
          controller: _c,
          moments: widget.moments,
          units: widget.units,
          group: TrimSliderGroup.pose,
        ),
      ],
    );
    if (width >= TrimTryoutView.sideBySideWidth) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: side),
          const SizedBox(width: Spacing.s16),
          SizedBox(
            width: (width * 0.28).clamp(_behindMinWidth, _behindMaxWidth),
            child: behind,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        side,
        const SizedBox(height: Spacing.s12),
        Center(
          child: SizedBox(
            width: width < _behindMaxWidth ? width : _behindMaxWidth,
            child: behind,
          ),
        ),
      ],
    );
  }

  Widget _sideView(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      TrimChipPanRecognizer:
          GestureRecognizerFactoryWithHandlers<TrimChipPanRecognizer>(
            () => TrimChipPanRecognizer(
              onChip: (p) => _chipAt(p) != null,
              onPointerCancel: () => _cancelled = true,
            ),
            (r) => r
              // The chip is taken where the finger came down: the pan
              // reports only once the finger has moved off it.
              ..onDown = (d) {
                _dragId = _chipAt(d.localPosition);
                _downAt = d.localPosition;
                _dragAt = d.localPosition;
              }
              ..onUpdate = (d) {
                setState(() => _dragAt = d.localPosition);
              }
              ..onEnd = (_) {
                _drop();
              }
              ..onCancel = _drop,
          ),
    },
    child: TrimFigure(
      scene: _c.scene,
      pose: _c.pose,
      result: _c.result,
      units: widget.units,
      showAllChips: true,
      selectedElementId: _dragId,
      dragTarget: _dragTargetAnchor(),
      dragGhost: _dragGhostRect(),
      onLayout: (geometry, chips) {
        _geometry = geometry;
        _chips = chips;
      },
    ),
  );

  Widget _trimCard(BuildContext context) {
    final result = _c.result;
    return TrimSectionCard(
      icon: Icons.balance,
      title: context.l10n.trim_section_trim,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            trimVerdictLine(result, context.l10n),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: Spacing.s4),
          Text(
            context.l10n.trim_tryout_moments(
              _formatMoment(result.pitchKgM),
              _formatMoment(result.rollKgM),
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _changeCard(BuildContext context) => TrimSectionCard(
    icon: Icons.tune,
    title: context.l10n.trim_section_tryChange,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrimTryoutSliders(
          controller: _c,
          moments: widget.moments,
          units: widget.units,
          group: TrimSliderGroup.rig,
        ),
        const SizedBox(height: Spacing.s8),
        TrimTestItemForm(units: widget.units, onAdd: _c.addTestItem),
      ],
    ),
  );

  String _formatMoment(double kgM) =>
      widget.units.settings.weightUnit == WeightUnit.pounds
      ? '${formatFixedForDisplay(kgM * _lbFtPerKgM, 2)} lb·ft'
      : '${formatFixedForDisplay(kgM, 2)} kg·m';

  /// 1 kg m in pound-feet.
  static const _lbFtPerKgM = 2.20462262 * 3.2808399;
}
