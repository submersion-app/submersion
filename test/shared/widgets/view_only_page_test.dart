import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/view_only_page.dart';

import '../../helpers/global_test_defaults.dart';
import '../../helpers/mock_providers.dart';

/// A link to an editor in a view-only browser (issue #4165).
void main() {
  setUp(() => ViewOnlyMode.instance.debugActive = true);
  tearDown(applyGlobalTestDefaults);

  Widget app(GoRouter router, [ProviderContainer? container]) {
    final app = MaterialApp.router(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    );
    return container == null
        ? ProviderScope(child: app)
        : UncontrolledProviderScope(container: container, child: app);
  }

  testWidgets('the app router opens the page instead of the editor', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final container = ProviderContainer(
      overrides: [
        ...overrides,
        hasAnyDiversProvider.overrideWith((ref) async => true),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider)..go('/tags');
    await tester.pumpWidget(app(router, container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(ViewOnlyPage), findsOneWidget);
    expect(find.text('View only'), findsWidgets);

    // The shell's own timers run out before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Back returns to where the link was, or home', (tester) async {
    final router = GoRouter(
      initialLocation: '/dives',
      routes: [
        GoRoute(path: '/dives', builder: (_, _) => const Text('the dives')),
        GoRoute(path: '/dashboard', builder: (_, _) => const Text('home')),
        GoRoute(path: '/view-only', builder: (_, _) => const ViewOnlyPage()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(app(router));
    router.push('/view-only');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('the dives'), findsOneWidget);

    router.go('/view-only');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
