import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_texture.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_figure.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The cross-section along a measured line (issue #6221): distance across,
/// depth down, the measured points marked. Moving along it sets [cursor], the
/// distance looked up, whose spot the scene shows on the terrain.
class LakeProfileChart extends ConsumerWidget {
  const LakeProfileChart({
    super.key,
    required this.profile,
    required this.cursor,
    required this.onRemovePoint,
  });

  final LakeProfile profile;
  final ValueNotifier<double?> cursor;

  /// Told the index of a point to take out of the line: a tap on its number
  /// offers that, for the points hidden behind it as well.
  final ValueChanged<int> onRemovePoint;

  /// How far beside a number a finger still means it.
  static const double _reach = 20;

  /// The point whose number is at [at] in a chart [width] wide.
  int? _pointAt(Offset at, double width) {
    if (at.dy > LakeProfilePainter.headroom + Spacing.s8) return null;
    int? nearest;
    var least = _reach;
    for (final (i, x) in LakeProfilePainter.badges(profile, width)) {
      final off = (x - at.dx).abs();
      if (off > least) continue;
      least = off;
      nearest = i;
    }
    return nearest;
  }

  /// [shown] and the points whose number it hides in a chart [width] wide.
  List<int> _behind(int shown, double width) {
    final next = [
      for (final (i, _) in LakeProfilePainter.badges(profile, width))
        if (i > shown) i,
    ].firstOrNull;
    return [for (var i = shown; i < (next ?? profile.stops.length); i++) i];
  }

  Future<void> _offerRemoval(
    BuildContext context,
    List<int> points,
    Offset global,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final at = overlay.globalToLocal(global);
    final remove = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        for (final i in points)
          PopupMenuItem(
            value: i,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.delete_outline),
                const SizedBox(width: Spacing.s8),
                Flexible(
                  child: Text(context.l10n.lakeMap_measure_removePoint(i + 1)),
                ),
              ],
            ),
          ),
      ],
    );
    if (remove != null) onRemovePoint(remove);
  }

  static const double height = 140;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scale = LakeProfileScale(profile);
    final small = theme.textTheme.labelSmall;
    final labels = lakeSectionLabels(profile, units);
    final l10n = context.l10n;
    return Semantics(
      // What the picture of two points says with its labels.
      label: [
        l10n.lakeMap_measure_section,
        if ((profile.straightSections, profile.drops) case (
          [final straight?],
          [final drop?],
        )) ...[
          l10n.lakeMap_measure_straight(
            units.formatGeoDistance(straight, decimals: 2),
          ),
          l10n.lakeMap_measure_difference(units.formatDepth(drop.abs())),
        ],
      ].join(', '),
      customSemanticsActions: {
        for (var i = 0; i < profile.stops.length; i++)
          CustomSemanticsAction(
            label: l10n.lakeMap_measure_removePoint(i + 1),
          ): () =>
              onRemovePoint(i),
      },
      child: Directionality(
        // Distance runs to the right in every language, as the terrain does.
        textDirection: TextDirection.ltr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: height,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  void lookUp(Offset at) => cursor.value =
                      (at.dx / constraints.maxWidth).clamp(0.0, 1.0) *
                      profile.length;
                  void leave() => cursor.value = null;
                  return MouseRegion(
                    onHover: (e) => lookUp(e.localPosition),
                    onExit: (_) => leave(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) {
                        final point = _pointAt(
                          d.localPosition,
                          constraints.maxWidth,
                        );
                        // Shows which point it is on the terrain.
                        point == null
                            ? lookUp(d.localPosition)
                            : cursor.value = profile.stops[point];
                      },
                      onTapUp: (d) {
                        final point = _pointAt(
                          d.localPosition,
                          constraints.maxWidth,
                        );
                        if (point != null) {
                          _offerRemoval(
                            context,
                            _behind(point, constraints.maxWidth),
                            d.globalPosition,
                          );
                        }
                      },
                      onHorizontalDragStart: (d) => lookUp(d.localPosition),
                      onHorizontalDragUpdate: (d) => lookUp(d.localPosition),
                      child: ValueListenableBuilder(
                        valueListenable: cursor,
                        builder: (context, at, _) => Semantics(
                          value: at == null
                              ? null
                              : _readOut(context, units, at),
                          child: CustomPaint(
                            key: const ValueKey('lakeProfileChart'),
                            painter: LakeProfilePainter(
                              profile: profile,
                              scale: scale,
                              cursor: at,
                              surfaceLabel: units.formatDepth(0, decimals: 0),
                              bottomLabel: scale.bottom < 0
                                  ? units.formatDepth(
                                      -scale.bottom,
                                      decimals: 0,
                                    )
                                  : null,
                              readOut: at == null
                                  ? null
                                  : _readOut(context, units, at),
                              ground: scheme.onSurfaceVariant,
                              water: _water,
                              grid: scheme.outlineVariant,
                              accent: scheme.primary,
                              onAccent: scheme.onPrimary,
                              surface: scheme.surface,
                              text: small ?? const TextStyle(),
                              textScaler: MediaQuery.textScalerOf(context),
                              labels: labels,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: Spacing.s2),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(units.formatGeoDistance(0, decimals: 2), style: small),
                Text(
                  units.formatGeoDistance(profile.length, decimals: 2),
                  style: small,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The water in the colour the terrain has in the shallows.
  static final Color _water = () {
    final (r, g, b) = lakeRampSrgb(20);
    return Color.from(alpha: 1, red: r, green: g, blue: b);
  }();

  String _readOut(BuildContext context, UnitFormatter units, double at) {
    final elevation = profile.elevationAt(at);
    final distance = units.formatGeoDistance(at, decimals: 2);
    if (elevation == null) return '$distance · –';
    return elevation > 0
        ? '$distance · ${context.l10n.lakeMap_spot_aboveWater(units.formatAltitude(elevation))}'
        : '$distance · ${units.formatDepth(-elevation)}';
  }
}

/// The heights a cross-section covers: from the water, or the land on the
/// line, down to its deepest spot. A mountain is cut off at the top rather
/// than leaving the bed, which is what matters here, only a sliver; not on a
/// line that is nearly all on land.
class LakeProfileScale {
  LakeProfileScale(LakeProfile profile) {
    final known = [for (final s in profile.samples) ?s.elevation];
    final highest = known.isEmpty ? 0.0 : known.reduce(math.max);
    final lowest = known.isEmpty ? 0.0 : known.reduce(math.min);
    // At least a few metres, or a flat bed would be drawn as mountains.
    final wet = known.where((e) => e < 0).length;
    top = wet > known.length * _wetShare
        ? highest.clamp(0.0, math.max(_least, -lowest) * _land)
        : math.max(known.isEmpty ? 0.0 : _least, highest);
    bottom = lowest < 0 || known.isEmpty ? math.min(lowest, -_least) : 0;
  }

  static const double _least = 5;

  /// The most land above the water, as a share of the depth below it.
  static const double _land = 0.4;

  /// The share of the line under water from which on the bed comes first.
  static const double _wetShare = 0.2;

  late final double top;
  late final double bottom;

  /// Where [elevation] is from the top (0) to the bottom (1).
  double share(double elevation) => (top - elevation) / (top - bottom);
}

/// Paints a [LakeProfile] to [scale].
class LakeProfilePainter extends CustomPainter {
  const LakeProfilePainter({
    required this.profile,
    required this.scale,
    required this.cursor,
    required this.surfaceLabel,
    required this.bottomLabel,
    required this.readOut,
    required this.ground,
    required this.water,
    required this.grid,
    required this.accent,
    required this.onAccent,
    required this.surface,
    required this.text,
    required this.textScaler,
    required this.labels,
  });

  final LakeProfile profile;
  final LakeProfileScale scale;
  final double? cursor;

  /// Labels of the water line and of the deepest spot; null for a line that
  /// stays on land.
  final String surfaceLabel;
  final String? bottomLabel;

  /// What is at [cursor].
  final String? readOut;
  final Color ground;
  final Color water;
  final Color grid;
  final Color accent;
  final Color onAccent;
  final Color surface;
  final TextStyle text;
  final TextScaler textScaler;

  /// The size of each section.
  final List<LakeSectionLabels> labels;

  /// Room above the section for the numbers of the points, and below its
  /// deepest spot, so the ground there is still seen.
  static const double headroom = 20;
  static const double _footroom = 10;
  static const double _badge = 8;

  /// The points whose number is drawn in a chart [width] wide, and where. One
  /// that would hide the number before it is left out; that one stands for it.
  static List<(int index, double x)> badges(LakeProfile profile, double width) {
    final length = profile.length;
    final shown = <(int, double)>[];
    if (length <= 0) return shown;
    for (final (i, stop) in profile.stops.indexed) {
      final x = (stop / length * width)
          .clamp(_badge, math.max(_badge, width - _badge))
          .toDouble();
      if (shown.isEmpty || x - shown.last.$2 >= _badge * 2) shown.add((i, x));
    }
    return shown;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final length = profile.length;
    if (length <= 0 || size.isEmpty) return;
    double x(double distance) => distance / length * size.width;
    double y(double elevation) =>
        headroom +
        scale.share(elevation) * (size.height - headroom - _footroom);

    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, headroom, size.width, size.height));
    for (final run in _runs()) {
      final bed = Path()..moveTo(x(run.first.distance), y(run.first.elevation));
      for (final s in run.skip(1)) {
        bed.lineTo(x(s.distance), y(s.elevation));
      }
      final left = x(run.first.distance), right = x(run.last.distance);
      final sea = Rect.fromLTRB(left, y(0), right, size.height);
      canvas
        ..drawRect(sea, Paint()..color = water.withValues(alpha: 0.45))
        ..drawPath(
          Path.from(bed)
            ..lineTo(right, size.height)
            ..lineTo(left, size.height)
            ..close(),
          Paint()
            ..color = Color.alphaBlend(ground.withValues(alpha: 0.6), surface),
        )
        ..drawPath(
          bed,
          Paint()
            ..color = AppColors.measuredBedEdge
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4,
        )
        ..drawPath(
          bed,
          Paint()
            ..color = AppColors.measuredBed
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
    }

    canvas.restore();
    final thin = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), thin);
    _label(canvas, size, surfaceLabel, Offset(0, y(0)), below: true);
    if (bottomLabel case final bottom?) {
      final line = _text(bottom);
      // On a line mostly on land the water is too thin for both.
      if (size.height - y(0) >= line.height * 2) {
        _label(canvas, size, bottom, Offset(0, size.height), below: false);
      }
      line.dispose();
    }

    final elevations = profile.stopElevations;
    for (final (i, stop) in profile.stops.indexed) {
      final at = x(stop);
      // Down to the point; without a known height there, all the way.
      final e = elevations[i];
      canvas.drawLine(
        Offset(at, headroom),
        Offset(at, e == null ? size.height : math.max(headroom, y(e))),
        thin,
      );
    }
    for (final (i, x) in badges(profile, size.width)) {
      final center = Offset(x, _badge);
      canvas.drawCircle(center, _badge, Paint()..color = accent);
      final number = _text(
        '${i + 1}',
        color: onAccent,
        scaler: TextScaler.noScaling,
      );
      number
        ..paint(canvas, center - number.size.center(Offset.zero))
        ..dispose();
    }

    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, headroom, size.width, size.height));
    // The first and the last point are on the edge: half a line inside it.
    _drawStraight(
      canvas,
      size,
      (d) => x(d).clamp(1.0, math.max(1.0, size.width - 1)),
      y,
    );
    canvas.restore();

    final cursor = this.cursor;
    if (cursor == null) return;
    final at = x(cursor.clamp(0.0, length));
    canvas.drawLine(
      Offset(at, 0),
      Offset(at, size.height),
      Paint()
        ..color = accent
        ..strokeWidth = 2,
    );
    if (profile.elevationAt(cursor) case final e?) {
      final spot = Offset(at, math.max(headroom, y(e)));
      canvas
        ..drawCircle(spot, 6, Paint()..color = onAccent)
        ..drawCircle(spot, 4, Paint()..color = accent);
    }
    if (readOut case final readOut?) {
      // On the side with more room.
      final left = at > size.width / 2;
      _label(
        canvas,
        size,
        readOut,
        Offset(left ? at - Spacing.s4 : at + Spacing.s4, 0),
        below: true,
        toLeft: left,
      );
    }
  }

  /// The straight ways, and the size of each section beside them.
  void _drawStraight(
    Canvas canvas,
    Size size,
    double Function(double distance) x,
    double Function(double elevation) y,
  ) {
    final elevations = profile.stopElevations;
    final known = elevations.nonNulls;
    if (known.length < 2) return;
    final level = y(known.reduce(math.max));
    LakeMeasureFigure(
        points: [
          for (final (i, e) in elevations.indexed)
            e == null ? null : Offset(x(profile.stops[i]), y(e)),
        ],
        levels: [for (final stop in profile.stops) Offset(x(stop), level)],
      )
      ..paintFill(canvas, accent.withValues(alpha: 0.25))
      ..paintLines(canvas, accent, 2)
      ..paintLabels(
        canvas,
        labels,
        LakeLabelPlacer(
          area: Rect.fromLTRB(0, headroom, size.width, size.height),
          style: text,
          plate: surface.withValues(alpha: 0.85),
          textScaler: textScaler,
          taken: _corners(size, y(0)),
        ),
      );
  }

  /// Where the labels of the water line and of the deepest spot are.
  List<Rect> _corners(Size size, double water) {
    final surface = _text(surfaceLabel);
    final bottom = _text(bottomLabel ?? '');
    const plate = Spacing.s4 * 2;
    final taken = [
      Offset(0, water) & Size(surface.width + plate, surface.height),
      if (bottomLabel != null)
        Offset(0, size.height - bottom.height) &
            Size(bottom.width + plate, bottom.height),
    ];
    surface.dispose();
    bottom.dispose();
    return taken;
  }

  /// The stretches of the line without a gap.
  List<List<({double distance, double elevation})>> _runs() {
    final runs = <List<({double distance, double elevation})>>[];
    var open = false;
    for (final s in profile.samples) {
      final elevation = s.elevation;
      if (elevation == null) {
        open = false;
        continue;
      }
      if (!open) runs.add([]);
      open = true;
      runs.last.add((distance: s.distance, elevation: elevation));
    }
    return runs;
  }

  TextPainter _text(String label, {Color? color, TextScaler? scaler}) =>
      TextPainter(
        text: TextSpan(
          text: label,
          style: text.copyWith(color: color),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler ?? textScaler,
        maxLines: 1,
      )..layout();

  /// [label] on a plate, so it reads over water and ground alike.
  void _label(
    Canvas canvas,
    Size size,
    String label,
    Offset at, {
    required bool below,
    bool toLeft = false,
  }) {
    final painter = _text(label);
    final w = painter.width + Spacing.s4 * 2, h = painter.height;
    final rect = Rect.fromLTWH(
      (toLeft ? at.dx - w : at.dx).clamp(0.0, math.max(0.0, size.width - w)),
      (below ? at.dy : at.dy - h).clamp(0.0, math.max(0.0, size.height - h)),
      w,
      h,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(Radii.r4)),
      Paint()..color = surface.withValues(alpha: 0.85),
    );
    painter
      ..paint(canvas, rect.topLeft + const Offset(Spacing.s4, 0))
      ..dispose();
  }

  @override
  bool shouldRepaint(LakeProfilePainter old) =>
      old.profile != profile ||
      old.cursor != cursor ||
      old.surfaceLabel != surfaceLabel ||
      old.bottomLabel != bottomLabel ||
      old.readOut != readOut ||
      old.ground != ground ||
      old.water != water ||
      old.grid != grid ||
      old.accent != accent ||
      old.onAccent != onAccent ||
      old.surface != surface ||
      old.text != text ||
      old.textScaler != textScaler ||
      !listEquals(old.labels, labels);
}
