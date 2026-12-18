import 'package:flutter/widgets.dart';

import 'package:submersion/shared/widgets/section_tabs/section_tab.dart';

/// The Training nav entry's own address. It redirects to the Certifications
/// tab; the tabs keep their long-standing addresses (issue #3437).
const String kTrainingLocation = '/training';

/// The tabs the Training screen hosts, in their on-screen order: the diver's
/// records first, then the Reference topics such as hand signals (#5864).
enum TrainingTab implements SectionTab {
  certifications('/certifications', 'certifications'),
  courses('/courses', 'courses'),
  reference('/reference', 'reference');

  const TrainingTab(this.path, this.featureId);

  @override
  final String path;

  @override
  final String featureId;
}

/// The page key every tab address builds the Training host under, so moving
/// between `/certifications`, `/courses` and `/reference` keeps the host (see
/// [sectionTabsHostPage]).
const ValueKey<String> kTrainingHostPageKey = ValueKey<String>('training-host');

/// The page a Training tab address shows: [child] under
/// [kTrainingHostPageKey].
Page<void> trainingHostPage(Widget child) =>
    sectionTabsHostPage(kTrainingHostPageKey, child);
