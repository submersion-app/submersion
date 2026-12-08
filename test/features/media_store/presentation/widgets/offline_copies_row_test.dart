import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/media_store/presentation/widgets/offline_copies_row.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../pages/offline_copies_test_support.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool videos,
    required bool photos,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(body: OfflineCopiesRow()),
        ),
        GoRoute(
          path: '/settings/photos-media/offline',
          builder: (context, state) => const Text('the offline page'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...offlineOverrides(
            settings: FakeOfflineSettings((
              videos: videos,
              photos: photos,
              cellular: false,
            )),
            summary: summaryOf(
              videosKept: 412,
              videosWanted: 1137,
              photosKept: 30,
              photosWanted: 40,
            ),
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reads Off with both switches off and opens the page', (
    tester,
  ) async {
    await pump(tester, videos: false, photos: false);

    expect(find.text('Offline on this device'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);

    await tester.tap(find.text('Offline on this device'));
    await tester.pumpAndSettle();

    expect(find.text('the offline page'), findsOneWidget);
  });

  testWidgets('both on counts videos', (tester) async {
    await pump(tester, videos: true, photos: true);

    expect(find.text('Videos and photos, 412 of 1,137 videos'), findsOneWidget);
  });

  testWidgets('one type on counts that type', (tester) async {
    await pump(tester, videos: false, photos: true);

    expect(find.text('Photos, 30 of 40 kept'), findsOneWidget);
  });
}
