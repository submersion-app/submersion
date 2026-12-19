import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/widgets/dense_buddy_list_tile.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/compact_dive_center_list_tile.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dense_dive_center_list_tile.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/dense_site_list_tile.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/widgets/dense_equipment_list_tile.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/widgets/compact_trip_list_tile.dart';
import 'package:submersion/features/trips/presentation/widgets/dense_trip_list_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/mock_providers.dart';

/// Every compact and dense row announces the open record as selected, as
/// the detailed cards and the compact site and buddy rows do (issue #5542):
/// the frame is shared, so the flag is too.
void main() {
  final at = DateTime(2026, 1, 1);
  final trip = TripWithStats(
    trip: Trip(
      id: 't1',
      name: 'Red Sea week',
      startDate: at,
      endDate: at.add(const Duration(days: 7)),
      createdAt: at,
      updatedAt: at,
    ),
  );
  final center = DiveCenter(
    id: 'c1',
    name: 'Blue Ocean',
    createdAt: at,
    updatedAt: at,
  );
  final summary = DiveSummary(
    id: 'd1',
    diveNumber: 214,
    dateTime: DateTime(2026, 11, 14, 9, 10),
    maxDepth: 24.3,
    runtime: const Duration(minutes: 52),
    siteName: 'Ras Mohammed',
    sortTimestamp: 1,
  );

  Widget dive(ListViewMode mode) => DiveListItem(
    summary: summary,
    diveNumber: 214,
    viewMode: mode,
    isHighlighted: true,
    diveTypeLabelResolver: (id) => id,
    diveTypeShortLabelResolver: (id) => id,
    diveTypeListVisibilityPredicate: (_) => true,
    diveTypeIdOrder: (ids) => ids.toList(),
    onTap: () {},
  );

  final rows = <(String, Widget, String)>[
    (
      'compact trip',
      CompactTripListTile(tripWithStats: trip, isSelected: true, onTap: () {}),
      'Red Sea week',
    ),
    (
      'dense trip',
      DenseTripListTile(tripWithStats: trip, isSelected: true, onTap: () {}),
      'Red Sea week',
    ),
    (
      'dense buddy',
      DenseBuddyListTile(
        buddy: Buddy(id: 'b1', name: 'Dana', createdAt: at, updatedAt: at),
        isHighlighted: true,
        onTap: () {},
      ),
      'Dana',
    ),
    (
      'dense site',
      DenseSiteListTile(
        name: 'Ras Mohammed',
        diveCount: 3,
        isHighlighted: true,
        onTap: () {},
      ),
      'Ras Mohammed',
    ),
    (
      'compact dive center',
      CompactDiveCenterListTile(
        center: center,
        diveCount: 2,
        isSelected: true,
        onTap: () {},
      ),
      'Blue Ocean',
    ),
    (
      'dense dive center',
      DenseDiveCenterListTile(
        center: center,
        diveCount: 2,
        isSelected: true,
        onTap: () {},
      ),
      'Blue Ocean',
    ),
    (
      'dense equipment',
      DenseEquipmentListTile(
        item: const EquipmentItem(
          id: 'e1',
          name: 'Apeks XTX50',
          type: EquipmentType.regulator,
        ),
        isSelected: true,
        onTap: () {},
      ),
      'Apeks XTX50',
    ),
    ('compact dive', dive(ListViewMode.compact), 'Ras Mohammed'),
    ('detailed dive', dive(ListViewMode.detailed), 'Ras Mohammed'),
  ];

  for (final (name, row, label) in rows) {
    testWidgets('a $name row announces the open record as selected', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        ProviderScope(
          overrides: (await getBaseOverrides()).cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: row)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp(label)).first),
        isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
      );
      semantics.dispose();
    });
  }
}
