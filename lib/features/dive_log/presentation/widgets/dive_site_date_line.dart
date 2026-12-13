import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A named dive's second line in short dive lists, such as a buddy's shared
/// dives or a course's training dives: its site, then its date. The name has
/// taken the title (issue #5470), so the site moves here.
///
/// The site is its own text and shortens first, so a long site never hides
/// the date. Without a site the line is the date alone.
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

  @override
  Widget build(BuildContext context) {
    final site = this.site;
    if (site == null) {
      return Text(
        date,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final siteText = Text(
      site,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    // The date is capped at the line's width, not left to overflow: under a
    // large text size it shortens too, but only once the site has gone.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Flexible(
            child: excludeSiteSemantics
                ? ExcludeSemantics(child: siteText)
                : siteText,
          ),
          const SizedBox(width: Spacing.s4),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(0, constraints.maxWidth - Spacing.s4),
            ),
            child: Text(
              context.l10n.diveLog_listPage_dateAfterSite(date),
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
