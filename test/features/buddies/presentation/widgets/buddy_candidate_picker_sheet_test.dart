import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/legacy_buddy_conversion.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_candidate_picker_sheet.dart';

import '../../../../helpers/test_app.dart';

/// The legacy-conversion candidate picker shows each buddy's name suffix
/// and finds a buddy by it (issue #5795).
void main() {
  final epoch = DateTime(2026);
  final candidates = [
    MatchCandidate(
      id: 'eg',
      name: 'Test Buddy',
      nameSuffix: 'Egypt',
      createdAt: epoch,
    ),
    MatchCandidate(
      id: 'mx',
      name: 'Test Buddy',
      nameSuffix: 'Mexico',
      createdAt: epoch,
    ),
  ];

  Finder labelled(String text) => find.byWidgetPredicate(
    (w) => w is RichText && w.text.toPlainText() == text,
  );

  testWidgets('a search for a suffix keeps only that buddy', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: BuddyCandidatePickerSheet(candidates: candidates),
      ),
    );
    await tester.pumpAndSettle();
    expect(labelled('Test Buddy (Egypt)'), findsOneWidget);
    expect(labelled('Test Buddy (Mexico)'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'egypt');
    await tester.pumpAndSettle();

    expect(labelled('Test Buddy (Egypt)'), findsOneWidget);
    expect(labelled('Test Buddy (Mexico)'), findsNothing);
  });
}
