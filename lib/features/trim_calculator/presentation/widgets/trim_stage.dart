import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_view.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_chip_layout.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_chip_pan_recognizer.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gauges.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Trim Calculator's stage (issue #5249): the diver from the side and
/// from behind on one surface, each with its caption and its own gauge,
/// then the sliders and the try-out line.
///
/// Drag a chip on the side view to another pocket, or a mark on the rear
/// view across the spine. A tap picks the piece ([TrimTryoutController
/// .select]), which the panel's row and both divers then show; a tap on
/// empty stage clears the pick. Nothing here is saved.
class TrimStage extends StatefulWidget {
  const TrimStage({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
    this.stacked = false,
    this.maxTileHeight = 520,
  });

  final TrimTryoutController controller;
  final List<TrimMoment> moments;
  final UnitFormatter units;

  /// A phone's order: the side view, Arms and Knees, the rear view, then
  /// Cylinder height and Time, so the diver posed is the one in sight.
  final bool stacked;

  /// The tallest a diver is drawn.
  final double maxTileHeight;

  /// The side and rear divers' own drawings.
  static const sideTileKey = ValueKey('trim-stage-side');
  static const rearTileKey = ValueKey('trim-stage-rear');
  static const pitchGaugeKey = ValueKey('trim-stage-pitch');
  static const rollGaugeKey = ValueKey('trim-stage-roll');

  /// The least a tile stands, however narrow.
  static const double minTileHeight = 240;

  /// The side view takes three parts of the width to the rear view's two.
  static const int sideFlex = 3;
  static const int rearFlex = 2;

  @override
  State<TrimStage> createState() => _TrimStageState();
}

class _TrimStageState extends State<TrimStage> {
  TrimFigureGeometry? _geometry;
  TrimChipLayout? _chips;
  String? _dragId;
  Offset? _downAt;
  Offset? _dragAt;

  /// The pointer was cancelled (the system took the gesture): the drag ends
  /// where it started, with no pick and no move.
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

  /// A finger lifted near where it landed picks the chip; further away,
  /// the chip drops on the nearest spot it may use.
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
      _c.select(id, fromStage: true);
      return;
    }
    final e = _c.scene.elements.where((x) => x.id == id).firstOrNull;
    if (e == null || !_c.canMove(e)) return;
    _c.move(id, geometry.nearestSpot(at, _c.spotsFor(e)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) => _stage(context),
  );

  Widget _stage(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sideCaption = _Caption(l10n.trim_stage_side);
    final rearCaption = _Caption(l10n.trim_behind_title);
    final sideDiver = KeyedSubtree(
      key: TrimStage.sideTileKey,
      child: _sideView(),
    );
    final rearDiver = KeyedSubtree(
      key: TrimStage.rearTileKey,
      child: TrimBehindView(
        controller: _c,
        units: widget.units,
        maxHeight: widget.maxTileHeight,
        selectedElementId: _c.selectedId,
        onSelect: (id) => _c.select(id, fromStage: true),
      ),
    );
    final pitch = TrimGauge.pitch(
      key: TrimStage.pitchGaugeKey,
      result: _c.result,
      units: widget.units,
    );
    final roll = TrimGauge.roll(
      key: TrimStage.rollGaugeKey,
      result: _c.result,
      units: widget.units,
    );
    Widget tile(Widget caption, Widget diver, Widget gauge) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        caption,
        const SizedBox(height: Spacing.s4),
        diver,
        const SizedBox(height: Spacing.s8),
        gauge,
      ],
    );
    final sideTile = tile(sideCaption, sideDiver, pitch);
    final rearTile = tile(rearCaption, rearDiver, roll);
    Widget surface(Widget child) => GestureDetector(
      // A tap that lands on no chip or mark clears the pick.
      behavior: HitTestBehavior.translucent,
      onTap: () => _c.select(null),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(Radii.r12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s12),
          child: child,
        ),
      ),
    );
    TrimTryoutSliders sliders(TrimSliderGroup group) => TrimTryoutSliders(
      controller: _c,
      moments: widget.moments,
      units: widget.units,
      group: group,
    );

    if (widget.stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          surface(sideTile),
          const SizedBox(height: Spacing.s8),
          sliders(TrimSliderGroup.pose),
          const SizedBox(height: Spacing.s12),
          surface(rearTile),
          const SizedBox(height: Spacing.s8),
          sliders(TrimSliderGroup.tank),
          sliders(TrimSliderGroup.time),
          const SizedBox(height: Spacing.s4),
          const TrimTryoutLine(),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // A table, so the captions, the divers and the gauges each stand
        // in one row across both views: the two gauges are always level,
        // however tall each diver is drawn.
        surface(
          Table(
            columnWidths: const {
              0: FlexColumnWidth(TrimStage.sideFlex + 0.0),
              1: FixedColumnWidth(Spacing.s16),
              2: FlexColumnWidth(TrimStage.rearFlex + 0.0),
            },
            children: [
              _row(sideCaption, rearCaption, gap: Spacing.s4),
              _row(sideDiver, rearDiver, gap: Spacing.s8),
              _row(pitch, roll),
            ],
          ),
        ),
        const SizedBox(height: Spacing.s8),
        TrimStageSliders(
          controller: _c,
          moments: widget.moments,
          units: widget.units,
        ),
      ],
    );
  }

  /// One row of the stage's table: [side] and [rear], with [gap] under.
  static TableRow _row(Widget side, Widget rear, {double gap = 0}) {
    Widget cell(Widget child) => Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: child,
    );
    return TableRow(
      children: [cell(side), const SizedBox.shrink(), cell(rear)],
    );
  }

  Widget _sideView() => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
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
      maxFigureHeight: widget.maxTileHeight,
      selectedElementId: _dragId ?? _c.selectedId,
      dragTarget: _dragTargetAnchor(),
      dragGhost: _dragGhostRect(),
      onLayout: (geometry, chips) {
        _geometry = geometry;
        _chips = chips;
      },
    ),
  );
}

/// A view's caption on the stage.
class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The stage's sliders (issue #5249): Arms and Knees under the side view,
/// Cylinder height under the rear view, Time under both, then the try-out
/// line. On its own widget so a host can scroll it apart from the divers.
class TrimStageSliders extends StatelessWidget {
  const TrimStageSliders({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
  });

  final TrimTryoutController controller;
  final List<TrimMoment> moments;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    TrimTryoutSliders group(TrimSliderGroup g) => TrimTryoutSliders(
      controller: controller,
      moments: moments,
      units: units,
      group: g,
    );
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  flex: TrimStage.sideFlex,
                  child: group(TrimSliderGroup.pose),
                ),
                const SizedBox(width: Spacing.s16),
                Expanded(
                  flex: TrimStage.rearFlex,
                  child: group(TrimSliderGroup.tank),
                ),
              ],
            ),
            const SizedBox(height: Spacing.s8),
            group(TrimSliderGroup.time),
            const SizedBox(height: Spacing.s4),
            const TrimTryoutLine(),
          ],
        ),
      ),
    );
  }
}

/// "Try-out: nothing is saved."
class TrimTryoutLine extends StatelessWidget {
  const TrimTryoutLine({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Text(
      '${l10n.trim_stage_tryout} ${l10n.trim_stage_dragHint}',
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
