import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series_revision.dart';
import 'package:submersion/features/dive_log/presentation/pages/profile_editor_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_moved_weather.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../weather/data/repositories/weather_repository_test.mocks.dart';

void main() {
  Dive diveWithProfile() => createTestDiveWithBottomTime().copyWith(
    profile: const [
      DiveProfilePoint(timestamp: 0, depth: 0.0),
      DiveProfilePoint(timestamp: 60, depth: 12.0),
      DiveProfilePoint(timestamp: 120, depth: 6.0),
    ],
  );

  testWidgets(
    'shows revision selector in appbar and switches to selected revision',
    (tester) async {
      final dive = diveWithProfile();
      final base = await getBaseOverrides();
      final mockRepo = MockDiveRepository();

      when(mockRepo.setActiveProfileSeries(any, any)).thenAnswer((_) async {});

      final revisions = [
        ProfileSeriesRevision(
          seriesId: 'series-edit',
          diveId: dive.id,
          parentSeriesId: 'series-import',
          rootSeriesId: 'series-import',
          contentHash: 'hash-edit',
          revisionKind: 'Edit: profile_editor',
          createdAt: 2000,
          isActive: true,
        ),
        ProfileSeriesRevision(
          seriesId: 'series-import',
          diveId: dive.id,
          parentSeriesId: null,
          rootSeriesId: 'series-import',
          contentHash: 'hash-import',
          revisionKind: 'computer_import',
          createdAt: 1000,
          isActive: false,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...base,
            diveRepositoryProvider.overrideWithValue(mockRepo),
            diveProvider(dive.id).overrideWith((ref) async => dive),
            profileSeriesHistoryProvider(
              dive.id,
            ).overrideWith((ref) async => revisions),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfileEditorPage(diveId: dive.id),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Verify revision selector is in AppBar with history icon
      expect(find.byIcon(Icons.history), findsOneWidget);
      expect(find.textContaining('Edit: Profile editor'), findsOneWidget);

      // Tap revision selector to open revision menu
      await tester.tap(find.byIcon(Icons.history));
      await tester.pumpAndSettle();

      // Verify alternative revision is shown in menu
      expect(find.text('Computer Import'), findsOneWidget);

      // Select different revision
      await tester.tap(find.text('Computer Import').last);
      await tester.pumpAndSettle();

      // Verify setActiveProfileSeries was called
      verify(
        mockRepo.setActiveProfileSeries(dive.id, 'series-import'),
      ).called(1);
    },
  );

  for (final deleting in [false, true]) {
    testWidgets('${deleting ? 'deleting' : 'switching'} a revision that moves '
        'the dive to another hour asks about its weather', (tester) async {
      tester.view.physicalSize = const Size(2000, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dive = diveWithProfile();
      final weather = FakeMovedWeather({
        dive.id,
      }, entry: DateTime.utc(2026, 5, 7, 10));
      var diveReads = 0;
      Future<void> move(Invocation _) async =>
          weather.entry = DateTime.utc(2026, 5, 7, 12);
      final mockRepo = MockDiveRepository();
      when(mockRepo.setActiveProfileSeries(any, any)).thenAnswer(move);
      when(
        mockRepo.deleteProfileSeriesWithHistoryForDive(any, any),
      ).thenAnswer(move);
      ProfileSeriesRevision revision(String id, {required bool isActive}) =>
          ProfileSeriesRevision(
            seriesId: id,
            diveId: dive.id,
            parentSeriesId: null,
            rootSeriesId: id,
            contentHash: 'hash-$id',
            revisionKind: isActive ? 'Edit: profile_editor' : 'computer_import',
            createdAt: isActive ? 2000 : 1000,
            isActive: isActive,
          );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...await getBaseOverrides(),
            diveRepositoryProvider.overrideWithValue(mockRepo),
            bulkConditionsServiceProvider.overrideWithValue(weather),
            diveProvider(dive.id).overrideWith((ref) async {
              diveReads++;
              return dive;
            }),
            profileSeriesHistoryProvider(dive.id).overrideWith(
              (ref) async => [
                revision('series-edit', isActive: true),
                revision('series-import', isActive: false),
              ],
            ),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: GoRouter(
              initialLocation: '/edit',
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) => const Scaffold(body: Text('dive page')),
                  routes: [
                    GoRoute(
                      path: 'edit',
                      builder: (_, _) => ProfileEditorPage(diveId: dive.id),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      if (deleting) {
        await tester.tap(find.text('Cleanup'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete Entire Profile'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete Permanently Now'));
      } else {
        await tester.tap(find.byIcon(Icons.history));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Computer Import').last);
      }
      await tester.pumpAndSettle();
      expect(find.text('Weather for the new times?'), findsOneWidget);

      if (deleting) {
        await tester.tap(find.text('Keep'));
        await tester.pumpAndSettle();
        expect(weather.refetched, isEmpty);
      } else {
        await tester.tap(find.text('Replace'));
        await tester.pumpAndSettle();
        expect(weather.refetched, [
          {dive.id},
        ]);
        // The editor stays, so it reads the dive's new weather.
        final readsBefore = diveReads;
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(diveReads, greaterThan(readsBefore));
      }
      // Deleting leaves the editor, switching stays in it.
      expect(find.text('dive page'), deleting ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('hides selector when history is empty', (tester) async {
    final dive = diveWithProfile();
    final base = await getBaseOverrides();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          diveProvider(dive.id).overrideWith((ref) async => dive),
          profileSeriesHistoryProvider(
            dive.id,
          ).overrideWith((ref) async => const <ProfileSeriesRevision>[]),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProfileEditorPage(diveId: dive.id),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Verify history icon and selector are not shown when no revision history
    expect(find.byIcon(Icons.history), findsNothing);
  });

  testWidgets('deletes the active profile series after confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dive = diveWithProfile();
    final base = await getBaseOverrides();
    final mockRepo = MockDiveRepository();

    when(
      mockRepo.deleteProfileSeriesWithHistoryForDive(any, any),
    ).thenAnswer((_) async {});

    final revisions = [
      ProfileSeriesRevision(
        seriesId: 'series-newest',
        diveId: dive.id,
        parentSeriesId: null,
        rootSeriesId: 'series-newest',
        contentHash: 'hash-newest',
        revisionKind: 'computer_import',
        createdAt: 2000,
        isActive: true,
      ),
      ProfileSeriesRevision(
        seriesId: 'series-older',
        diveId: dive.id,
        parentSeriesId: 'series-newest',
        rootSeriesId: 'series-newest',
        contentHash: 'hash-older',
        revisionKind: 'manual_edit',
        createdAt: 1000,
        isActive: false,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          diveRepositoryProvider.overrideWithValue(mockRepo),
          diveProvider(dive.id).overrideWith((ref) async => dive),
          profileSeriesHistoryProvider(
            dive.id,
          ).overrideWith((ref) async => revisions),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProfileEditorPage(diveId: dive.id),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Cleanup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Entire Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Delete Permanently Now'), findsOneWidget);
    expect(
      find.text(
        'This profile was imported from a dive computer and likely contains the original source data.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Delete Permanently Now'));
    await tester.pumpAndSettle();

    verify(
      mockRepo.deleteProfileSeriesWithHistoryForDive(dive.id, 'series-newest'),
    ).called(1);
  });

  testWidgets('shows a snackbar when deleting a profile series fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dive = diveWithProfile();
    final base = await getBaseOverrides();
    final mockRepo = MockDiveRepository();

    when(
      mockRepo.deleteProfileSeriesWithHistoryForDive(any, any),
    ).thenThrow(StateError('boom'));

    final revisions = [
      ProfileSeriesRevision(
        seriesId: 'series-newest',
        diveId: dive.id,
        parentSeriesId: null,
        rootSeriesId: 'series-newest',
        contentHash: 'hash-newest',
        revisionKind: 'manual_edit',
        createdAt: 2000,
        isActive: true,
      ),
      ProfileSeriesRevision(
        seriesId: 'series-older',
        diveId: dive.id,
        parentSeriesId: 'series-newest',
        rootSeriesId: 'series-newest',
        contentHash: 'hash-older',
        revisionKind: 'computer_import',
        createdAt: 1000,
        isActive: false,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          diveRepositoryProvider.overrideWithValue(mockRepo),
          diveProvider(dive.id).overrideWith((ref) async => dive),
          profileSeriesHistoryProvider(
            dive.id,
          ).overrideWith((ref) async => revisions),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProfileEditorPage(diveId: dive.id),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Cleanup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Entire Profile'));
    await tester.pumpAndSettle();
    // A manual edit has no computer behind it.
    expect(find.textContaining('imported from a dive computer'), findsNothing);
    await tester.tap(find.text('Delete Permanently Now'));
    await tester.pumpAndSettle();

    expect(find.text('Could not delete the profile revision.'), findsOneWidget);
    expect(find.text('Could not switch profile revision.'), findsNothing);
    verify(
      mockRepo.deleteProfileSeriesWithHistoryForDive(dive.id, 'series-newest'),
    ).called(1);
  });

  testWidgets('warns about a computer reading whose revision kind is create', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dive = diveWithProfile();
    final base = await getBaseOverrides();
    final mockRepo = MockDiveRepository();

    // A reading added beside another computer's is stored as 'create' and
    // still carries the computer that recorded it.
    final revisions = [
      ProfileSeriesRevision(
        seriesId: 'series-newest',
        diveId: dive.id,
        parentSeriesId: null,
        rootSeriesId: 'series-newest',
        contentHash: 'hash-newest',
        revisionKind: 'create',
        createdAt: 2000,
        isActive: true,
        computerId: 'comp-2',
      ),
      ProfileSeriesRevision(
        seriesId: 'series-older',
        diveId: dive.id,
        parentSeriesId: null,
        rootSeriesId: 'series-older',
        contentHash: 'hash-older',
        revisionKind: 'computer_import',
        createdAt: 1000,
        isActive: false,
        computerId: 'comp-1',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          diveRepositoryProvider.overrideWithValue(mockRepo),
          diveProvider(dive.id).overrideWith((ref) async => dive),
          profileSeriesHistoryProvider(
            dive.id,
          ).overrideWith((ref) async => revisions),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProfileEditorPage(diveId: dive.id),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Cleanup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Entire Profile'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('imported from a dive computer'),
      findsOneWidget,
    );
  });
}
