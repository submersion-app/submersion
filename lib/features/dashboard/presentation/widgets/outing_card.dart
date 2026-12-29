import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/backdrop_color.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_outings_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/outing_sites_map.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One postcard on Home's Recent outings panel: a cover, then the outing's
/// name, dates and numbers. The cover is the outing's photo or video, or the
/// next of them when one cannot be drawn; without one that can, a map of the
/// sites dived, or the depth skyline when no site has a position.
class OutingCard extends ConsumerStatefulWidget {
  final HomeOuting outing;

  /// The depth, in metres, every card's skyline is drawn against, so a pool
  /// session reads shallow beside a reef trip.
  final double skylineScaleMeters;
  final VoidCallback onTap;

  const OutingCard({
    required this.outing,
    required this.skylineScaleMeters,
    required this.onTap,
    super.key,
  });

  @override
  ConsumerState<OutingCard> createState() => _OutingCardState();
}

class _OutingCardState extends ConsumerState<OutingCard> {
  /// The outing's covers that could not be drawn, by photo id: the first of
  /// the others is shown, and none once they run out.
  Set<String> _failedCovers = const {};
  bool _coverReady = false;

  @override
  void didUpdateWidget(OutingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.outing, widget.outing)) return;
    final before = _coverOf(oldWidget.outing);
    // Fresh data after a media or dive change. With nothing to show, every
    // failed cover is tried again (a file back on its drive). With another
    // photo in its place only one whose own row changed is (a photo a sync
    // delivered), so a refresh does not blink the photo on show away.
    if (before == null) {
      _failedCovers = const {};
    } else {
      final held = _coversOf(oldWidget.outing).toSet();
      _failedCovers = {
        for (final cover in _coversOf(widget.outing))
          if (_failedCovers.contains(cover.id) && held.contains(cover))
            cover.id,
      };
    }
    if (_coverOf(widget.outing)?.id != before?.id) _coverReady = false;
  }

  static List<MediaItem> _coversOf(HomeOuting outing) => [
    ?outing.cover,
    ...outing.nextCovers,
  ];

  /// What the card shows of [outing], or null for its map or skyline.
  MediaItem? _coverOf(HomeOuting outing) => _coversOf(
    outing,
  ).where((cover) => !_failedCovers.contains(cover.id)).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    // The panel's own colour (issue #5258): the page colour read as a grey
    // patch on the light themes' white cards.
    final fill = backdropColorOf(context);
    final units = ref.watch(unitFormatterProvider);
    final outing = widget.outing.outing;
    final cover = _coverOf(widget.outing);
    final name = outing.name ?? l10n.dashboard_outings_unnamed;
    final dates = outingDates(units, l10n, outing.firstDay, outing.lastDay);
    final stats = [
      l10n.dashboard_outings_dives(outing.diveCount),
      if (outing.maxDepth != null)
        l10n.dashboard_outings_maxDepth(
          units.formatDepth(outing.maxDepth, decimals: 0),
        ),
      if (outing.speciesCount > 0)
        l10n.dashboard_outings_species(outing.speciesCount),
    ];

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [name, dates, ...stats].join(', '),
      // excludeSemantics drops the InkWell's own action; put it back.
      onTap: widget.onTap,
      child: Material(
        color: fill,
        // A hairline marks the postcard off from the panel it shares a
        // colour with; Material paints it over the cover.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The whole cover is part of the card's tap. The map takes
              // pointers only over its tile credits, whose info button has
              // to open; the rest of it is the card's.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => Stack(
                    fit: StackFit.expand,
                    children: [
                      // Shown until the cover has drawn, and for good when
                      // none can: a missing file, a download that never
                      // ends, a video with no poster. A map of the sites
                      // dived, faded into the text strip, or the depth
                      // skyline when no site has a position. Gone once
                      // the photo has drawn, so a photo card holds no map
                      // or tiles it never shows.
                      if (cover == null || !_coverReady)
                        if (outing.sites.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: _MapFade.inset,
                            ),
                            // A trackpad scroll that starts on the credits
                            // still scrolls the page. A new key frames the
                            // map afresh when the sites change.
                            child: LockedMapScrollPassthrough(
                              child: OutingSitesMap(
                                key: ValueKey(Object.hashAll(outing.sites)),
                                sites: outing.sites,
                                overlay: _MapFade(color: fill),
                              ),
                            ),
                          )
                        else
                          IgnorePointer(
                            child: OutingSkyline(
                              depths: outing.depths,
                              scaleMeters: widget.skylineScaleMeters,
                            ),
                          ),
                      if (cover != null)
                        IgnorePointer(
                          child: Opacity(
                            opacity: _coverReady ? 1 : 0,
                            child: MediaItemView(
                              key: ValueKey(cover.id),
                              item: cover,
                              thumbnail: true,
                              // A tap opens the outing, so no tap can ask
                              // for a slow download again.
                              waitsForSlowFetch: true,
                              fit: BoxFit.cover,
                              // In points, at the library's size steps.
                              targetSize: mediaThumbnailDecodeTarget(
                                box.biggest,
                              ),
                              onImageReady: (_, _) {
                                if (mounted && !_coverReady) {
                                  setState(() => _coverReady = true);
                                }
                              },
                              onImageFailed: () {
                                if (mounted) {
                                  setState(() {
                                    _failedCovers = {
                                      ..._failedCovers,
                                      cover.id,
                                    };
                                    _coverReady = false;
                                  });
                                }
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      dates,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      stats.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The fade of a map cover into the card's text strip below it, drawn
/// inside the map so its tile credits stay on top. Lighter than the dive
/// details header's fade, whose text sits on the map: here only the bottom
/// edge needs to meet the strip. The map stops [inset] short of the bottom
/// of the cover, over the card's own colour, and the fade is solid at the
/// map's bottom edge and moves with it, so a sub-pixel offset during an
/// overscroll cannot show that edge as a bright line (the header backdrop's
/// reason for the same inset).
class _MapFade extends StatelessWidget {
  final Color color;

  const _MapFade({required this.color});

  static const double inset = 6;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, 0.55, 1],
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.15),
          color,
        ],
      ),
    ),
  );
}

