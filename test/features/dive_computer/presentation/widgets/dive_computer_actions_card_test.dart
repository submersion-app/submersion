import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/presentation/providers/reparse_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_actions_card.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

import '../../../../helpers/test_app.dart';

void main() {
  final computer = DiveComputer(
    id: 'dc-1',
    name: 'Perdix',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  testWidgets('the re-parse all confirmation says what an older edit may '
      'lose (issue #5528)', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          rawDataCountProvider(
            computer.id,
          ).overrideWith((ref) async => (withRawData: 3, withoutRawData: 0)),
        ],
        child: SingleChildScrollView(
          child: DiveComputerActionsCard(computer: computer),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dive_computer_reparse_all')));
    await tester.pumpAndSettle();

    expect(find.text('Values you set by hand are kept.'), findsOneWidget);
    expect(
      find.text(
        'Dive mode, diluent, conservatism, bottom time and cylinder values '
        'you changed in an older version of the app may be replaced.',
      ),
      findsOneWidget,
    );

    // Cancel: nothing is re-parsed.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
