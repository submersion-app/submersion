import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_day_plan.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_trip_page.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_story_builder.dart';
import 'package:submersion/features/trips/presentation/providers/liveaboard_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cylinder_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_equipment_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_story_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/overview/trip_prepare_overview.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_view.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_day_picker.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_day_line.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_day_page.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_overview_tab.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

final _trip = Trip(
  id: 'trip-1',
  name: 'Bonaire',
  startDate: DateTime(2026, 3, 25),
  endDate: DateTime(2026, 3, 26),
  tripType: TripType.resort,
  notes: '',
  createdAt: DateTime(2026, 3, 20),
  updatedAt: DateTime(2026, 3, 20),
);

final _stats = TripWithStats(
  trip: _trip,
  diveCount: 2,
  totalRuntime: 75 * 60,
  maxDepth: 30.0,
);

Future<void> pumpTab(
  WidgetTester tester, {
  required List<Override> extra,
  TripWithStats? stats,
  ValueNotifier<TripStorySelection?>? selection,
  Size size = const Size(800, 2600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: TripOverviewTab(
            tripWithStats: stats ?? _stats,
            selection: selection,
          ),
        ),
      ),
      GoRoute(path: '/dives/:id', builder: (_, _) => const Scaffold()),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...overrides, ...extra].cast(),
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// The Prepare overview's summary card reads these; empty is enough here.
List<Override> prepareOverrides() => [
  tripChecklistAllItemsProvider('trip-1').overrideWith((ref) async => const []),
  tripGearProvider('trip-1').overrideWith((ref) async => const []),
  tripCylinderStatesProvider('trip-1').overrideWith((ref) async => const []),
  tripServiceAlertsProvider('trip-1').overrideWith((ref) async => const []),
  itineraryDaysProvider('trip-1').overrideWith((ref) async => const []),
  tripMapPointsProvider.overrideWith((ref) async => const {}),
];

Override _storyOn(DateTime today) => tripStoryProvider('trip-1').overrideWith(
  (ref) async => buildTripStory(
    trip: _trip,
    dives: const [],
    itineraryDays: const [],
    mediaByDiveId: const {},
    sightingsByDiveId: const {},
    checklistItems: const [],
    today: today,
  ),
);

