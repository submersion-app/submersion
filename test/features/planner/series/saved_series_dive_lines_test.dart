import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/utils/saved_plan_rows.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_series_dive_lines.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Each dive's line in the saved plans list links to its entry in the log
/// (issue #3565, phase 2b).
void main() {
  final day = DateTime.utc(2026, 11, 4);

  DivePlanSummary dive(
    String id, {
    String? linkedDiveId,
    bool linkedDiveIsPlanned = false,
    bool linkedDiveExists = true,
    int? linkedDiveNumber,
    int? runtimeSeconds,
    int? printedRuntimeMinutes,
  }) => DivePlanSummary(
    id: id,
    name: 'Reef day',
    updatedAt: day,
    seriesId: 's1',
    linkedDiveId: linkedDiveId,
    linkedDiveIsPlanned: linkedDiveIsPlanned,
    linkedDiveExists: linkedDiveExists,
    linkedDiveNumber: linkedDiveNumber,
    runtimeSeconds: runtimeSeconds,
    printedRuntimeMinutes: printedRuntimeMinutes,
  );

  Future<void> pump(WidgetTester tester, List<DivePlanSummary> dives) async {
    final router = GoRouter(
      initialLocation: '/plans',
      routes: [
        GoRoute(
          path: '/plans',
          builder: (context, _) => Scaffold(
            body: SavedSeriesDiveLines(
              row: SavedPlanRow(plan: dives.first, dives: dives),
              units: const UnitFormatter(AppSettings()),
              onOpen: (_) {},
              onOpenInLog: (id) => context.push('/dives/$id'),
            ),
          ),
        ),
        GoRoute(
          path: '/dives/:id',
          builder: (_, state) => Text('DIVE ${state.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a dive in the log as planned opens its entry there', (
    tester,
  ) async {
    await pump(tester, [
      dive('a'),
      dive('b', linkedDiveId: 'entry-b', linkedDiveIsPlanned: true),
    ]);

    expect(find.text('Waiting for the dive'), findsOneWidget);
    await tester.tap(find.byTooltip('Open in dive log'));
    await tester.pumpAndSettle();

    expect(find.text('DIVE entry-b'), findsOneWidget);
  });

  testWidgets('a dived dive opens its logged dive', (tester) async {
    await pump(tester, [
      dive('a', linkedDiveId: 'logged-a', linkedDiveNumber: 12),
      dive('b'),
    ]);

    await tester.tap(find.text('Dived as #12'));
    await tester.pumpAndSettle();

    expect(find.text('DIVE logged-a'), findsOneWidget);
  });

  testWidgets('a dive not in the log has nothing to open', (tester) async {
    await pump(tester, [dive('a'), dive('b')]);

    expect(find.byTooltip('Open in dive log'), findsNothing);
  });

  testWidgets('a series row counts the dives dived once any are', (
    tester,
  ) async {
    late String none;
    late String some;
    late String gone;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) {
            const units = UnitFormatter(AppSettings());
            none = savedPlanRowSubtitle(
              context,
              SavedPlanRow(plan: dive('a'), dives: [dive('a'), dive('b')]),
              units,
            );
            some = savedPlanRowSubtitle(
              context,
              SavedPlanRow(
                plan: dive('a'),
                dives: [
                  dive('a', linkedDiveId: 'd1', linkedDiveNumber: 7),
                  dive('b', linkedDiveId: 'd2', linkedDiveIsPlanned: true),
                  dive('c'),
                ],
              ),
              units,
            );
            // A link to a dive deleted on another device is not a dive.
            gone = savedPlanRowSubtitle(
              context,
              SavedPlanRow(
                plan: dive('a'),
                dives: [
                  dive('a', linkedDiveId: 'deleted', linkedDiveExists: false),
                  dive('b'),
                  dive('c'),
                ],
              ),
              units,
            );
            return const SizedBox();
          },
        ),
      ),
    );

    expect(none, startsWith('2 dives'));
    expect(some, startsWith('1 of 3 dived'));
    expect(gone, startsWith('3 dives'));
  });

  testWidgets('a runtime prints to the nearest minute, as the table does', (
    tester,
  ) async {
    late String subtitle;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) {
            final plan = dive('a', runtimeSeconds: 40 * 60 + 13);
            subtitle = savedPlanRowSubtitle(
              context,
              SavedPlanRow(plan: plan, dives: [plan]),
              const UnitFormatter(AppSettings()),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(subtitle, contains('40′'));
    expect(subtitle, isNot(contains('41′')));
  });

  testWidgets("a series row's runtime is its dives' printed minutes added up", (
    tester,
  ) async {
    late String subtitle;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) {
            // Each dive prints 20′; their seconds add up to 40′40″.
            final first = dive('a', runtimeSeconds: 20 * 60 + 20);
            final second = dive('b', runtimeSeconds: 20 * 60 + 20);
            subtitle = savedPlanRowSubtitle(
              context,
              SavedPlanRow(plan: first, dives: [first, second]),
              const UnitFormatter(AppSettings()),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(subtitle, contains('40′'));
    expect(subtitle, isNot(contains('41′')));
  });

  testWidgets('a dive of under a minute reads one minute, row and line', (
    tester,
  ) async {
    late String subtitle;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) {
            final plan = dive('a', runtimeSeconds: 20);
            subtitle = savedPlanRowSubtitle(
              context,
              SavedPlanRow(plan: plan, dives: [plan]),
              const UnitFormatter(AppSettings()),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(subtitle, contains('1′'));
    expect(subtitle, isNot(contains('0′')));

    await pump(tester, [dive('a', runtimeSeconds: 20)]);

    expect(find.text('1′'), findsOneWidget);
    expect(find.text('0′'), findsNothing);
  });

  testWidgets("a stored table runtime is what row and line show (#5240)", (
    tester,
  ) async {
    // 11′06″ in all, but its table prints 1, 11 and 12: the last line is
    // the plan's runtime, a minute past the rounded total.
    DivePlanSummary shortLegs(String id) =>
        dive(id, runtimeSeconds: 666, printedRuntimeMinutes: 12);
    late String subtitle;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) {
            final first = shortLegs('a');
            subtitle = savedPlanRowSubtitle(
              context,
              SavedPlanRow(plan: first, dives: [first, shortLegs('b')]),
              const UnitFormatter(AppSettings()),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(subtitle, contains('24′'));
    expect(subtitle, isNot(contains('22′')));

    await pump(tester, [shortLegs('a')]);

    expect(find.text('12′'), findsOneWidget);
    expect(find.text('11′'), findsNothing);
  });
}
