import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/services/course_trip_cost.dart';
import 'package:submersion/features/courses/presentation/editing/course_cost_row.dart';
import 'package:submersion/features/courses/presentation/providers/course_trip_cost_providers.dart';
import 'package:submersion/features/courses/presentation/widgets/course_trip_cost_row.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import 'course_detail_page_unlock_harness.dart';

/// The Details card takes a course's cost from its trip lines (issue #5959).
void main() {
  final l = AppLocalizationsEn();
  final typed = rescue.copyWith(cost: 300, costCurrency: 'USD');
  final typedText = formatMoney(300, 'USD');

  CourseTripCostPart part(List<(String, double)> amounts) => CourseTripCostPart(
    amounts: [for (final (c, a) in amounts) (currency: c, amount: a)],
    trips: const [(id: 't1', name: 'Bonaire')],
  );

  Future<void> pump(WidgetTester tester, CourseTripCosts costs) =>
      pumpCoursePage(
        tester,
        course: typed,
        extraOverrides: [
          courseTripCostsProvider('k1').overrideWith((ref) async => costs),
        ],
      );

  testWidgets('paid lines set the cost and name their trip', (tester) async {
    await pump(
      tester,
      CourseTripCosts(paid: part([('EUR', 100), ('USD', 250)])),
    );
    expect(
      find.text('${formatMoney(100, 'EUR')}, ${formatMoney(250, 'USD')}'),
      findsOneWidget,
    );
    expect(find.text(typedText), findsNothing);
    expect(find.text(l.courses_costFromTrip('Bonaire')), findsOneWidget);
    expect(find.text(l.courses_label_plannedCost), findsNothing);
  });

  testWidgets('a trip that pays opens on a tap', (tester) async {
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        router: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(
                body: CourseTripCostRow(
                  label: 'Cost',
                  part: CourseTripCostPart(
                    amounts: [(currency: 'EUR', amount: 350)],
                    trips: [
                      (id: 't1', name: 'Bonaire'),
                      (id: 't2', name: 'Red Sea'),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/trips/:id',
              builder: (_, state) =>
                  Scaffold(body: Text('trip ${state.pathParameters['id']}')),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.courses_costFromTrip('Red Sea')));
    await tester.pumpAndSettle();
    expect(find.text('trip t2'), findsOneWidget);
  });

  testWidgets('planned lines stand beside the typed cost', (tester) async {
    await pump(tester, CourseTripCosts(planned: part([('EUR', 400)])));
    expect(find.text(typedText), findsOneWidget);
    expect(find.text(l.courses_label_plannedCost), findsOneWidget);
    expect(find.text(formatMoney(400, 'EUR')), findsOneWidget);
  });

  testWidgets('no lines leave the typed cost', (tester) async {
    await pump(tester, const CourseTripCosts());
    expect(find.text(typedText), findsOneWidget);
    expect(find.text(l.courses_label_plannedCost), findsNothing);
  });

  for (final (name, costs, says) in [
    ('paid', CourseTripCosts(paid: part([('EUR', 350)])), findsOneWidget),
    ('planned', CourseTripCosts(planned: part([('EUR', 350)])), findsNothing),
  ]) {
    testWidgets('the editor says when $name lines set the cost', (
      tester,
    ) async {
      final session = EditSession<Course>(typed);
      addTearDown(session.dispose);
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...overrides,
            courseTripCostsProvider('k1').overrideWith((ref) async => costs),
          ],
          child: CourseCostRow(session: session),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.courses_costSetByTrip), says);
      expect(find.byKey(const ValueKey('course-edit-cost')), findsOneWidget);
    });
  }
}
