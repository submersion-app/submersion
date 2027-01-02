import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/database/database.dart' hide Dive, Diver;
import 'package:submersion/features/dive_log/data/services/dive_move_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_detail_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_move_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/unlock_for_operation.dart';

void main() {
  late AppDatabase db;
  const diveId = 'detail-move-dive';
  final dive = Dive(
    id: diveId,
    diverId: 'from',
    dateTime: DateTime(2024, 6, 1),
  );

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(tearDownTestDatabase);

  testWidgets('detail overflow moves the dive and refreshes the page', (
    tester,
  ) async {
    final move = _DetailMoveService(db);
    final router = GoRouter(
      initialLocation: '/detail',
      routes: [
        GoRoute(
          path: '/detail',
          builder: (context, state) => const DiveDetailPage(diveId: diveId),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          diveProvider(diveId).overrideWith((ref) async => dive),
          diveDataSourcesProvider(diveId).overrideWith((ref) async => const []),
          allDiversProvider.overrideWith(
            (ref) async => [
              Diver(
                id: 'to',
                name: 'Target diver',
                createdAt: DateTime(2020),
                updatedAt: DateTime(2020),
              ),
            ],
          ),
          diveMoveServiceProvider.overrideWithValue(move),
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
    await unlockForOperation(tester);
    await tester.tap(find.byIcon(Icons.more_vert).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer to...'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Target diver'));
    await tester.pumpAndSettle();

    expect(move.movedIds, [diveId]);
  });
}

class _DetailMoveService extends DiveMoveService {
  _DetailMoveService(AppDatabase db) : super(database: db);

  List<String>? movedIds;

  @override
  Future<DiveMoveAssessment> assess({
    required List<String> diveIds,
    required String toDiverId,
  }) async => DiveMoveAssessment(
    diveIds: diveIds,
    fromDiverId: 'from',
    toDiverId: toDiverId,
    conflicts: const [],
  );

  @override
  Future<DiveMoveResult> move({
    required DiveMoveAssessment assessment,
    required Map<String, DiveMoveResolution> resolutions,
  }) async {
    movedIds = assessment.diveIds;
    return DiveMoveResult(movedDiveCount: assessment.diveIds.length);
  }
}
