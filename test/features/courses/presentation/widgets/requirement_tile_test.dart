import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/courses/domain/entities/course_progress.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';
import 'package:submersion/features/courses/presentation/editing/course_requirements_sitting.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/courses/presentation/widgets/credit_dive_picker_sheet.dart';
import 'package:submersion/features/courses/presentation/widgets/requirement_tile.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// Records the dives the tile credits; the picker opens as the sitting's
/// actions open it ([HeldRequirementActions.credit]).
class _RecordingActions extends Fake implements RequirementActions {
  final linked = <(String, String)>[];

  @override
  Future<void> credit(
    BuildContext context,
    CourseRequirement requirement,
    RequirementDiveSummary? suggestion,
  ) async {
    final dive =
        suggestion ??
        await showCreditDivePickerSheet(
          context,
          courseId: requirement.courseId,
        );
    if (dive != null) linked.add((requirement.id, dive.diveId));
  }
}

/// Makes [id] the diver whose logbook the app shows.
Override activeDiver(String id) => currentDiverIdProvider.overrideWith(
  (ref) => MockCurrentDiverIdNotifier()..setCurrentDiver(id),
);

void main() {
  const name = 'Deep adventure dive';

  final oldDive = RequirementDiveSummary(
    diveId: 'old',
    diveNumber: 7,
    dateTime: DateTime.utc(2009, 6, 3, 10),
    siteName: 'Blue Hole',
  );

  CourseRequirementProgress progressWith({
    int targetCount = 1,
    List<RequirementDiveSummary> linkedDives = const [],
  }) {
    final now = DateTime(2009);
    return CourseRequirementProgress(
      requirement: CourseRequirement(
        id: 'req-1',
        courseId: 'course-1',
        name: name,
        kind: RequirementKind.dive,
        targetCount: targetCount,
        createdAt: now,
        updatedAt: now,
      ),
      linkedDives: linkedDives,
    );
  }

  /// Pumps the tile and expands it, where its dive actions live.
  Future<_RecordingActions> pumpTile(
    WidgetTester tester, {
    required CourseRequirementProgress progress,
    List<RequirementDiveSummary> suggestions = const [],
    List<RequirementDiveSummary> creditable = const [],
  }) async {
    final actions = _RecordingActions();

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          suggestedDivesProvider.overrideWith(
            (ref, courseId) async => suggestions,
          ),
          creditableDivesProvider.overrideWith(
            (ref, courseId) async => creditable,
          ),
        ],
        child: SingleChildScrollView(
          child: RequirementTile(
            progress: progress,
            suggestions: suggestions,
            actions: actions,
          ),
        ),
      ),
    );
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();

    return actions;
  }

  testWidgets('a requirement with no suggestions can still choose a dive', (
    tester,
  ) async {
    final repository = await pumpTile(
      tester,
      progress: progressWith(),
      creditable: [oldDive],
    );

    expect(find.text('Suggested dives'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Choose dive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#7 · Blue Hole'));
    await tester.pumpAndSettle();

    expect(repository.linked, [('req-1', 'old')]);
  });

  testWidgets('dismissing the picker credits nothing', (tester) async {
    final repository = await pumpTile(
      tester,
      progress: progressWith(),
      creditable: [oldDive],
    );

    await tester.tap(find.widgetWithText(TextButton, 'Choose dive'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(repository.linked, isEmpty);
  });

  testWidgets('a satisfied requirement stops offering dives', (tester) async {
    await pumpTile(
      tester,
      progress: progressWith(linkedDives: [oldDive]),
      suggestions: [oldDive],
    );

    expect(find.text('Choose dive'), findsNothing);
    expect(find.text('Suggested dives'), findsNothing);
  });

  testWidgets('a dive from another year is labelled with its year', (
    tester,
  ) async {
    await pumpTile(
      tester,
      progress: progressWith(targetCount: 2),
      suggestions: [oldDive],
    );

    expect(
      find.descendant(
        of: find.byType(ActionChip),
        matching: find.textContaining('2009'),
      ),
      findsOneWidget,
    );
  });

  group('a requirement counted from the logbook', () {
    CourseRequirementProgress derived(
      RequirementKind kind, {
      required int targetCount,
      required int derivedAmount,
      String? queryJson,
    }) {
      final now = DateTime(2026);
      return CourseRequirementProgress(
        requirement: CourseRequirement(
          id: 'req-derived',
          courseId: 'course-1',
          name: 'Logbook requirement',
          kind: kind,
          targetCount: targetCount,
          queryJson: queryJson,
          createdAt: now,
          updatedAt: now,
        ),
        linkedDives: const [],
        derivedAmount: derivedAmount,
      );
    }

    Future<void> pumpDerived(
      WidgetTester tester,
      CourseRequirementProgress progress, {
      Locale locale = const Locale('en'),
      RequirementActions? actions,
    }) async {
      await tester.pumpWidget(
        testApp(
          locale: locale,
          child: RequirementTile(
            progress: progress,
            suggestions: const [],
            actions: actions,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('CCR hours show tenths of an hour and tick once met', (
      tester,
    ) async {
      await pumpDerived(
        tester,
        derived(RequirementKind.ccrHours, targetCount: 2, derivedAmount: 150),
      );

      expect(find.text('2.5 of 2 hours'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('CCR hours just short of the target never round up to it', (
      tester,
    ) async {
      // 119 minutes is 1.98 hours: shown as 1.9, not 2.0, while unmet.
      await pumpDerived(
        tester,
        derived(RequirementKind.ccrHours, targetCount: 2, derivedAmount: 119),
      );

      expect(find.text('1.9 of 2 hours'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
    });

    testWidgets('CCR hours use the locale decimal separator', (tester) async {
      await pumpDerived(
        tester,
        derived(RequirementKind.ccrHours, targetCount: 2, derivedAmount: 150),
        locale: const Locale('de'),
      );

      expect(find.text('2,5 von 2 Stunden'), findsOneWidget);
    });

    testWidgets('a dive search counts its matching dives', (tester) async {
      await pumpDerived(
        tester,
        derived(RequirementKind.diveQuery, targetCount: 5, derivedAmount: 3),
      );

      expect(find.text('3 of 5 matching dives'), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
      // Nothing to credit or tick on a logbook-counted requirement.
      expect(find.text('Choose dive'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('the progress is announced once', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDerived(
        tester,
        derived(RequirementKind.diveQuery, targetCount: 5, derivedAmount: 3),
      );
      final label = tester
          .getSemantics(find.text('3 of 5 matching dives'))
          .label;
      expect('3 of 5 matching dives'.allMatches(label), hasLength(1));
      semantics.dispose();
    });

    for (final own in [true, false]) {
      testWidgets(
        own
            ? 'a count on the active diver\'s course opens the dive list'
            : 'a count on another diver\'s course is plain text',
        (tester) async {
          final query = ConditionNode(
            FieldPath(['depth']),
            QueryOp.gt,
            const NumberValue(30, null),
          );
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => Scaffold(
                  body: RequirementTile(
                    progress: derived(
                      RequirementKind.diveQuery,
                      targetCount: 1,
                      derivedAmount: 1,
                      queryJson: jsonEncode(queryNodeToJson(query)),
                    ),
                    suggestions: const [],
                    diverId: 'course-owner',
                  ),
                ),
              ),
              GoRoute(
                path: '/dives',
                builder: (_, _) => const Scaffold(body: Text('Dive list')),
              ),
            ],
          );
          addTearDown(router.dispose);

          await tester.pumpWidget(
            testAppRouter(
              router: router,
              overrides: [activeDiver(own ? 'course-owner' : 'someone-else')],
              locale: const Locale('en'),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byIcon(Icons.chevron_right),
            own ? findsOneWidget : findsNothing,
          );
          await tester.tap(find.text('1 of 1 matching dives'));
          await tester.pumpAndSettle();

          expect(find.text('Dive list'), own ? findsOneWidget : findsNothing);
        },
      );
    }

    for (final hours in [false, true]) {
      testWidgets(
        'tapping ${hours ? "unit hours" : "dive count"} lists only contributing dives',
        (tester) async {
          final item = await tester.runAsync(() async {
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
              if (hours) 'tank',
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
                  id == 'bottom' ? null : 5400,
                ],
              );
              if (id == 'tank') {
                await db.customStatement(
                  "INSERT INTO dive_tanks (id,dive_id,equipment_id) VALUES ('t',?,'unit')",
                  [id],
                );
              } else if (id != 'different') {
                await db.customStatement(
                  "INSERT INTO dive_equipment (dive_id,equipment_id) VALUES (?,'unit')",
                  [id],
                );
              }
            }
            final repo = CourseRequirementRepository();
            await repo.createRequirement(
              courseId: 'c',
              name: 'Prerequisite',
              kind: hours
                  ? RequirementKind.ccrHours
                  : RequirementKind.diveQuery,
              equipmentId: hours ? 'unit' : null,
              targetCount: 2,
              queryJson: hours
                  ? null
                  : jsonEncode(
                      queryNodeToJson(
                        ConditionNode(
                          FieldPath(['depth']),
                          QueryOp.gt,
                          const NumberValue(30, QueryUnit.m),
                        ),
                      ),
                    ),
            );
            return (await repo.getCourseProgress('c')).requirements.single;
          });
          expect(item!.derivedAmount, hours ? 180 : 1);
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => Scaffold(
                  body: RequirementTile(
                    progress: item,
                    suggestions: const [],
                    diverId: 'd',
                  ),
                ),
              ),
              GoRoute(
                path: '/dives',
                builder: (_, _) => const Scaffold(body: Text('Filtered dives')),
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            testAppRouter(
              router: router,
              overrides: [activeDiver('d')],
              locale: const Locale('en'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(hours ? '3.0 of 2 hours' : '1 of 2 matching dives'),
          );
          await tester.pumpAndSettle();
          final filter = ProviderScope.containerOf(
            tester.element(find.text('Filtered dives')),
          ).read(diveFilterProvider);
          final dives = await tester.runAsync(
            () =>
                DiveRepository().getDiveSummaries(diverId: 'd', filter: filter),
          );
          expect(
            dives!.map((d) => d.id),
            unorderedEquals(['hit', if (hours) 'tank']),
          );
        },
      );
    }

    test('a checklist has no dive-list filter', () {
      expect(
        diveFilterForCourseRequirement(
          derived(
            RequirementKind.checklist,
            targetCount: 1,
            derivedAmount: 0,
          ).requirement,
        ),
        isNull,
      );
    });

    testWidgets('the menu appears only while the card is being edited', (
      tester,
    ) async {
      final progress = derived(
        RequirementKind.diveQuery,
        targetCount: 5,
        derivedAmount: 5,
      );
      await pumpDerived(tester, progress);
      expect(find.byType(RequirementMenuButton), findsNothing);

      await pumpDerived(tester, progress, actions: _RecordingActions());
      expect(find.byType(RequirementMenuButton), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });
  });

  group('tapping a credited dive opens the dive', () {
    /// Pumps the tile under a router with a stand-in dive page, expands it
    /// and taps the credited dive, found by its dive number.
    Future<void> tapCreditedDive(
      WidgetTester tester, {
      RequirementActions? actions,
    }) async {
      final progress = progressWith(linkedDives: [oldDive]);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: SingleChildScrollView(
                child: RequirementTile(
                  progress: progress,
                  suggestions: const [],
                  actions: actions,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/dives/:diveId',
            name: 'diveDetail',
            builder: (context, state) => Scaffold(
              body: Text('Dive detail ${state.pathParameters['diveId']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        testAppRouter(router: router, locale: const Locale('en')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('#7'));
      await tester.pumpAndSettle();
    }

    testWidgets('on a locked page', (tester) async {
      await tapCreditedDive(tester);

      expect(find.text('Dive detail old'), findsOneWidget);
    });

    testWidgets('while the card is open', (tester) async {
      await tapCreditedDive(tester, actions: _RecordingActions());

      expect(find.text('Dive detail old'), findsOneWidget);
    });
  });
}