void main() {
  // Before departure a dated trip has the started trip's day strip, over
  // the planned trip page rather than the story's (issue #5886).
  testWidgets('a dated planned trip shows the day strip over the planned '
      'trip page', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 3, 13, 9)), () async {
      await pumpTab(
        tester,
        extra: [_storyOn(DateTime(2026, 3, 13)), ...prepareOverrides()],
      );
      expect(find.byType(TripStoryView), findsOneWidget);
      expect(find.byType(TripDayPicker), findsOneWidget);
      // A planned trip opens on the Trip tile, and it is the planned page.
      expect(find.byType(TripPrepareOverview), findsOneWidget);
      expect(find.byType(TripStoryTripPage), findsNothing);
      expect(find.text('12 days until departure'), findsOneWidget);
      expect(find.text('Total Dives'), findsNothing);
    });
  });

  testWidgets("tapping a planned trip's day shows that day's page", (
    tester,
  ) async {
    await withClock(Clock.fixed(DateTime(2026, 3, 13, 9)), () async {
      await pumpTab(
        tester,
        extra: [_storyOn(DateTime(2026, 3, 13)), ...prepareOverrides()],
      );
      await tester.tap(find.byKey(TripDayPicker.dayTileKey(2)));
      await tester.pump();

      expect(find.byType(TripPrepareOverview), findsNothing);
      expect(
        tester
            .widget<TripStoryDayPage>(find.byType(TripStoryDayPage))
            .day
            .dayNumber,
        2,
      );
    });
  });

  testWidgets('an undated trip shows the planned page with no strip', (
    tester,
  ) async {
    final undated = Trip(
      id: 'trip-1',
      name: 'Bonaire',
      createdAt: DateTime(2026, 3, 20),
      updatedAt: DateTime(2026, 3, 20),
    );
    await pumpTab(
      tester,
      stats: TripWithStats(trip: undated, diveCount: 0),
      extra: [
        tripStoryProvider('trip-1').overrideWith(
          (ref) async => buildTripStory(
            trip: undated,
            dives: const [],
            itineraryDays: const [],
            mediaByDiveId: const {},
            sightingsByDiveId: const {},
            checklistItems: const [],
            today: DateTime(2026, 3, 13),
          ),
        ),
        ...prepareOverrides(),
      ],
    );
    expect(find.byType(TripPrepareOverview), findsOneWidget);
    expect(find.byType(TripDayPicker), findsNothing);
  });

  testWidgets('on its first day the page becomes the story, the strip and the '
      'chosen day kept', (tester) async {
    final selection = ValueNotifier<TripStorySelection?>(null);
    addTearDown(selection.dispose);
    await withClock(Clock.fixed(DateTime(2026, 3, 24, 9)), () async {
      await pumpTab(
        tester,
        selection: selection,
        extra: [_storyOn(DateTime(2026, 3, 24)), ...prepareOverrides()],
      );
      await tester.tap(find.byKey(TripDayPicker.dayTileKey(2)));
      await tester.pump();
    });

    await withClock(Clock.fixed(DateTime(2026, 3, 25, 9)), () async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripOverviewTab)),
      );
      container.invalidate(tripStoryProvider('trip-1'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(TripDayPicker), findsOneWidget);
      expect(
        tester
            .widget<TripStoryDayPage>(find.byType(TripStoryDayPage))
            .day
            .dayNumber,
        2,
      );

      await tester.tap(find.byKey(TripDayPicker.tripTileKey));
      await tester.pump();
      expect(find.byType(TripStoryTripPage), findsOneWidget);
      expect(find.byType(TripPrepareOverview), findsNothing);
    });
  });

  testWidgets('a trip starting today shows the story', (tester) async {
    await withClock(Clock.fixed(DateTime(2026, 3, 25, 9)), () async {
      await pumpTab(
        tester,
        extra: [_storyOn(DateTime(2026, 3, 25)), ...prepareOverrides()],
      );
      expect(find.byType(TripStoryView), findsOneWidget);
      expect(find.byType(TripPrepareOverview), findsNothing);
    });
  });

  // Issue #166: every trip (not only liveaboards) gets a day-by-day breakdown.
  testWidgets('lists one line per trip day, and a tile opens that day', (
    tester,
  ) async {
    final story = buildTripStory(
      trip: _trip,
      dives: [
        Dive(id: 'd1', dateTime: DateTime(2026, 3, 25, 9), maxDepth: 25),
        Dive(id: 'd2', dateTime: DateTime(2026, 3, 26, 10), maxDepth: 20),
      ],
      itineraryDays: [],
      mediaByDiveId: {},
      sightingsByDiveId: {},
      checklistItems: [],
      today: DateTime(2026, 6, 1),
    );
    await pumpTab(
      tester,
      extra: [tripStoryProvider('trip-1').overrideWith((ref) async => story)],
    );

    // A finished trip opens on its Trip page: a line per day.
    expect(find.byType(TripStoryDayLine), findsNWidgets(2));
    expect(find.byType(DiveListItem), findsNothing);

    // One day at a time: a tile shows that day's dives and no other's.
    await tester.tap(find.byKey(TripDayPicker.dayTileKey(2)));
    await tester.pump();
    expect(
      tester
          .widget<TripStoryDayPage>(find.byType(TripStoryDayPage))
          .day
          .dayNumber,
      2,
    );
    expect(find.byType(DiveListItem), findsOneWidget);
  });

  testWidgets('tapping a dive card navigates to the dive detail', (
    tester,
  ) async {
    final story = buildTripStory(
      trip: _trip,
      dives: [Dive(id: 'd1', dateTime: DateTime(2026, 3, 25, 9), maxDepth: 25)],
      itineraryDays: [],
      mediaByDiveId: {},
      sightingsByDiveId: {},
      checklistItems: [],
      today: DateTime(2026, 6, 1),
    );
    await pumpTab(
      tester,
      extra: [tripStoryProvider('trip-1').overrideWith((ref) async => story)],
    );
    await tester.tap(find.byKey(TripDayPicker.dayTileKey(1)));
    await tester.pump();

    await tester.tap(find.byType(DiveListItem).first);
    await tester.pumpAndSettle();
    // Navigation succeeded if the dive route (empty Scaffold) replaced the tab.
    expect(find.byType(TripStoryDayPage), findsNothing);
  });

  testWidgets('shows an error message when the story fails to load', (
    tester,
  ) async {
    await pumpTab(
      tester,
      extra: [
        tripStoryProvider(
          'trip-1',
        ).overrideWith((ref) async => throw Exception('boom')),
      ],
    );

    expect(find.textContaining('Error'), findsOneWidget);
  });

  // Review round 1 (#5894): a planned day's link to the trip's Notes lands on
  // the Notes card of the planned page, not at its top.
  testWidgets("a planned day's notes link scrolls to the Notes card", (
    tester,
  ) async {
    final noted = _trip.copyWith(notes: '## Day 2\nWreck dive at dawn');
    await withClock(Clock.fixed(DateTime(2026, 3, 13, 9)), () async {
      await pumpTab(
        tester,
        size: const Size(800, 700),
        stats: TripWithStats(trip: noted, diveCount: 0),
        extra: [
          tripStoryProvider('trip-1').overrideWith(
            (ref) async => buildTripStory(
              trip: noted,
              dives: const [],
              itineraryDays: const [],
              mediaByDiveId: const {},
              sightingsByDiveId: const {},
              checklistItems: const [],
              today: DateTime(2026, 3, 13),
            ),
          ),
          ...prepareOverrides(),
        ],
      );
      await tester.tap(find.byKey(TripDayPicker.dayTileKey(2)));
      await tester.pump();

      await tester.tap(find.byKey(TripStoryDayPlan.fromTripNotesKey));
      await tester.pumpAndSettle();

      expect(find.byType(TripPrepareOverview), findsOneWidget);
      final notes = find.text('Wreck dive at dawn');
      expect(notes, findsOneWidget);
      final screen = Offset.zero & const Size(800, 700);
      expect(screen.contains(tester.getCenter(notes)), isTrue);
    });
  });
}
