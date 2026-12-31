import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_detail_page.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The buddy detail page shows the name suffix as a muted line under the
/// name, and the app bar names the buddy with it (issue #5795).
void main() {
  Future<void> pumpDetail(
    WidgetTester tester,
    Buddy buddy, {
    bool flags = true,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2000);
    addTearDown(tester.view.reset);
    final settings = MockSettingsNotifier();
    await settings.setShowBuddyCountryFlags(flags);
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          buddyByIdProvider(buddy.id).overrideWith((ref) async => buddy),
          buddyStatsProvider(
            buddy.id,
          ).overrideWith((ref) async => const BuddyStats(totalDives: 0)),
          diveIdsForBuddyProvider(buddy.id).overrideWith((ref) async => []),
          divesForBuddyProvider(buddy.id).overrideWith((ref) async => []),
          buddyCertificationsProvider(buddy.id).overrideWith((ref) async => []),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BuddyDetailPage(buddyId: buddy.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Buddy buddy({String? suffix}) => Buddy(
    id: 'b1',
    name: 'Test Buddy',
    nameSuffix: suffix,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  testWidgets('the header shows the suffix under the name', (tester) async {
    await pumpDetail(tester, buddy(suffix: 'Egypt'));

    expect(find.text('Test Buddy'), findsOneWidget);
    expect(find.text('Egypt'), findsOneWidget);
    expect(find.text('TB'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Test Buddy (Egypt)'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('without a suffix there is no subtitle', (tester) async {
    await pumpDetail(tester, buddy());

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Test Buddy'),
      ),
      findsOneWidget,
    );
    expect(find.text('Test Buddy'), findsNWidgets(2));
  });
}
