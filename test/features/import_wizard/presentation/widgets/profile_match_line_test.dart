import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/profile_match_line.dart';

import '../../../../helpers/test_app.dart';

void main() {
  for (final (offset, text) in [
    (const Duration(minutes: -68), 'Clock is 1h 8m behind.'),
    (const Duration(minutes: 62), 'Clock is 1h 2m ahead.'),
    (const Duration(seconds: 40), 'Same depth profile as a logged dive.'),
  ]) {
    testWidgets('says "$text"', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: ProfileMatchLine(clockOffset: offset),
        ),
      );
      expect(find.textContaining(text), findsOneWidget);
    });
  }
}
