import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/database/database.dart'
    hide EquipmentSet, EquipmentSetGeofence;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set_geofence.dart';
import 'package:submersion/features/equipment/presentation/pages/equipment_set_detail_page.dart';
import 'package:submersion/features/equipment/presentation/widgets/geofences_overview_map.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Detail-page coverage backed by a real database so the "Set as default"
/// menu action drives the notifier, and so the geofence section renders live
/// rows rather than an override stub.
void main() {
  late EquipmentSetRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    repo = EquipmentSetRepository();
    final db = DatabaseService.instance.database;
    final t = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'd1',
            name: 'd1',
            createdAt: t,
            updatedAt: t,
          ),
        );
    await repo.createSet(
      EquipmentSet(
        id: 'a',
        diverId: 'd1',
        name: 'Cold Water',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
  });
  tearDown(tearDownTestDatabase);

  Future<Widget> page() async {
    final overrides = await getBaseOverrides();
    overrides.add(
      validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
    );
    final router = GoRouter(
      initialLocation: '/detail',
      routes: [
        GoRoute(
          path: '/detail',
          builder: (_, _) => const EquipmentSetDetailPage(setId: 'a'),
        ),
      ],
    );
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        routerConfig: router,
        // The assertions read English labels.
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    );
  }

  testWidgets('renders live geofence rows for the set', (tester) async {
    await repo.addGeofence(
      EquipmentSetGeofence(
        id: 'g1',
        setId: 'a',
        label: 'Monterey',
        latitude: 36.62,
        longitude: -121.9,
        radiusMeters: 20000,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await tester.pumpWidget(await page());
    await tester.pumpAndSettle();

    expect(find.text('Monterey'), findsOneWidget);
  });

  EquipmentSetGeofence fence(String id, String label, double radius) =>
      EquipmentSetGeofence(
        id: id,
        setId: 'a',
        label: label,
        latitude: 36.62,
        longitude: -121.9,
        radiusMeters: radius,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

  testWidgets('maps every fence circle and shows each radius (issue #5380)', (
    tester,
  ) async {
    await repo.addGeofence(fence('g1', 'Monterey', 20000));
    await repo.addGeofence(fence('g2', 'California', 500000));

    await tester.pumpWidget(await page());
    await tester.pumpAndSettle();

    expect(find.byType(GeofencesOverviewMap), findsOneWidget);
    final circles = tester
        .widget<CircleLayer>(find.byType(CircleLayer))
        .circles;
    expect([
      for (final c in circles) c.radius,
    ], unorderedEquals([20000, 500000]));
    expect(circles.every((c) => c.useRadiusInMeter), isTrue);
    expect(find.textContaining('Radius:'), findsNWidgets(2));
    // A locked map in a scrolling page passes trackpad scrolls through.
    expect(
      find.ancestor(
        of: find.byType(FlutterMap),
        matching: find.byType(LockedMapScrollPassthrough),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a set with no fences shows no map', (tester) async {
    await tester.pumpWidget(await page());
    await tester.pumpAndSettle();

    expect(find.text('No geofences'), findsOneWidget);
    expect(find.byType(GeofencesOverviewMap), findsNothing);
  });
}
