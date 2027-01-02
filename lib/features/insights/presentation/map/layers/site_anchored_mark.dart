import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/arrow_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/ring_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the layers drawn around a site put in its mark, inside to outside.
const List<SiteAnchoredSource> kSiteAnchoredSources = [
  SeasonsSource(),
  BuddiesSource(),
  ArrowSource(ArrowLayerKind.current),
  ArrowSource(ArrowLayerKind.wind),
];

/// What of a mark takes a tap.
enum SiteMarkTap {
  /// Its ink; anywhere else the tap reaches what is under the mark.
  ink,

  /// Its whole box: on its ink it opens a card, and off it does what a tap
  /// on the map does. A merged mark at the closest zoom, whose box would
  /// otherwise be the cluster plugin's own target.
  box,

  /// Its whole box, by the cluster plugin's own target, which zooms to the
  /// sites.
  plugin,
}

/// What the layers in [on] draw at [siteIds], inside to outside. Empty
/// where none of them has anything recorded.
List<(SiteAnchoredSource, SiteMarkPart)> _watchParts(
  WidgetRef ref,
  List<String> siteIds,
  SiteBands bands,
  Set<String> on,
) => [
  for (final source in kSiteAnchoredSources)
    if (on.contains(source.layerId))
      if (source.watchPart(ref, siteIds, bands) case final part?)
        (source, part),
];

/// The bands around one site, or around the merged mark of several.
class SiteAnchoredMark extends ConsumerWidget {
  const SiteAnchoredMark({
    super.key,
    required this.siteIds,
    required this.place,
    required this.bands,
    required this.on,
    required this.centreDot,
    required this.rotation,
    required this.tap,
  });

  final List<String> siteIds;

  /// The site's name, or how many sites this stands for.
  final String place;
  final SiteBands bands;

  /// The layers drawn around a site that are on.
  final Set<String> on;

  /// Whether a dot marks the centre, with no bubble there to do so.
  final bool centreDot;
  final ValueListenable<double> rotation;
  final SiteMarkTap tap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final drawn = _watchParts(ref, siteIds, bands, on);
    final parts = [for (final (_, part) in drawn) part];
    final titles = [
      for (final (source, _) in drawn) (source.layerId, source.title(l10n)),
    ];
    final merged = siteIds.length > 1;
    final fingerprint = mapGroupFingerprint(siteIds);
    // Only whether this mark's own card is open, so a tap rebuilds the
    // marks it touches and no others.
    final selected = ref.watch(
      selectedMapItemProvider.select((s) {
        if (s == null || !on.contains(s.layerId)) return null;
        final mine = merged
            ? s.isGroupOf(s.layerId, siteIds.length, fingerprint)
            : !s.isGroup && s.key == siteIds.single;
        return mine ? s.layerId : null;
      }),
    );
    // Nothing recorded here by any of the layers that are on.
    if (parts.isEmpty) return const SizedBox.shrink();
    if (centreDot) {
      parts.insert(
        0,
        CentreDotPart(layerId: parts.first.layerId, color: drawn.first.$1.hue),
      );
    }

    void open(String layerId) => merged
        ? toggleMapGroupSelection(ref, layerId, siteIds)
        : toggleMapSelection(ref, layerId, siteIds.single);

    final painter = SiteMarkPainter(
      parts: parts,
      extent: bands.extent,
      rotation: rotation,
      selectedLayerId: selected,
      selectedColor: Theme.of(context).colorScheme.primary,
    );
    return Semantics(
      button: true,
      selected: selected != null,
      label: l10n.insights_map_semantics_mark(
        mapListJoin(l10n, [for (final (_, title) in titles) title]),
        place,
      ),
      onTap: tap == SiteMarkTap.plugin ? null : () => open(parts.first.layerId),
      // A sighted diver taps the ring or the arrow they mean. A screen
      // reader has one mark for them all, so it offers each by name.
      customSemanticsActions: tap == SiteMarkTap.plugin || titles.length < 2
          ? null
          : {
              for (final (layerId, title) in titles)
                CustomSemanticsAction(label: title): () => open(layerId),
            },
      excludeSemantics: true,
      child: tap == SiteMarkTap.plugin
          ? CustomPaint(painter: painter, size: Size.infinite)
          : _PressedTap(
              behavior: tap == SiteMarkTap.box
                  ? HitTestBehavior.opaque
                  : HitTestBehavior.deferToChild,
              onTap: (pressed) {
                final hit = painter.partAt(pressed);
                if (hit != null) {
                  open(hit.layerId);
                } else {
                  ref.read(selectedMapItemProvider.notifier).state = null;
                }
              },
              child: CustomPaint(painter: painter, size: Size.infinite),
            ),
    );
  }
}

