import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'course_detail_page_unlock_harness.dart';

/// The Details card's dates for a course with no start date (issue #5677).
void main() {
  final l = AppLocalizationsEn();

  testWidgets('a completed course with no start reads Not set beside Start '
      'Date and keeps its completion date', (tester) async {
    await pumpCoursePage(
      tester,
      course: rescue.copyWith(
        startDate: null,
        completionDate: DateTime(2023, 7, 4),
      ),
    );
    expect(find.text(l.courses_label_startDate), findsOneWidget);
    expect(find.text(l.common_placeholder_notSet), findsOneWidget);
    expect(find.text(l.courses_label_completed), findsNWidgets(2));
    expect(find.textContaining('2023'), findsOneWidget);
    expect(find.text(l.trips_list_datesNotSet), findsNothing);
  });
}
