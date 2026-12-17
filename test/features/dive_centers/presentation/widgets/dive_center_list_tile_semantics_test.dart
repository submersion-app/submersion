import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_content.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The detailed dive center card reads like the compact and dense center
/// rows (issue #5542): one button node with the card's text, which a screen
/// reader can activate, and the open centre announced as selected.
void main() {
  final center = DiveCenter(
    id: 'c1',
    name: 'Blue Ocean',
    city: 'Dahab',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<void> pump(WidgetTester tester, {bool isSelected = false}) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          diveCenterDiveCountProvider('c1').overrideWith((ref) async => 3),
          centerListPricesProvider.overrideWith((ref) async => const {}),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiveCenterListTile(
              center: center,
              isSelected: isSelected,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reads as one button with its name, like the compact row', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Blue Ocean'))),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('announces the open centre as selected', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, isSelected: true);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Blue Ocean'))),
      isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
    );
    semantics.dispose();
  });
}
