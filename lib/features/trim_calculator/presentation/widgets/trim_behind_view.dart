import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_geometry.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_behind_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_chip_pan_recognizer.dart';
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
    final units = widget.units;
    String weight(double kg) => units.formatWeight(trimShownKg(kg));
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
        TrimBehindGeometry layout(double h) => TrimBehindGeometry(
          box: Rect.fromLTWH(0, 0, width, h),
          scene: _c.scene,
          result: _c.result,
          pose: _c.pose,
        );
        // Laid out once to learn the height its drawing needs, then in it.
        final fitted = layout(height).fittedHeight;
        final geometry = _geometry = layout(fitted);
        final left = weight(geometry.leftKg);
        final right = weight(geometry.rightKg);
        final verdict = trimVerdictLine(_c.result, l10n);
        return Semantics(
          container: true,
          label: '${l10n.trim_behind_summary(left, right)} $verdict',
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
              ExcludeSemantics(child: _canvas(context, geometry, fitted)),
              ExcludeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l10n.trim_behind_left(left), style: small),
                    ),
                    Text(l10n.trim_behind_right(right), style: small),
                  ],
                ),
              ),
              const SizedBox(height: Spacing.s4),
              Text(l10n.trim_behind_hint, style: small),
            ],
          ),
        );
      },
    );
  }

  Widget _canvas(
    BuildContext context,
    TrimBehindGeometry geometry,
    double height,
  ) {
    final theme = Theme.of(context);
    final units = widget.units;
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
          labels: {
            for (final m in geometry.marks)
              if (m.kind == TrimElementKind.lead ||
                  m.kind == TrimElementKind.test)
                m: units.formatWeight(trimShownKg(m.kg)),
          },
          textStyle:
              theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11),
          selectedElementId: _dragId,
          dragAt: _moving ? _dragAt : null,
        ),
      ),
    );
  }
}
