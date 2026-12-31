import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_edit_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The address and coordinate lookup relationship in the new-centre form
/// (#5154).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiveCenterEditPage(
              embedded: true,
              onSaved: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  OutlinedButton lookupButton(WidgetTester tester) => tester.widget(
    find.byKey(const ValueKey('dive-center-edit-lookup-address')),
  );

  testWidgets('address lookup is unavailable until an address is entered', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(lookupButton(tester).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('dive-center-edit-street')),
      '1 Sea St',
    );
    await tester.pump();

    expect(lookupButton(tester).onPressed, isNotNull);
  });
}
