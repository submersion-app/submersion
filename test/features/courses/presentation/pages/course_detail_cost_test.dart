import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'course_detail_page_unlock_harness.dart';

/// The Details card shows what a course cost (issue #5912), and nothing
/// while it has no cost.
void main() {
  final l = AppLocalizationsEn();

  testWidgets('a course with a cost shows it in its currency', (tester) async {
    await pumpCoursePage(
      tester,
      course: rescue.copyWith(cost: 450.5, costCurrency: 'EUR'),
    );
    expect(find.text(l.courses_label_cost), findsOneWidget);
    expect(find.text(formatMoney(450.5, 'EUR')), findsOneWidget);
  });

  testWidgets('a cost with no currency shows in the default one', (
    tester,
  ) async {
    await pumpCoursePage(tester, course: rescue.copyWith(cost: 99));
    expect(find.text(formatMoney(99, 'USD')), findsOneWidget);
  });

  testWidgets('a course with no cost shows no Cost row', (tester) async {
    await pumpCoursePage(tester);
    expect(find.text(l.courses_label_cost), findsNothing);
  });
}
