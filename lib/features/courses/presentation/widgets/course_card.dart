import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/course_status_colors.dart';
import 'package:submersion/features/courses/presentation/course_status_text.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Card widget for displaying a course in a list
///
/// On a phone, narrower than [narrowWidth], the card leaves out its status
/// chip and opens its subtitle with the status word instead, so the title and
/// the date get the chip's room (#5947). The master-detail list pane is
/// narrower still but keeps the chip, as the desktop always showed it.
class CourseCard extends ConsumerWidget {
  /// The card width under which the status moves from the chip into the
  /// subtitle.
  static const double narrowWidth = 600;

  final Course course;
  final VoidCallback? onTap;
  final bool isSelected;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  const CourseCard({
    super.key,
    required this.course,
    this.onTap,
    this.isSelected = false,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final formatter = ref.watch(unitFormatterProvider);
    final listedDate = course.listedDate;
    final dateStr = listedDate == null
        ? context.l10n.trips_list_datesNotSet
        : formatter.formatDate(listedDate);
    final agencyName = context.certificationCatalog
        .agency(course.agency)
        .localizedName(context.l10n);
    final accent = courseStatusAccent(
      colorScheme,
      completed: course.isCompleted,
    );

    final text = CourseStatusText(
      context.l10n,
      course,
      today: ref.watch(courseTodayProvider),
    );
    final statusStr = text.status;
    final dateLabel = text.date(formatter.formatDate);
    // Everyone who taught it (issue #5728): the row names the first and
    // counts the others; read aloud, every one is named.
    final names = [
      for (final e in course.instructors)
        if (e.name?.trim() case final name? when name.isNotEmpty) name,
    ];
    final instructorStr = names.isEmpty
        ? ''
        : ', ${context.l10n.courses_card_instructor(names.join(', '))}';
    // The count covers a buddy linked without a name written down too.
    final others = course.instructors.where((e) => !e.isBlank).length - 1;
    final instructorLine = names.isEmpty
        ? null
        : others > 0
        ? context.l10n.courses_card_instructorMore(names.first, others)
        : context.l10n.courses_card_instructor(names.first);

    final details = [agencyName, dateStr, ?instructorLine].join(' - ');

    // Same shape as CertificationListTile and EquipmentListTile, so course
    // rows match every other section's size and spacing (issue #3382).
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow =
            constraints.maxWidth < narrowWidth &&
            !ResponsiveBreakpoints.isMasterDetail(context);
        return _buildTile(
          context,
          colorScheme: colorScheme,
          accent: accent,
          statusStr: statusStr,
          upcoming: text.isUpcoming,
          semanticsLabel:
              '${course.name}, $agencyName, $dateLabel, $statusStr$instructorStr',
          subtitle: narrow
              ? Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: statusStr,
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // Status, date, agency: the instructor stays in the
                      // semantics label, as a narrow line has no room left.
                      TextSpan(text: ' - $dateStr - $agencyName'),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : Text(
                  details,
                  // One line, so a long instructor name cannot make this row
                  // taller than the other sections' tiles.
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          showBadge: !narrow,
        );
      },
    );
  }

  Widget _buildTile(
    BuildContext context, {
    required ColorScheme colorScheme,
    required Color accent,
    required String statusStr,
    required bool upcoming,
    required String semanticsLabel,
    required Widget subtitle,
    required bool showBadge,
  }) {
    return EntityListItem(
      color: isSelected
          ? colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      semanticsLabel: semanticsLabel,
      ownsInk: false,
      child: RecordListChevronOverlay(
        child: ListTile(
          onTap: onTap,
          contentPadding: kRecordListTileContentPadding,
          // Status icon, which becomes the checkbox in selection mode.
          leading: SelectionLeading(
            isSelectionMode: isSelectionMode,
            isChecked: isChecked,
            onChanged: onCheckChanged,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              // One icon per status, so the icon alone tells them apart
              // where the chip is left out.
              child: Icon(
                course.isCompleted
                    ? Icons.check_circle_outline
                    : course.isUndated
                    ? Icons.edit_calendar_outlined
                    : upcoming
                    ? Icons.event_outlined
                    : Icons.school_outlined,
                color: accent,
              ),
            ),
          ),
          title: Text(
            course.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: subtitle,
          trailing: showBadge
              ? _buildStatusBadge(context, statusStr, accent)
              : null,
        ),
      ),
    );
  }

  Widget _buildStatusBadge(BuildContext context, String label, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
