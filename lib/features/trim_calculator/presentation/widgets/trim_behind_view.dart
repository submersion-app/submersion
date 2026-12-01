import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_labels.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_chip_pan_recognizer.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gauges.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The diver seen from the fins (issue #5028), leaning toward the heavy
/// side, with what each side carries below. Drag a piece across the spine
/// to move it to the other side, or onto the spine to carry it on both;
/// tap one to change its side, as on the side view.
class TrimBehindView extends StatefulWidget {
  const TrimBehindView({
    super.key,
    required this.controller,
    required this.units,
  });

  final TrimTryoutController controller;
  final UnitFormatter units;

  static const canvasKey = ValueKey('trim-behind-canvas');

  /// The drawing's height for its width, and its tallest.
  static const double aspect = 1.15;
  static const double maxHeight = 220;

  @override
  State<TrimBehindView> createState() => _TrimBehindViewState();
}

class _TrimBehindViewState extends State<TrimBehindView> {
  TrimBehindGeometry? _geometry;
  String? _dragId;
  Offset? _downAt;
  Offset? _dragAt;
  bool _cancelled = false;

  TrimTryoutController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  /// A font that has finished loading (a theme's Google font, say) or a
  /// change to the system's fonts sets the labels differently: measure
  /// them again and repaint.
  void _fontsChanged() => setState(() => _roomKey = null);

  bool get _moving =>
      _dragAt != null &&
      _downAt != null &&
      (_dragAt! - _downAt!).distance >= kTouchSlop;

  void _drop() {
    final id = _dragId;
    final at = _dragAt;
    final down = _downAt;
    final geometry = _geometry;
    final cancelled = _cancelled;
    setState(() {
      _dragId = null;
      _dragAt = null;
      _downAt = null;
      _cancelled = false;
    });
    if (cancelled || id == null || at == null || down == null) return;
    if ((at - down).distance < kTouchSlop) {
      _c.cycleSide(id);
      return;
    }
    if (geometry != null) _c.setSide(id, geometry.sideAt(at));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = math.min(
          width * TrimBehindView.aspect,
          TrimBehindView.maxHeight,
        );
        TrimBehindGeometry layout(double h, {double? drawingHeight}) =>
            TrimBehindGeometry(
              box: Rect.fromLTWH(0, 0, width, h),
              scene: _c.scene,
              result: _c.result,
              pose: _c.pose,
              drawingHeight: drawingHeight,
            );
        // Laid out once to learn the height its drawing needs, then in a
        // canvas that height or, when the labels need more room, as tall
        // as they need to stack apart (issue #5249), the drawing kept its
        // size and centred.
        final fitted = layout(height).fittedHeight;
        final canvasHeight = math.max(
          fitted,
          _labelRoom(context, TrimBehindGeometry.labelColumnOf(width)),
        );
        final geometry = _geometry = layout(
          canvasHeight,
          drawingHeight: fitted,
        );
        final reading = _c.result.roll.reading(l10n);
        return Semantics(
          container: true,
          label: l10n.trim_behind_semantics(reading),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Text(
                  l10n.trim_behind_title,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              ExcludeSemantics(child: _canvas(context, geometry, canvasHeight)),
              if (_lightHidden(geometry) case final hidden when hidden > 0)
                Text(l10n.trim_behind_lightHidden(hidden), style: small),
              ExcludeSemantics(child: TrimGauge.roll(result: _c.result)),
              const SizedBox(height: Spacing.s4),
              Text(l10n.trim_behind_hint, style: small),
            ],
          ),
        );
      },
    );
  }

  /// The label text style.
  TextStyle _labelStyle(ThemeData theme) =>
      theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11);

  /// A piece's label: its name, [kg] under it.
  String _labelText(BuildContext context, TrimElement e, double kg) =>
      '${trimElementName(e, context.l10n)}\n'
      '${widget.units.formatWeight(trimShownKg(kg))}';

  /// Each piece on a side by name, its weight under it.
  Map<TrimBehindMark, String> _labels(
    BuildContext context,
    TrimBehindGeometry geometry,
  ) {
    final byId = {for (final e in _c.scene.elements) e.id: e};
    return {
      for (final m in geometry.marks)
        if (m.side != TrimLateral.centre)
          if (byId[m.elementId] case final e? when trimIsNamed(e))
            m: _labelText(context, e, m.kg),
    };
  }

  /// How many pieces on a side are drawn without a name, being too light
  /// to roll the diver (issue #5249).
  int _lightHidden(TrimBehindGeometry geometry) {
    final byId = {for (final e in _c.scene.elements) e.id: e};
    return {
      for (final m in geometry.marks)
        if (m.side != TrimLateral.centre)
          if (byId[m.elementId] case final e? when !trimIsNamed(e)) e.id,
    }.length;
  }

  /// What [_labelRoom] last measured, and for what.
  (String, double, TextStyle, TextScaler, TextDirection)? _roomKey;
  double _room = 0;

  /// The height the labels need whichever side each piece is on (issue
  /// #5249): every piece that can take a side, stacked on one side, at its
  /// taller label (whole or half), laid out as the painter lays them out.
  /// Moving a piece across therefore never resizes the canvas under the
  /// finger. Measured again only when a label, the style, the text size,
  /// the reading direction, the column or the fonts change, not as the
  /// diver is posed.
  double _labelRoom(BuildContext context, double column) {
    final style = _labelStyle(Theme.of(context));
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final texts = [
      for (final e in _c.scene.elements)
        if (e.spot.sided && trimIsNamed(e))
          [
            for (final kg in {e.totalSinkKg, e.totalSinkKg / 2})
              _labelText(context, e, kg),
          ],
    ];
    final key = (
      texts.map((t) => t.join('\u0002')).join('\u0001'),
      column,
      style,
      scaler,
      direction,
    );
    if (key == _roomKey) return _room;
    double tallest(List<String> forms) {
      var h = 0.0;
      for (final text in forms) {
        final label = trimBehindLabelPainter(
          text: text,
          style: style,
          side: TrimLateral.left,
          column: column,
          textScaler: scaler,
          textDirection: direction,
        );
        h = math.max(h, label.height);
        label.dispose();
      }
      return h;
    }

    _room = trimBehindStackHeight([for (final forms in texts) tallest(forms)]);
    _roomKey = key;
    return _room;
  }

  Widget _canvas(
    BuildContext context,
    TrimBehindGeometry geometry,
    double height,
  ) {
    final theme = Theme.of(context);
    return RawGestureDetector(
      key: TrimBehindView.canvasKey,
      behavior: HitTestBehavior.opaque,
      gestures: {
        TrimChipPanRecognizer:
            GestureRecognizerFactoryWithHandlers<TrimChipPanRecognizer>(
              () => TrimChipPanRecognizer(
                onChip: (p) => _geometry?.markAt(p) != null,
                onPointerCancel: () => _cancelled = true,
              ),
              (r) => r
                ..onDown = (d) {
                  _dragId = _geometry?.markAt(d.localPosition)?.elementId;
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
      child: CustomPaint(
        size: Size(geometry.box.width, height),
        painter: TrimBehindPainter(
          geometry: geometry,
          colors: TrimBehindColors.of(theme.colorScheme),
          labels: _labels(context, geometry),
          textStyle: _labelStyle(theme),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          selectedElementId: _dragId,
          dragAt: _moving ? _dragAt : null,
        ),
      ),
    );
  }
}
