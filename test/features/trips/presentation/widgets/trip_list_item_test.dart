import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_list_item.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

final _now = DateTime(2026);

TripWithStats _trip({String? liveaboardName}) => TripWithStats(
  trip: Trip(
    id: 't1',
    name: 'Red Sea liveaboard',
    startDate: DateTime(2026, 11, 10),
    endDate: DateTime(2026, 11, 17),
    tripType: liveaboardName == null ? TripType.shore : TripType.liveaboard,
    liveaboardName: liveaboardName,
    createdAt: _now,
    updatedAt: _now,
  ),
  diveCount: 18,
  totalRuntime: 18 * 52 * 60,
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    testApp(
      overrides: await getBaseOverrides(),
      locale: const Locale('en'),
      child: child,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
    group('${mode.name} row', () {
      testWidgets('renders through EntityListItem with the dive count', (
        tester,
      ) async {
        await _pump(tester, TripListItem(tripWithStats: _trip(), mode: mode));
        final item = tester.widget<EntityListItem>(find.byType(EntityListItem));
        expect(item.mode, mode);
        expect(item.featureId, 'trips');
        expect(find.text('18 dives'), findsOneWidget);
      });

      testWidgets('an upcoming trip keeps its stripe', (tester) async {
        await _pump(
          tester,
          TripListItem(tripWithStats: _trip(), mode: mode, isUpcoming: true),
        );
        expect(find.byKey(upcomingTripStripeKey), findsOneWidget);
      });

      testWidgets('the stripe takes primary on a tinted row', (tester) async {
        await _pump(
          tester,
          TripListItem(
            tripWithStats: _trip(),
            mode: mode,
            isUpcoming: true,
            isSelected: true,
          ),
        );
        final stripe = tester.widget<UpcomingTripStripe>(
          find.byType(UpcomingTripStripe),
        );
        expect(stripe.onFill, isTrue);
      });
    });
  }

  testWidgets('a liveaboard named like its trip shows the name once', (
    tester,
  ) async {
    await _pump(
      tester,
      TripListItem(tripWithStats: _trip(liveaboardName: 'Red Sea liveaboard')),
    );
    expect(find.text('Red Sea liveaboard'), findsOneWidget);
  });

  testWidgets('a liveaboard with its own name shows it under the dates', (
    tester,
  ) async {
    await _pump(
      tester,
      TripListItem(tripWithStats: _trip(liveaboardName: 'MV Blue Force')),
    );
    expect(find.textContaining('MV Blue Force'), findsOneWidget);
  });

  testWidgets('the nesting note joins the stats', (tester) async {
    await _pump(
      tester,
      TripListItem(tripWithStats: _trip(), nestingNote: '2 side trips'),
    );
    expect(find.text('2 side trips'), findsOneWidget);
  });

  testWidgets('a compact row keeps the nesting note', (tester) async {
    await _pump(
      tester,
      TripListItem(
        tripWithStats: _trip(),
        nestingNote: '2 side trips',
        mode: ListViewMode.compact,
      ),
    );
    expect(find.text('2 side trips'), findsOneWidget);
  });
}
