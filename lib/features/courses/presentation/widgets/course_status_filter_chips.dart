import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/courses/domain/models/course_filter_state.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';

/// The Courses list's status filter (#2365): All, In Progress and Completed.
///
/// A row of its own over the list, or with [inBar] the strip the phone app
/// bar holds between the section switch and its actions at compact height
/// (#5947). There the chips sit on the bar's colour, which some presets set
/// far from the page's (Tropical, Deep).
class CourseStatusFilterChips extends StatelessWidget {
  const CourseStatusFilterChips({
    super.key,
    required this.status,
    required this.onSelected,
    this.inBar = false,
  });

  final CourseStatusFilter status;

  /// A tap on a chip that is not yet selected.
  final ValueChanged<CourseStatusFilter> onSelected;

  /// Whether the strip sits on the phone app bar rather than the page.
  final bool inBar;

  /// What a chip adds across its label besides the avatar: its padding (8 a
  /// side), the label's own padding (at most 8 a side; less at a large text
  /// size) and the outline (1 a side). Errs wide: a bar that counts too much
  /// gives the chips their own row, never a clipped chip.
  static const double _chipChromeWidth = 16 + 16 + 2;

  /// What a chip adds above and below its label: its padding and outline.
  static const double _chipChromeHeight = 16 + 2;

  /// The strip as the phone app bar's inline row (#5947), with the room it
  /// needs at the window's text scale, which the bar keeps for it: the widest
  /// chip whole, the others scrolling after it, and a chip's height.
  SectionHeaderInline asInline(BuildContext context) {
    final l10n = context.l10n;
    final sizes = [
      for (final label in [
        l10n.courses_filter_all,
        l10n.courses_status_inProgress,
        l10n.courses_status_completed,
      ])
        _chipSize(context, label),
    ];
    return SectionHeaderInline(
      child: this,
      minWidth: sizes.map((s) => s.width).reduce(math.max),
      height: sizes.map((s) => s.height).reduce(math.max),
    );
  }

  /// A chip labelled [label] at the window's text scale, its touch target
  /// included. The avatar or check mark sits in a square box as tall as the
  /// label's line, so it grows with the text as well.
  static Size _chipSize(BuildContext context, String label) {
    final theme = Theme.of(context);
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: theme.chipTheme.labelStyle ?? theme.textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final size = Size(
      painter.width + painter.height + _chipChromeWidth,
      math.max(kMinInteractiveDimension, painter.height + _chipChromeHeight),
    );
    painter.dispose();
    return size;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    // An unselected chip has no fill, so on the bar it would show the page's
    // label colour on the bar's: about 1.9:1 on Tropical light's teal. The
    // page's surface as its fill keeps it as readable as over the list.
    final fill = inBar ? colorScheme.surface : null;

    Widget chip(CourseStatusFilter value, String label, {IconData? icon}) {
      final selected = status == value;
      return FilterChip(
        backgroundColor: fill,
        avatar: icon == null
            ? null
            : Icon(
                icon,
                size: 18,
                color: selected ? colorScheme.onPrimaryContainer : null,
              ),
        label: Text(label),
        selected: selected,
        onSelected: (selected) {
          if (selected) onSelected(value);
        },
      );
    }

    return Padding(
      padding: inBar
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(
              horizontal: Spacing.s16,
              vertical: Spacing.s8,
            ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(CourseStatusFilter.all, l10n.courses_filter_all),
            const SizedBox(width: Spacing.s8),
            chip(
              CourseStatusFilter.inProgress,
              l10n.courses_status_inProgress,
              icon: Icons.pending_outlined,
            ),
            const SizedBox(width: Spacing.s8),
            chip(
              CourseStatusFilter.completed,
              l10n.courses_status_completed,
              icon: Icons.check_circle_outline,
            ),
          ],
        ),
      ),
    );
  }
}
