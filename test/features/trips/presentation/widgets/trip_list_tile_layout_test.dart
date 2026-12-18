import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_photo_background.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_card_map.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_list_content.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

import '../../../../helpers/test_app.dart';
import '../../../../helpers/record_chevron_expectations.dart';

/// The tile's subtree watches [settingsProvider]; the real notifier reaches for
/// SharedPreferences, so stand in with a fixed [AppSettings].
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _trip = TripWithStats(
  trip: Trip(
    id: 'trip-1',
    name: 'Red Sea Explorer',
    startDate: DateTime(2025, 6, 1),
    endDate: DateTime(2025, 6, 8),
    tripType: TripType.liveaboard,
    createdAt: DateTime(2025, 6, 1),
    updatedAt: DateTime(2025, 6, 1),
  ),
  diveCount: 123,
  totalRuntime: 7 * 24 * 3600,
);

void main() {
  // Selection mode puts the checkbox ahead of the trip avatar rather than in
  // its place (issue #1717), so the subtitle loses 40px. The dive count and
  // runtime line must still fit a phone-width tile.
  for (final selecting in [false, true]) {
    testWidgets('fits a phone-width tile '
        '${selecting ? 'in' : 'outside'} selection mode', (tester) async {
      tester.view.physicalSize = const Size(353, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: TripListTile(
            tripWithStats: _trip,
            isSelectionMode: selecting,
            onCheckChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(Checkbox), selecting ? findsOneWidget : findsNothing);
    });
  }

  // The chevron sits as far from the right edge as the avatar sits from the
  // left, centred on the card like the other lists' chevrons (#4639).
  testWidgets('chevron mirrors the start padding and is centred', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: TripListTile(tripWithStats: _trip, onCheckChanged: (_) {}),
      ),
    );
    await tester.pumpAndSettle();

    final card = recordCardBounds(tester);
    expectChevronAtEndPadding(
      tester,
      bounds: card,
      padding: kRecordCardDetailedPadding,
    );
    expect(
      tester.getRect(find.byType(CircleAvatar)).left - card.left,
      kRecordCardDetailedPadding,
    );
    expect(
      tester.getRect(find.byType(RecordListChevron)).center.dy,
      closeTo(card.center.dy, 0.5),
    );
  });

  // Upcoming trips carry a stripe on the card's leading edge (#5384).
  group('upcoming stripe', () {
    Future<void> pump(
      WidgetTester tester, {
      bool? isUpcoming,
      bool isSelected = false,
    }) => tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: isUpcoming == null
            ? TripListTile(tripWithStats: _trip, onTap: () {})
            : TripListTile(
                tripWithStats: _trip,
                isUpcoming: isUpcoming,
                isSelected: isSelected,
                onTap: () {},
              ),
      ),
    );

    testWidgets('an upcoming trip carries the stripe', (tester) async {
      await pump(tester, isUpcoming: true);
      expect(find.byKey(upcomingTripStripeKey), findsOneWidget);
    });

    testWidgets('a tile is not upcoming by default', (tester) async {
      await pump(tester);
      expect(find.byKey(upcomingTripStripeKey), findsNothing);
    });

    testWidgets('a selected upcoming trip keeps both fill and stripe', (
      tester,
    ) async {
      await pump(tester, isUpcoming: true, isSelected: true);
      expect(find.byKey(upcomingTripStripeKey), findsOneWidget);
      final scheme = Theme.of(
        tester.element(find.byType(TripListTile)),
      ).colorScheme;
      expect(
        tester.widget<Card>(find.byType(Card)).color,
        scheme.primaryContainer.withValues(alpha: 0.5),
      );
    });
    testWidgets('only an upcoming card clips; a past one keeps the theme '
        'default', (tester) async {
      await pump(tester, isUpcoming: true);
      expect(
        tester.widget<Card>(find.byType(Card)).clipBehavior,
        Clip.antiAlias,
      );
      await pump(tester);
      expect(tester.widget<Card>(find.byType(Card)).clipBehavior, isNull);
    });
  });

  testWidgets('shows the subtitle and tints the avatar with the trips accent', (
    tester,
  ) async {
    final trip = _trip.trip.copyWith(liveaboardName: 'MV Golden Dolphin');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          accentListIconsProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(extensions: const [FeatureAccentColors.light]),
          home: Scaffold(
            body: TripListTile(
              tripWithStats: TripWithStats(trip: trip),
              isUpcoming: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MV Golden Dolphin'), findsOneWidget);
    final accent = FeatureAccentColors.light.of('trips')!;
    expect(
      tester.widget<CircleAvatar>(find.byType(CircleAvatar)).backgroundColor,
      accent.withValues(alpha: 0.15),
    );
  });

  group('cover photo (issue #2023)', () {
    Future<void> pump(
      WidgetTester tester, {
      CardPhoto? cover,
      bool isSelected = false,
    }) => tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          coverCardPhotoProvider.overrideWith((ref, key) => cover),
          mediaByIdProvider.overrideWith((ref, id) async => null),
        ],
        child: TripListTile(
          tripWithStats: _trip,
          isSelected: isSelected,
          onTap: () {},
        ),
      ),
    );

    testWidgets('a cover draws the photo background', (tester) async {
      await pump(tester, cover: const CardPhoto(mediaId: 'c1'));
      await tester.pump();
      expect(find.byType(DiveCardPhotoBackground), findsOneWidget);
    });

    testWidgets('no cover keeps the card as before', (tester) async {
      await pump(tester);
      await tester.pump();
      expect(find.byType(DiveCardPhotoBackground), findsNothing);
    });

    testWidgets('a selected card shows no cover', (tester) async {
      await pump(
        tester,
        cover: const CardPhoto(mediaId: 'c1'),
        isSelected: true,
      );
      await tester.pump();
      expect(find.byType(DiveCardPhotoBackground), findsNothing);
    });
  });

  group('card map (issue #5886)', () {
    const point = TripMapPoint(
      tripId: 'trip-1',
      latitude: 27.2,
      longitude: 33.8,
      kind: TripMapPointKind.diveSite,
      label: 'Ras Mohammed',
      siteId: 's1',
    );

    Future<void> pump(
      WidgetTester tester, {
      List<TripMapPoint> points = const [point],
      CardPhoto? cover,
      bool selecting = false,
    }) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            coverCardPhotoProvider.overrideWith((ref, key) => cover),
            mediaByIdProvider.overrideWith((ref, id) async => null),
            tripMapPointsProvider.overrideWith(
              (ref) async => {if (points.isNotEmpty) 'trip-1': points},
            ),
          ],
          child: TripListTile(
            tripWithStats: _trip,
            isSelectionMode: selecting,
            onCheckChanged: (_) {},
            onTap: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a detailed card with points leads with its map', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byType(TripCardMap), findsOneWidget);
      expect(find.byIcon(Icons.sailing), findsNothing);
    });

    testWidgets('a card with no points keeps its icon', (tester) async {
      await pump(tester, points: const []);
      expect(find.byType(TripCardMap), findsNothing);
      expect(find.byIcon(Icons.sailing), findsOneWidget);
    });

    testWidgets('a card with a cover keeps its cover and its icon', (
      tester,
    ) async {
      await pump(tester, cover: const CardPhoto(mediaId: 'c1'));
      expect(find.byType(DiveCardPhotoBackground), findsOneWidget);
      expect(find.byType(TripCardMap), findsNothing);
      expect(find.byIcon(Icons.sailing), findsOneWidget);
    });

    testWidgets('in selection mode the card keeps its checkbox and icon', (
      tester,
    ) async {
      await pump(tester, selecting: true);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(find.byType(TripCardMap), findsNothing);
      expect(find.byIcon(Icons.sailing), findsOneWidget);
    });
  });
}
