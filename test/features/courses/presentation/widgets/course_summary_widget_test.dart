import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/courses/presentation/widgets/course_summary_widget.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

class _Courses extends StateNotifier<AsyncValue<List<Course>>>
    implements CourseListNotifier {
  _Courses(List<Course> courses) : super(AsyncValue.data(courses));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  Course course(String name, {DateTime? start, DateTime? completion}) => Course(
    id: name,
    diverId: 'd',
    name: name,
    agency: 'padi',
    startDate: start,
    completionDate: completion,
    createdAt: DateTime(2024),
    updatedAt: DateTime(2024),
  );

  // The preview has room for three, so a plan sorted last would not show.
  testWidgets('Recent courses lead with one not dated yet (#5677)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final courses = [
      course('Open', start: DateTime(2020), completion: DateTime(2020, 2)),
      course('Rescue', start: DateTime(2024)),
      course('Deep', start: DateTime(2023)),
      course('Trimix'),
    ];
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...await getBaseOverrides(),
          courseListNotifierProvider.overrideWith((ref) => _Courses(courses)),
        ],
        child: const CourseSummaryWidget(),
      ),
    );
    await tester.pumpAndSettle();

    final names = [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        (tile.title! as Text).data,
    ];
    expect(names, ['Trimix', 'Rescue', 'Deep']);
  });
}