/// An outing's dates: one day, or the first through the last.
String outingDates(
  UnitFormatter units,
  AppLocalizations l10n,
  DateTime first,
  DateTime last,
) => DateUtils.isSameDay(first, last)
    ? units.formatDate(first)
    : units.formatDateRange(first, last, l10n: l10n);

/// An outing's dives as bars hanging from a surface line, each as long as
/// that dive was deep against [scaleMeters], on the theme's container tint.
class OutingSkyline extends StatelessWidget {
  final List<double> depths;
  final double scaleMeters;

  const OutingSkyline({
    required this.depths,
    required this.scaleMeters,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.primaryContainer,
      child: CustomPaint(
        size: Size.infinite,
        painter: _SkylinePainter(
          depths: depths,
          scaleMeters: scaleMeters,
          color: scheme.primary,
        ),
      ),
    );
  }
}

class _SkylinePainter extends CustomPainter {
  final List<double> depths;
  final double scaleMeters;
  final Color color;

  _SkylinePainter({
    required this.depths,
    required this.scaleMeters,
    required this.color,
  });

  static const double _maxBar = 12;
  static const double _gapRatio = 0.4;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || depths.isEmpty) return;
    final side = size.width * 0.1;
    final top = size.height * 0.2;
    final room = size.height - top - size.height * 0.1;
    final span = size.width - 2 * side;
    final n = depths.length;
    final bar = math.min(_maxBar, span / (n + (n - 1) * _gapRatio));
    final gap = bar * _gapRatio;
    final used = n * bar + (n - 1) * gap;
    final left = (size.width - used) / 2;
    final paint = Paint()..color = color;
    canvas.drawRect(
      Rect.fromLTWH(side, top - 1.5, span, 1.5),
      Paint()..color = color.withValues(alpha: 0.5),
    );
    final scale = scaleMeters <= 0 ? 1.0 : scaleMeters;
    for (var i = 0; i < n; i++) {
      final h = math.max(2.0, depths[i].clamp(0, scale) / scale * room);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left + i * (bar + gap), top, bar, h),
          Radius.circular(math.min(2, bar / 3)),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SkylinePainter old) =>
      old.depths != depths ||
      old.scaleMeters != scaleMeters ||
      old.color != color;
}
