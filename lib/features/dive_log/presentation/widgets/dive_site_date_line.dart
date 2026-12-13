import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A named dive's second line in short dive lists, such as a buddy's shared
/// dives or a course's training dives: its site, then its date. The name has
/// taken the title (issue #5470), so the site moves here.
///
/// The site is its own text and shortens first, so a long site never hides
/// the date. Without a site, or without room for a few letters of it (a
/// narrow phone at a large text size), the line is the date alone, which
/// then shortens itself rather than overflow.
class DiveSiteDateLine extends StatelessWidget {
  final String? site;
  final String date;
  final TextStyle? style;

  /// Leaves the site out of the semantics tree, for a row whose own label
  /// already names it.
  final bool excludeSiteSemantics;

  const DiveSiteDateLine({
    super.key,
    required this.site,
    required this.date,
    this.style,
    this.excludeSiteSemantics = false,
  });

  /// The least room worth giving the site: a few letters and an ellipsis.
  /// With less, the line is the date alone rather than a stray separator.
  static const double minSiteWidth = Spacing.s48;

  @override
  Widget build(BuildContext context) {
    final site = this.site;
    final dateAlone = Text(
      date,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (site == null) return dateAlone;
    final siteText = Text(
      site,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final dateLabel = context.l10n.diveLog_listPage_dateAfterSite(date);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            text: dateLabel,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final dateWidth = painter.width;
        painter.dispose();
        if (dateWidth + Spacing.s4 + minSiteWidth > constraints.maxWidth) {
          return dateAlone;
        }
        return Row(
          children: [
            Flexible(
              child: excludeSiteSemantics
                  ? ExcludeSemantics(child: siteText)
                  : siteText,
            ),
            const SizedBox(width: Spacing.s4),
            Text(dateLabel, style: style, maxLines: 1),
          ],
        );
      },
    );
  }
}
