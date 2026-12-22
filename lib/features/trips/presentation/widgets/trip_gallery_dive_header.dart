import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A dive's heading in the trip gallery (issue #5331): its number and site,
/// then its date and photo count, and a chevron. Tapping it collapses or
/// expands the dive's photos.
///
/// Each line is one line, ellipsized, so the header's height depends only on
/// the text size, never on the pane width or the site's name: the justified
/// table can lay every header out at [extentOf] without measuring them one
/// by one.
class TripGalleryDiveHeader extends ConsumerWidget {
  const TripGalleryDiveHeader({
    super.key,
    required this.dive,
    required this.photoCount,
    required this.expanded,
    required this.onToggle,
  });

  final Dive dive;
  final int photoCount;
  final bool expanded;
  final VoidCallback onToggle;

  static const EdgeInsetsDirectional _padding = EdgeInsetsDirectional.fromSTEB(
    Spacing.s12,
    Spacing.s16,
    Spacing.s8,
    Spacing.s8,
  );

  /// Between the title and the subtitle.
  static const double _lineGap = Spacing.s2;

  /// The smallest header: a comfortable tap target.
  static const double _minExtent = 48;

  static TextStyle? _titleStyle(ThemeData theme) => theme.textTheme.titleSmall;

  static TextStyle? _subtitleStyle(ThemeData theme) => theme.textTheme.bodySmall
      ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

  /// Holds every line at [style]'s own height, so a glyph from a taller
  /// fallback font (Thai, CJK) cannot make the header outgrow [extentOf].
  static StrutStyle? _strut(TextStyle? style) => style == null
      ? null
      : StrutStyle.fromTextStyle(style, forceStrutHeight: true);

  /// The height every header takes at the current theme and text size.
  static double extentOf(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double lineHeight(TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: 'Hg', style: style),
        strutStyle: _strut(style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final content =
        lineHeight(_titleStyle(theme)) +
        _lineGap +
        lineHeight(_subtitleStyle(theme));
    return math.max(_minExtent, _padding.vertical + content).ceilToDouble();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final siteName = dive.site?.name ?? l10n.trips_detail_dives_unknownSite;
    final diveNumber = dive.diveNumber?.toString() ?? '-';
    final title = l10n.trips_gallery_diveSection_title(diveNumber, siteName);
    final subtitle = l10n.trips_gallery_diveSection_subtitle(
      units.formatMonthDay(dive.dateTime),
      photoCount,
      l10n.trips_gallery_diveSection_photoCount(photoCount),
    );

    return TripGalleryHeaderLayout(
      title: title,
      subtitle: subtitle,
      expanded: expanded,
      onToggle: onToggle,
    );
  }
}

/// The layout every trip gallery header shares (a dive's, and a day's of the
/// trip's own photos, issue #1746): a one-line title and subtitle and a
/// chevron, at [TripGalleryDiveHeader.extentOf]'s height.
class TripGalleryHeaderLayout extends StatelessWidget {
  const TripGalleryHeaderLayout({
    super.key,
    required this.title,
    required this.subtitle,
    required this.expanded,
    required this.onToggle,
  });

  final String title;
  final String subtitle;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: TripGalleryDiveHeader._padding,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TripGalleryDiveHeader._titleStyle(theme),
                      strutStyle: TripGalleryDiveHeader._strut(
                        TripGalleryDiveHeader._titleStyle(theme),
                      ),
                    ),
                    const SizedBox(height: TripGalleryDiveHeader._lineGap),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TripGalleryDiveHeader._subtitleStyle(theme),
                      strutStyle: TripGalleryDiveHeader._strut(
                        TripGalleryDiveHeader._subtitleStyle(theme),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                expanded ? Icons.expand_less : Icons.expand_more,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
