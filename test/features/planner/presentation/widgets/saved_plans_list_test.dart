import 'dart:io';
import 'dart:typed_data';

import '../../../../helpers/mock_file_picker_platform.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_list.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final summaries = [
    DivePlanSummary(
      id: 'p1',
      name: 'Reef 30m',
      updatedAt: DateTime(2026, 7, 4),
      maxDepth: 30.0,
      mode: PlanMode.oc,
    ),
    DivePlanSummary(
      id: 'p2',
      name: 'Wreck 50m',
      updatedAt: DateTime(2026, 7, 3),
      maxDepth: 50.0,
      mode: PlanMode.ccr,
    ),
  ];

  Future<void> pump(WidgetTester tester, {List<DivePlanSummary>? plans}) =>
      tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            divePlanSummariesProvider.overrideWith(
              (ref) async => plans ?? summaries,
            ),
          ],
          locale: const Locale('en'),
          child: const SavedPlansList(),
        ),
      );

  testWidgets('groups plans by mode under an uppercase header, without a '
      'per-row mode suffix', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('OC'), findsOneWidget);
    expect(find.text('CCR'), findsOneWidget);
    expect(find.text('Reef 30m'), findsOneWidget);
    expect(find.text('Wreck 50m'), findsOneWidget);
    expect(find.byIcon(SubmersionIcons.divePlan), findsNWidgets(2));
  });

  testWidgets('shows a tappable empty state linking to the planner', (
    tester,
  ) async {
    await pump(tester, plans: const []);
    await tester.pumpAndSettle();

    expect(find.text('No saved plans yet'), findsOneWidget);
    expect(find.text('Import'), findsOneWidget);
    expect(find.byIcon(SubmersionIcons.divePlanner), findsOneWidget);
  });

  testWidgets('shows Import alongside populated saved plans', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('Import'), findsOneWidget);
  });

  testWidgets('reads a picker handle without a local path', (tester) async {
    final original = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = original);
    final picker = MockFilePickerPlatform()
      ..pickFilesResult = [
        FakePlatformFile.contentUri(
          Uri.parse('content://downloads/plan.subplan'),
          name: 'plan.subplan',
          bytes: Uint8List.fromList('{}'.codeUnits),
        ),
      ];
    FilePickerPlatform.instance = picker;

    final router = GoRouter(
      initialLocation: '/plans',
      routes: [
        GoRoute(
          path: '/plans',
          builder: (_, _) => const Scaffold(body: SavedPlansList()),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          divePlanSummariesProvider.overrideWith((ref) async => summaries),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();

    // The handle was read and rejected as an invalid document. A null-path
    // implementation would silently return without showing this error.
    expect(find.byType(SnackBar), findsOneWidget);
  });

  for (final populated in [false, true]) {
    testWidgets('Import reports picker failures for populated=$populated', (
      tester,
    ) async {
      final original = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = original);
      final picker = MockFilePickerPlatform();
      FilePickerPlatform.instance = picker;
      final router = GoRouter(
        initialLocation: '/plans',
        routes: [
          GoRoute(
            path: '/plans',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: SavedPlansList()),
            ),
          ),
          GoRoute(
            path: '/planning/dive-planner',
            builder: (_, _) => const Text('PLANNER'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            divePlanSummariesProvider.overrideWith(
              (ref) async => populated ? summaries : const [],
            ),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      picker.pickFileError = populated
          ? StateError('picker failed')
          : const FileSystemException('file missing');
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(populated ? 'picker failed' : 'file missing'),
        findsOneWidget,
      );
    });
  }
  testWidgets('the empty state opens the planner on a new plan', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/plans',
      routes: [
        GoRoute(
          path: '/plans',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: SavedPlansList()),
          ),
        ),
        GoRoute(
          path: '/planning/dive-planner',
          builder: (_, _) => const Text('PLANNER'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          divePlanSummariesProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(
      tester.element(find.byType(SavedPlansList)),
    );
    final before = c.read(divePlanNotifierProvider).id;

    await tester.tap(find.text('No saved plans yet'));
    await tester.pumpAndSettle();

    expect(find.text('PLANNER'), findsOneWidget);
    // A blank plan held nothing to lose, so a new one replaced it (#5872).
    expect(c.read(divePlanNotifierProvider).id, isNot(before));
  });

  testWidgets("a single plan's link badge opens its dive in the log", (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/plans',
      routes: [
        GoRoute(
          path: '/plans',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: SavedPlansList()),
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
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          divePlanSummariesProvider.overrideWith(
            (ref) async => [
              DivePlanSummary(
                id: 'p1',
                name: 'Reef 30m',
                updatedAt: DateTime(2026, 7, 4),
                linkedDiveId: 'logged-1',
                linkedDiveNumber: 12,
              ),
            ],
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Open in dive log'));
    await tester.pumpAndSettle();

    expect(find.text('DIVE logged-1'), findsOneWidget);
  });
}
