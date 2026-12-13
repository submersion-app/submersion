import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_list_content.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/widgets/course_card.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

final _today = DateTime(2026, 12, 12);

Certification _cert({DateTime? expiry}) => Certification(
  id: 'c1',
  name: '',
  agency: CertificationAgency.padi.name,
  level: CertificationLevel.openWater.name,
  issueDate: DateTime(2019, 5, 3),
  expiryDate: expiry,
  createdAt: _today,
  updatedAt: _today,
);

final _course = Course(
  id: 'k1',
  diverId: 'me',
  name: 'Rescue Diver',
  agency: CertificationAgency.padi.name,
  startDate: DateTime(2026, 10, 1),
  createdAt: _today,
  updatedAt: _today,
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    testApp(overrides: await getBaseOverrides(), locale: locale, child: child),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a certification renders through EntityListItem', (tester) async {
    await _pump(tester, CertificationListTile(certification: _cert()));
    final row = tester.widget<EntityListItem>(find.byType(EntityListItem));
    expect(row.featureId, 'certifications');
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('the certification title uses titleMedium', (tester) async {
    await _pump(tester, CertificationListTile(certification: _cert()));
    final row = tester.widget<EntityListItem>(find.byType(EntityListItem));
    final style = tester
        .renderObject<RenderParagraph>(find.text(row.title))
        .text
        .style!;
    final role = Theme.of(
      tester.element(find.byType(EntityListItem)),
    ).textTheme.titleMedium!;
    expect(style.fontSize, role.fontSize);
  });

  testWidgets('an expired certification is spoken in the diver language', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      CertificationListTile(
        certification: _cert(
          expiry: DateTime.now().subtract(const Duration(days: 30)),
        ),
      ),
      locale: const Locale('de'),
    );
    expect(find.bySemanticsLabel(RegExp('Abgelaufen')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Expired')), findsNothing);
    handle.dispose();
  });

  testWidgets('a soon-expiring certification says how many days', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      CertificationListTile(
        certification: _cert(
          expiry: DateTime.now().add(const Duration(days: 18)),
        ),
      ),
      locale: const Locale('de'),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Läuft in \d+ Tagen ab')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a course renders through EntityListItem', (tester) async {
    await _pump(tester, CourseCard(course: _course));
    expect(find.byType(EntityListItem), findsOneWidget);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('a course hides its chevron in selection mode', (tester) async {
    await _pump(tester, CourseCard(course: _course));
    expect(find.byType(RecordListChevron), findsOneWidget);
    await _pump(tester, CourseCard(course: _course, isSelectionMode: true));
    expect(find.byType(RecordListChevron), findsNothing);
  });
}