/// The taps on the rings and arrows that lie inside the box of the merged
/// bubble drawn over them. The cluster plugin makes that whole square its
/// own target, so without this a tap on a ring would spread the sites on
/// the diagonals and open the ring's card elsewhere. Put in the box, under
/// what the bubble draws, it answers first, and only on their ink. It draws
/// nothing: the marks under the bubble do.
class MergedBubbleRingTaps extends ConsumerWidget {
  const MergedBubbleRingTaps({
    super.key,
    required this.siteIds,
    required this.bubbleRadius,
    required this.extent,
  });

  final List<String> siteIds;
  final double bubbleRadius;

  /// The side of the bubble's box.
  final double extent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(enabledInsightsMapLayersProvider);
    final on = {
      for (final id in kSiteAnchoredLayerIds)
        if (enabled.contains(id)) id,
    };
    final bands = siteBands(bubbleRadius: bubbleRadius, on: on);
    final drawn = _watchParts(ref, siteIds, bands, on);
    if (drawn.isEmpty) return const SizedBox.shrink();
    final target = _InkTarget(
      SiteMarkPainter(
        parts: [for (final (_, part) in drawn) part],
        extent: extent,
        rotation: AlwaysStoppedAnimation(MapCamera.of(context).rotationRad),
        selectedColor: Theme.of(context).colorScheme.primary,
      ),
    );
    // The mark under the bubble names these to a screen reader.
    return ExcludeSemantics(
      child: _PressedTap(
        behavior: HitTestBehavior.deferToChild,
        onTap: (pressed) {
          final hit = target.mark.partAt(pressed);
          if (hit != null) toggleMapGroupSelection(ref, hit.layerId, siteIds);
        },
        child: CustomPaint(painter: target, size: Size.infinite),
      ),
    );
  }
}

/// Is hit where [mark] has ink, and paints none of it.
class _InkTarget extends CustomPainter {
  const _InkTarget(this.mark);

  final SiteMarkPainter mark;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool? hitTest(Offset position) => mark.hitTest(position);

  @override
  bool shouldRepaint(_InkTarget oldDelegate) => false;
}

/// Reports a tap by where it was pressed, not by where the finger lifted: a
/// tap may drift further than a ring is thick, and it was the ink under the
/// press that took it.
class _PressedTap extends StatefulWidget {
  const _PressedTap({
    required this.behavior,
    required this.onTap,
    required this.child,
  });

  final HitTestBehavior behavior;
  final void Function(Offset pressed) onTap;
  final Widget child;

  @override
  State<_PressedTap> createState() => _PressedTapState();
}

class _PressedTapState extends State<_PressedTap> {
  /// Held here, not in the builder: the mark can rebuild between the press
  /// and the lift.
  Offset? _pressed;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: widget.behavior,
    onTapDown: (details) => _pressed = details.localPosition,
    onTap: () {
      final pressed = _pressed;
      if (pressed != null) widget.onTap(pressed);
    },
    child: widget.child,
  );
}

/// Paints a mark's [parts] about the middle of its box, and is hit only
/// where one of them has ink.
class SiteMarkPainter extends CustomPainter {
  SiteMarkPainter({
    required this.parts,
    required this.extent,
    required this.rotation,
    this.selectedLayerId,
    required this.selectedColor,
  }) : super(repaint: rotation);

  /// Inside to outside.
  final List<SiteMarkPart> parts;

  /// The side of the mark's box. Held rather than taken from the last
  /// paint: a painter swapped in for an equal one is never painted.
  final double extent;

  /// The map's rotation, in radians clockwise.
  final ValueListenable<double> rotation;

  /// The layer whose card is open for this mark.
  final String? selectedLayerId;
  final Color selectedColor;

  Offset get _centre => Offset(extent / 2, extent / 2);

  /// The part under [position]; the outermost of two, which is the one
  /// drawn on top.
  SiteMarkPart? partAt(Offset position) {
    final fromCentre = position - _centre;
    return parts.reversed
        .where((part) => part.hits(fromCentre, rotation.value))
        .firstOrNull;
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final part in parts) {
      part.paint(
        canvas,
        _centre,
        rotation.value,
        part.layerId == selectedLayerId ? selectedColor : null,
      );
    }
  }

  @override
  bool? hitTest(Offset position) => partAt(position) != null;

  @override
  bool shouldRepaint(SiteMarkPainter oldDelegate) =>
      !listEquals(oldDelegate.parts, parts) ||
      oldDelegate.extent != extent ||
      oldDelegate.rotation != rotation ||
      oldDelegate.selectedLayerId != selectedLayerId ||
      oldDelegate.selectedColor != selectedColor;
}
