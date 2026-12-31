import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/router/training_locations.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_list_page.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_list_content.dart';
import 'package:submersion/features/courses/presentation/pages/course_list_page.dart';
import 'package:submersion/features/courses/presentation/widgets/course_list_content.dart';
import 'package:submersion/features/training/presentation/pages/reference_page.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';
import 'package:submersion/shared/widgets/section_tabs/section_tabs_host.dart';

/// The Training screen: Certifications and Courses (#3437) and Reference
/// (#5864) as tabs of a [SectionTabsHost].
class TrainingPage extends StatelessWidget {
  const TrainingPage({super.key, required this.tab, this.tabBodyBuilder});

  /// The tab the current address names.
  final TrainingTab tab;

  /// Builds a tab's list; the real list pages when null.
  final SectionTabBodyBuilder<TrainingTab>? tabBodyBuilder;

  /// The switch's names, in tab order.
  static List<String> labels(BuildContext context) => [
    context.l10n.nav_certifications,
    context.l10n.nav_courses,
    context.l10n.nav_reference,
  ];

  /// The most room a tab's phone app bar needs beside the switch at compact
  /// height: the most actions any list shows (Reference has none; the
  /// course chips leave the bar where they do not fit), so every tab keeps
  /// the same number of header rows (#5947).
  static double appBarTrailingWidth(BuildContext context) =>
      sectionHeaderTrailingWidth(
        math.max(
          CertificationListContent.phoneActionCount,
          CourseListContent.phoneActionCount,
        ),
      );

  static Widget _list(
    BuildContext context,
    TrainingTab tab,
    SectionHeaderTitle headerTitle,
    Map<String, String> query,
  ) => switch (tab) {
    TrainingTab.certifications => CertificationListPage(
      headerTitle: headerTitle,
    ),
    TrainingTab.courses => CourseListPage(headerTitle: headerTitle),
    TrainingTab.reference => ReferencePage(headerTitle: headerTitle),
  };

  @override
  Widget build(BuildContext context) => SectionTabsHost<TrainingTab>(
    tabs: TrainingTab.values,
    tab: tab,
    labels: labels,
    toggleKey: const ValueKey('training_section_toggle'),
    bodyBuilder: tabBodyBuilder ?? _list,
    appBarTrailingWidth: appBarTrailingWidth,
  );
}
