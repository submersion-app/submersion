import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

/// What the cost sheets' tests share (issue #5959).
final costTrip = Trip(
  id: 't1',
  name: 'Bonaire',
  startDate: DateTime(2026, 11, 2),
  endDate: DateTime(2026, 11, 9),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

TripCost costLine({
  String id = 'boats',
  String description = '2-Tank Boat Dive',
  PriceKind kind = PriceKind.divePackage,
  double quantity = 4,
  double unitAmount = 121.8,
  TripCostStatus status = TripCostStatus.paid,
  int? divesEach = 2,
  List<String> dives = const [],
  String? center = 'c1',
  String? courseId,
  String? sourcePriceId,
}) => TripCost(
  id: id,
  tripId: 't1',
  diverId: 'd1',
  diveCenterId: center,
  sourcePriceId: sourcePriceId,
  kind: kind,
  description: description,
  quantity: quantity,
  unitAmount: unitAmount,
  currency: 'USD',
  status: status,
  divesEach: divesEach,
  courseId: courseId,
  diveIds: dives,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// The dive [n], numbered and dated by it, at the line's center.
TripCostDive costDive(
  int n, {
  double? cost,
  String? center = 'c1',
  String? site,
}) => TripCostDive(
  id: 'dv$n',
  number: n,
  dateTime: DateTime.utc(2026, 11, 2, 8).add(Duration(hours: n)),
  tripId: 't1',
  siteName: site ?? 'Site $n',
  centerId: center,
  centerName: center == null ? null : 'Blue Ocean',
  cost: cost,
  currency: 'USD',
);

Course costCourse(String id, String name) => Course(
  id: id,
  diverId: 'd1',
  name: name,
  agency: 'padi',
  startDate: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// Pumps a button and taps it, so [open] runs with a context.
Future<void> openCostSheet(
  WidgetTester tester,
  void Function(BuildContext context) open, {
  Size size = const Size(800, 1400),
  List<DiveCenterPrice> prices = const [],
  List<Course> courses = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        allDiveCentersProvider.overrideWith(
          (ref) async => [
            DiveCenter(
              id: 'c1',
              name: 'Blue Ocean',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ],
        ),
        diveCenterPricesProvider('c1').overrideWith((ref) async => prices),
        allCoursesProvider.overrideWith((ref) async => courses),
      ].cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}
