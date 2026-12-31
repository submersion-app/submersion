import 'package:flutter/material.dart';

import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The glyph a plan note's icon shows on the chart, in the list and in the
/// editor (issue #3533).
IconData planAnnotationIconData(PlanAnnotationIcon? icon) => switch (icon) {
  null => Icons.push_pin_outlined,
  PlanAnnotationIcon.note => Icons.sticky_note_2_outlined,
  PlanAnnotationIcon.flag => Icons.flag_outlined,
  PlanAnnotationIcon.stageDrop => Icons.file_download_outlined,
  PlanAnnotationIcon.stagePickup => Icons.file_upload_outlined,
  PlanAnnotationIcon.junction => Icons.call_split,
  PlanAnnotationIcon.gasSwitch => Icons.swap_horiz,
  PlanAnnotationIcon.turn => Icons.u_turn_left,
  PlanAnnotationIcon.warning => Icons.warning_amber_outlined,
};

String planAnnotationIconLabel(
  AppLocalizations l10n,
  PlanAnnotationIcon icon,
) => switch (icon) {
  PlanAnnotationIcon.note => l10n.planAnnotation_icon_note,
  PlanAnnotationIcon.flag => l10n.planAnnotation_icon_flag,
  PlanAnnotationIcon.stageDrop => l10n.planAnnotation_icon_stageDrop,
  PlanAnnotationIcon.stagePickup => l10n.planAnnotation_icon_stagePickup,
  PlanAnnotationIcon.junction => l10n.planAnnotation_icon_junction,
  PlanAnnotationIcon.gasSwitch => l10n.planAnnotation_icon_gasSwitch,
  PlanAnnotationIcon.turn => l10n.planAnnotation_icon_turn,
  PlanAnnotationIcon.warning => l10n.planAnnotation_icon_warning,
};
