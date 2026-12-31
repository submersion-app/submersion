import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/courses/presentation/widgets/requirement_tile.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_list_count_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_scrubber_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_summary_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_content.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/refine_count_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart'
    show diveListViewModeProvider;

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

void main() {
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  bool numberingEnabled() => find
      .byType(PopupMenuButton<String>)
      .evaluate()
      .expand((e) => (e.widget as PopupMenuButton<String>).itemBuilder(e))
      .whereType<PopupMenuItem<String>>()
      .where((item) => item.value == 'numbering')
      .single
      .enabled;

  for (final mode in [ListViewMode.detailed, ListViewMode.table]) {
    testWidgets('desktop $mode numbering is disabled only in the course list', (
      tester,
    ) async {
      await setUpTestDatabase();
      addTearDown(tearDownTestDatabase);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const DiveListPage())],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        testAppRouter(
          router: router,
          overrides: [
            ...await getBaseOverrides(),
            diveListViewModeProvider.overrideWith((ref) => mode),
          ],
          locale: const Locale('en'),
        ),
      );
      await settle(tester);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(DiveListPage)),
      );
      if (mode == ListViewMode.detailed) {
        expect(
          tester
              .widget<DiveListContent>(find.byType(DiveListContent))
              .showAppBar,
          isFalse,
        );
      }
      expect(numberingEnabled(), isTrue);
      c.read(pushedDiveOwnerProvider.notifier).state = 'owner';
      await settle(tester);
      expect(numberingEnabled(), isFalse);
    });
  }

  for (final (hours, service) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'tapping ${hours
          ? "unit hours"
          : service
          ? "overdue gear"
          : "dive count"} follows the course owner and restores the logbook on Back',
      (tester) async {
        final db = await setUpTestDatabase();
        addTearDown(tearDownTestDatabase);
        await db.customStatement(
          "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('d','D',1,1),('other','Other',1,1)",
        );
        await db.customStatement(
          "INSERT INTO courses (id,diver_id,name,agency,start_date,created_at,updated_at) VALUES ('c','d','Course','padi',1,1,1)",
        );
        await db.customStatement(
          "INSERT INTO equipment (id,name,type,created_at,updated_at) VALUES ('unit','Unit','rebreather',1,1)",
        );
        for (final id in [
          'hit',
          'fallback',
          'zero',
          if (!hours)
            for (var i = 1; i <= 51; i++) 'deep$i',
          'planned',
          'draft',
          'other',
          'oc',
          'different',
          'bottom',
        ]) {
          await db.customStatement(
            'INSERT INTO dives (id,diver_id,dive_date_time,dive_mode,max_depth,is_planned,is_draft,runtime,bottom_time,created_at,updated_at) '
            'VALUES (?,?,1000,?,?,?,?,?,7200,1,1)',
            [
              id,
              id == 'other' ? 'other' : 'd',
              id == 'oc' ? 'oc' : 'ccr',
              ['oc', 'different', 'bottom'].contains(id) ? 10 : 40,
              id == 'planned' ? 1 : 0,
              id == 'draft' ? 1 : 0,
              id == 'zero'
                  ? 0
                  : (id == 'bottom' || id == 'fallback')
                  ? null
                  : 35,
            ],
          );
          if (id != 'different') {
            await db.customStatement(
              "INSERT INTO dive_equipment (dive_id,equipment_id) VALUES (?,'unit')",
              [id],
            );
          }
        }
        await db.customStatement(
          "UPDATE dives SET entry_time=1000,exit_time=36000 WHERE id='fallback'",
        );
        if (service) {
          await db.customStatement(
            "INSERT INTO equipment (id,name,type,diver_id,created_at,updated_at) VALUES ('reg','Reg','regulator','d',1,1)",
          );
          await db.customStatement(
            "INSERT INTO service_schedules(id,equipment_id,service_kind_id,interval_days,anchor_date,created_at,updated_at) VALUES ('sch-reg','reg','regulator-service',30,1,1,1)",
          );
          await db.customStatement(
            "INSERT INTO dive_equipment (dive_id,equipment_id) SELECT id,'reg' FROM dives WHERE diver_id='d' AND max_depth>30",
          );
        }
        final repo = CourseRequirementRepository();
        await repo.createRequirement(
          courseId: 'c',
          name: 'Prerequisite',
          kind: hours ? RequirementKind.ccrHours : RequirementKind.diveQuery,
          equipmentId: hours ? 'unit' : null,
          targetCount: 2,
          queryJson: hours
              ? null
              : jsonEncode(
                  queryNodeToJson(
                    service
                        ? ConditionNode(
                            FieldPath(['gear', 'serviceDue']),
                            QueryOp.eq,
                            const EnumValue('overdue'),
                          )
                        : ConditionNode(
                            FieldPath(['depth']),
                            QueryOp.gt,
                            const NumberValue(30, QueryUnit.m),
                          ),
                  ),
                ),
        );
        final scope = ProviderContainer(overrides: await getBaseOverrides());
        addTearDown(scope.dispose);
        (scope.read(currentDiverIdProvider.notifier)
                    as MockCurrentDiverIdNotifier)
                .state =
            'other';
        final item = (await scope.read(
          courseProgressProvider('c').future,
        )).requirements.single;

        // The two 35-second dives contribute one minute together.
        // Zero is a valid depth-query match, but earns no CCR time.
        expect(item.derivedAmount, hours ? 1 : 54);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: RequirementTile(
                  diverId: 'd',
                  progress: item,
                  suggestions: const [],
                ),
              ),
            ),
            GoRoute(
              path: '/dives',
              builder: (_, state) =>
                  DiveListPage(returnTo: state.extra as DiveListReturn?),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          testAppRouter(
            router: router,
            overrides: await getBaseOverrides(),
            locale: const Locale('en'),
          ),
        );
        await settle(tester);
        final c = ProviderScope.containerOf(
          tester.element(find.byType(RequirementTile)),
        );
        (c.read(currentDiverIdProvider.notifier) as MockCurrentDiverIdNotifier)
                .state =
            'other';
        await tester.binding.setSurfaceSize(const Size(400, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const prior = DiveFilterState(siteId: 'prior');
        c.read(diveFilterProvider.notifier).state = prior;
        c.read(highlightedDiveIdProvider.notifier).state = 'previous';
        await tester.tap(
          find.text(hours ? '0.0 of 2 hours' : '54 of 2 matching dives'),
        );
        await settle(tester);
        final local = ProviderScope.containerOf(
          tester.element(find.byType(DiveListContent)),
        );
        final filter = local.read(diveFilterProvider);

        final expected = hours
            ? {'hit', 'fallback'}
            : {
                'hit',
                'fallback',
                'zero',
                for (var i = 1; i <= 51; i++) 'deep$i',
              };
        expect(c.read(currentDiverIdProvider), 'other');

        addTearDown(
          local.listen(queryFilteredDiveIdsProvider(filter), (_, _) {}).close,
        );
        addTearDown(
          local.listen(refineMatchCountProvider(filter), (_, _) {}).close,
        );
        final ids = await local.read(
          queryFilteredDiveIdsProvider(filter).future,
        );
        final keep = local.listen(orderedDiveIdsProvider, (_, _) {});
        addTearDown(keep.close);
        final ordered = await local.read(orderedDiveIdsProvider.future);
        final pager = local.read(paginatedDiveListProvider.notifier);
        await pager.loadFirstPage();
        final first = local.read(paginatedDiveListProvider).requireValue;
        // The list, table count, hydrated rows and detail neighbors
        // independently resolve the owner and the same filter.
        for (
          var i = 0;
          i < 80 && local.read(diveTableCountProvider) == null;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(local.read(diveTableCountProvider)?.shown, expected.length);
        for (
          var i = 0;
          i < 80 && !local.read(allDivesForTableProvider).hasValue;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(
          local
              .read(allDivesForTableProvider)
              .requireValue
              .map((d) => d.id)
              .toSet(),
          expected,
        );
        expect(ids, expected);
        expect(ordered.toSet(), expected);
        expect(first.totalCount, expected.length);
        if (!hours) {
          expect(first.dives.length, 50);
          await pager.loadNextPage();
        }
        expect(
          local
              .read(paginatedDiveListProvider)
              .requireValue
              .dives
              .map((d) => d.id),
          ordered,
        );
        expect(
          local.read(diveNeighborsProvider(ordered.first)).nextId,
          ordered[1],
        );

        expect(
          await local.read(refineMatchCountProvider(filter).future),
          expected.length,
        );
        expect(
          (await local.read(
            diveListScopedStatisticsProvider.future,
          )).totalDives,
          expected.length,
        );
        expect(
          expected,
          contains(
            (await local.read(
              diveListScopedRecordsProvider.future,
            )).deepestDive!.diveId,
          ),
        );
        if (!hours) {
          final index = await local.read(diveScrubberIndexProvider.future);
          expect(index.diverId, 'd');
          expect(index.entries.map((e) => e.id), ordered);
        }
        if (service) {
          // Only the displayed owner's ledger changes. The active diver's
          // materialized service cache stays empty throughout.
          for (final (record, overdue) in [
            (false, false),
            (false, true),
            (true, false),
            (true, true),
          ]) {
            if (record) {
              final now = DateTime.now().millisecondsSinceEpoch;
              await db.customUpdate(
                overdue
                    ? "DELETE FROM service_records WHERE id='svc-reg'"
                    : "INSERT INTO service_records(id,equipment_id,service_category,service_kind_id,service_date,created_at,updated_at) VALUES ('svc-reg','reg','annual','regulator-service',$now,1,1)",
                updates: {db.serviceRecords},
              );
            } else {
              final anchor = overdue
                  ? 1
                  : DateTime.now().millisecondsSinceEpoch;
              await db.customUpdate(
                "UPDATE service_schedules SET anchor_date=$anchor WHERE id='sch-reg'",
                updates: {db.serviceSchedules},
              );
            }
            final matches = overdue ? expected : <String>{};
            for (var i = 0; i < 80; i++) {
              await tester.pump(const Duration(milliseconds: 25));
              if (local.read(paginatedDiveListProvider).value?.totalCount ==
                      matches.length &&
                  local.read(diveTableCountProvider)?.shown == matches.length) {
                break;
              }
            }
            expect(
              await local.read(queryFilteredDiveIdsProvider(filter).future),
              matches,
            );
            expect(
              (await local.read(orderedDiveIdsProvider.future)).toSet(),
              matches,
            );
            expect(
              await local.read(refineMatchCountProvider(filter).future),
              matches.length,
            );
            expect(local.read(diveTableCountProvider)?.shown, matches.length);
            expect(
              local.read(paginatedDiveListProvider).requireValue.totalCount,
              matches.length,
            );
          }
        }
        expect(numberingEnabled(), isFalse);
        router.pop();
        await settle(tester);
        expect(c.read(diveListDiverIdProvider), 'other');
        expect(c.read(diveFilterProvider), prior);
        expect(c.read(highlightedDiveIdProvider), 'previous');
        expect(c.read(pushedDiveOwnerProvider), isNull);
        if (service) {
          // Reverse the profiles. The active diver now owns the overdue
          // regulator, but none of the displayed diver's dives used it.
          (scope.read(currentDiverIdProvider.notifier)
                      as MockCurrentDiverIdNotifier)
                  .state =
              'd';
          scope.read(pushedDiveOwnerProvider.notifier).state = 'other';
          scope.read(diveFilterProvider.notifier).state = filter;
          addTearDown(
            scope.listen(queryFilteredDiveIdsProvider(filter), (_, _) {}).close,
          );
          expect(
            await scope.read(queryFilteredDiveIdsProvider(filter).future),
            isEmpty,
          );
          addTearDown(scope.listen(orderedDiveIdsProvider, (_, _) {}).close);
          expect(await scope.read(orderedDiveIdsProvider.future), isEmpty);
          await scope.read(paginatedDiveListProvider.notifier).loadFirstPage();
          expect(
            scope.read(paginatedDiveListProvider).requireValue.totalCount,
            0,
          );
          await settle(tester);
        }
        expect(c.read(currentDiverIdProvider), 'other');
      },
    );
  }
}
