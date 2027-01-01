import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_filter_sheet.dart';
import 'package:submersion/core/services/shared_library/shared_library_models.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/shared_library/presentation/providers/shared_library_providers.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/theme_sentinels.dart';

/// Opens the sheet the way the site list does: as a modal bottom sheet handed
/// a [WidgetRef]. Going through a real route keeps "Apply"'s Navigator.pop
/// legitimate.
class _SheetLauncher extends ConsumerWidget {
  const _SheetLauncher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => SiteFilterSheet(ref: ref),
          ),
          child: const Text('open'),
        ),
      ),
    );
  }
}

Future<ProviderContainer> _container({
  required AppSettings settings,
  SiteFilterState filter = const SiteFilterState(),
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      settingsProvider.overrideWith((ref) => MockSettingsNotifier(settings)),
      siteFilterProvider.overrideWith((ref) => filter),
    ],
  );
}

Widget _app(ProviderContainer container, {ThemeData? theme}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: theme,
      // Pinned so assertions on English labels ("Max", "Apply Filters") do not
      // depend on the host machine's locale, which flutter_test forwards.
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const _SheetLauncher(),
    ),
  );
}

/// The sheet is taller than a default test window; its overflow is a layout
/// artifact of the surface size, not the behavior under test.
void _useTallSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1000, 2200);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final originalOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.toString().contains('overflowed')) return;
    originalOnError?.call(details);
  };
  addTearDown(() => FlutterError.onError = originalOnError);
}

final _depthMax = find.byKey(const ValueKey('site-filter-depth-max'));
final _altitudeMin = find.byKey(const ValueKey('site-filter-altitude-min'));
final _altitudeMax = find.byKey(const ValueKey('site-filter-altitude-max'));

Future<void> _openSheet(
  WidgetTester tester,
  ProviderContainer container, {
  ThemeData? theme,
}) async {
  await tester.pumpWidget(_app(container, theme: theme));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('depth filter unit handling (issue #1257)', () {
    testWidgets('suffixes the depth fields with the diver depth unit', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        settings: const AppSettings(depthUnit: DepthUnit.feet),
      );
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      Finder inDepth(String text) => find.descendant(
        of: find.byKey(const ValueKey('site-filter-depth-section')),
        matching: find.text(text),
      );
      expect(inDepth('ft'), findsNWidgets(2));
      expect(inDepth('m'), findsNothing);
    });

    testWidgets('seeds the fields by converting the stored meter bounds', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        settings: const AppSettings(depthUnit: DepthUnit.feet),
        filter: const SiteFilterState(minDepth: 5, maxDepth: 30),
      );
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      // 5 m -> 16.40 ft, 30 m -> 98.43 ft, rounded to whole units.
      expect(find.widgetWithText(TextField, '16'), findsOneWidget);
      expect(find.widgetWithText(TextField, '98'), findsOneWidget);
    });

    testWidgets('converts a depth typed in feet back to meters on apply', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(
        settings: const AppSettings(depthUnit: DepthUnit.feet),
      );
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      await tester.enterText(_depthMax, '100');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();

      // 100 ft -> 30.48 m, which is what the site query compares against.
      final applied = container.read(siteFilterProvider).maxDepth;
      expect(applied, isNotNull);
      expect(applied!, closeTo(30.48, 0.01));
    });

    testWidgets('a blank bound clears and a typo keeps the last bound '
        '(#1900)', (tester) async {
      _useTallSurface(tester);
      final container = await _container(settings: const AppSettings());
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      final minField = find.byKey(const ValueKey('site-filter-depth-min'));
      await tester.enterText(minField, '');
      await tester.enterText(minField, '12');
      await tester.enterText(minField, '1..2');
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter a valid number'), findsOneWidget);
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();

      expect(container.read(siteFilterProvider).minDepth, closeTo(12, 0.001));
    });

    testWidgets('leaves a metric diver typing meters untouched', (
      tester,
    ) async {
      _useTallSurface(tester);
      final container = await _container(settings: const AppSettings());
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      await tester.enterText(_depthMax, '30');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();

      expect(container.read(siteFilterProvider).maxDepth, closeTo(30, 0.001));
    });
  });

  group('altitude filter (#5783)', () {
    Future<ProviderContainer> open(
      WidgetTester tester, {
      AppSettings settings = const AppSettings(),
      SiteFilterState filter = const SiteFilterState(),
    }) async {
      _useTallSurface(tester);
      final container = await _container(settings: settings, filter: filter);
      addTearDown(container.dispose);
      await _openSheet(tester, container);
      return container;
    }

    Future<void> apply(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();
    }

    testWidgets('reads the altitude unit, not the depth unit', (tester) async {
      final container = await open(
        tester,
        settings: const AppSettings(depthUnit: DepthUnit.feet),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('site-filter-altitude-section')),
          matching: find.text('m'),
        ),
        findsNWidgets(2),
      );
      await tester.enterText(_altitudeMin, '800');
      await apply(tester);
      final applied = container.read(siteFilterProvider);
      expect(applied.minAltitude, 800);
      expect(applied.minDepth, isNull);
    });

    testWidgets('feet are stored in metres', (tester) async {
      final container = await open(
        tester,
        settings: const AppSettings(altitudeUnit: AltitudeUnit.feet),
      );
      await tester.enterText(_altitudeMin, '2625');
      await apply(tester);
      expect(
        container.read(siteFilterProvider).minAltitude,
        closeTo(800.1, 0.01),
      );
    });

    testWidgets('a bound below sea level is accepted', (tester) async {
      final container = await open(tester);
      await tester.enterText(_altitudeMax, '-430');
      await apply(tester);
      expect(container.read(siteFilterProvider).maxAltitude, -430);
    });

    testWidgets('seeds in the altitude unit; Clear All empties it', (
      tester,
    ) async {
      final container = await open(
        tester,
        settings: const AppSettings(altitudeUnit: AltitudeUnit.feet),
        filter: const SiteFilterState(minAltitude: 800, maxAltitude: 2000),
      );
      expect(find.widgetWithText(TextField, '2625'), findsOneWidget);
      expect(find.widgetWithText(TextField, '6562'), findsOneWidget);
      await tester.tap(find.text('Clear All'));
      await apply(tester);
      final applied = container.read(siteFilterProvider);
      expect((applied.minAltitude, applied.maxAltitude), (null, null));
    });
  });

  group('site type and tag filters (issue #1765)', () {
    final now = DateTime(2026);

    Future<ProviderContainer> classificationContainer({
      SiteFilterState filter = const SiteFilterState(),
      bool withSiteTag = true,
      bool withSiteTypes = true,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith(
            (ref) => MockSettingsNotifier(const AppSettings()),
          ),
          siteFilterProvider.overrideWith((ref) => filter),
          siteTypesProvider.overrideWith(
            (ref) async => [
              if (withSiteTypes)
                SiteTypeEntity(
                  id: 'wreck',
                  name: 'Wreck',
                  isBuiltIn: true,
                  createdAt: now,
                  updatedAt: now,
                ),
              if (withSiteTypes)
                SiteTypeEntity(
                  id: 'lake',
                  name: 'Lake',
                  isBuiltIn: true,
                  createdAt: now,
                  updatedAt: now,
                ),
            ],
          ),
          tagsProvider.overrideWith(
            (ref) async => [
              Tag(
                id: 'dive-tag',
                name: 'Night',
                createdAt: now,
                updatedAt: now,
                scopes: const {TagScope.dives},
              ),
              if (withSiteTag)
                Tag(
                  id: 'site-tag',
                  name: 'To try',
                  createdAt: now,
                  updatedAt: now,
                  scopes: const {TagScope.sites},
                ),
            ],
          ),
        ],
      );
    }

    testWidgets(
      'without a shared site library the tags keep the usual 24px gap to depth',
      (tester) async {
        _useTallSurface(tester);
        final container = await classificationContainer();
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        final chipBottom = tester
            .getBottomLeft(find.widgetWithText(FilterChip, 'To try'))
            .dy;
        final depthTop = tester.getTopLeft(find.text('Max Depth Range')).dy;
        expect(depthTop - chipBottom, 24);
      },
    );

    testWidgets('lists types and only site-scoped tags', (tester) async {
      _useTallSurface(tester);
      final container = await classificationContainer();
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      expect(find.widgetWithText(FilterChip, 'Wreck'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Lake'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'To try'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Night'), findsNothing);
    });

    testWidgets('applying stores the chosen types and tags', (tester) async {
      _useTallSurface(tester);
      final container = await classificationContainer();
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      await tester.tap(find.widgetWithText(FilterChip, 'Lake'));
      await tester.tap(find.widgetWithText(FilterChip, 'To try'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();

      final applied = container.read(siteFilterProvider);
      expect(applied.siteTypeIds, {'lake'});
      expect(applied.tagIds, {'site-tag'});
    });

    testWidgets('seeds the chips from the current filter', (tester) async {
      _useTallSurface(tester);
      final container = await classificationContainer(
        filter: const SiteFilterState(siteTypeIds: {'wreck'}),
      );
      addTearDown(container.dispose);
      await _openSheet(tester, container);

      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'Wreck'))
            .selected,
        isTrue,
      );
    });

    group('All chip (issue #2028)', () {
      const typeAll = ValueKey('site_filter_type_all');
      const tagAll = ValueKey('site_filter_tag_all');

      bool selected(WidgetTester tester, Key key) => tester
          .widget<FilterChip>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(FilterChip),
            ),
          )
          .selected;

      Future<void> apply(WidgetTester tester) async {
        await tester.tap(find.text('Apply Filters'));
        await tester.pumpAndSettle();
      }

      testWidgets('leads the site type row, ticked with no type chosen', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await classificationContainer();
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, typeAll), isTrue);
        expect(
          tester.getTopLeft(find.byKey(typeAll)).dx,
          lessThan(
            tester.getTopLeft(find.widgetWithText(FilterChip, 'Wreck')).dx,
          ),
        );
      });

      testWidgets('clears chosen types in one tap', (tester) async {
        _useTallSurface(tester);
        final container = await classificationContainer(
          filter: const SiteFilterState(siteTypeIds: {'wreck', 'lake'}),
        );
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, typeAll), isFalse);
        await tester.tap(find.byKey(typeAll));
        await tester.pumpAndSettle();
        expect(selected(tester, typeAll), isTrue);
        expect(
          tester
              .widget<FilterChip>(find.widgetWithText(FilterChip, 'Wreck'))
              .selected,
          isFalse,
        );
        await apply(tester);

        expect(container.read(siteFilterProvider).siteTypeIds, isEmpty);
      });

      testWidgets('a held type keeps the row with no types listed', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await classificationContainer(
          withSiteTypes: false,
          filter: const SiteFilterState(siteTypeIds: {'gone'}),
        );
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, typeAll), isFalse);
        await tester.tap(find.byKey(typeAll));
        await tester.pumpAndSettle();
        await apply(tester);

        expect(container.read(siteFilterProvider).siteTypeIds, isEmpty);
      });

      testWidgets('leads the tag row, ticked with no tag chosen', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await classificationContainer();
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, tagAll), isTrue);
      });

      testWidgets('clears chosen tags in one tap', (tester) async {
        _useTallSurface(tester);
        final container = await classificationContainer(
          filter: const SiteFilterState(tagIds: {'site-tag'}),
        );
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, tagAll), isFalse);
        await tester.tap(find.byKey(tagAll));
        await tester.pumpAndSettle();
        await apply(tester);

        expect(container.read(siteFilterProvider).tagIds, isEmpty);
      });

      testWidgets('a held tag with no chip still unticks All', (tester) async {
        _useTallSurface(tester);
        final container = await classificationContainer(
          filter: const SiteFilterState(tagIds: {'gone'}),
        );
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, tagAll), isFalse);
        await tester.tap(find.byKey(tagAll));
        await tester.pumpAndSettle();
        await apply(tester);

        expect(container.read(siteFilterProvider).tagIds, isEmpty);
      });

      testWidgets('a held tag keeps the row with no site tags left', (
        tester,
      ) async {
        _useTallSurface(tester);
        final container = await classificationContainer(
          withSiteTag: false,
          filter: const SiteFilterState(tagIds: {'gone'}),
        );
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(selected(tester, tagAll), isFalse);
        await tester.tap(find.byKey(tagAll));
        await tester.pumpAndSettle();
        await apply(tester);

        expect(container.read(siteFilterProvider).tagIds, isEmpty);
      });

      testWidgets('no All chip when there are no site tags', (tester) async {
        _useTallSurface(tester);
        final container = await classificationContainer(withSiteTag: false);
        addTearDown(container.dispose);
        await _openSheet(tester, container);

        expect(find.byKey(tagAll), findsNothing);
      });
    });
  });

  testWidgets('library chips list only the active profile\'s libraries', (
    tester,
  ) async {
    _useTallSurface(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith(
          (ref) => MockSettingsNotifier(const AppSettings()),
        ),
        sharedLibrariesProvider.overrideWith(
          (ref) => Stream.value(const [
            SharedLibrary(
              id: 'mine',
              name: 'My library',
              connectedAccountId: 'a',
              prefix: 'p',
            ),
            SharedLibrary(
              id: 'theirs',
              name: 'Another profile\'s library',
              connectedAccountId: 'b',
              prefix: 'q',
            ),
          ]),
        ),
        currentMembershipsProvider.overrideWith(
          (ref) async => const [
            SharedLibraryMembership(
              id: 'ms',
              diverId: 'd',
              libraryId: 'mine',
              memberId: 'm',
              displayName: 'Ann',
              libraryName: 'My library',
              backendKind: 's3',
            ),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    await _openSheet(tester, container);

    expect(find.widgetWithText(FilterChip, 'My library'), findsOneWidget);
    expect(
      find.widgetWithText(FilterChip, 'Another profile\'s library'),
      findsNothing,
    );
  });

  testWidgets('the button bar shadow follows the theme', (tester) async {
    _useTallSurface(tester);
    final container = await _container(settings: const AppSettings());
    addTearDown(container.dispose);
    await _openSheet(tester, container, theme: sentinelTheme());

    final shadows = boxShadowsUnder(tester, find.byType(SiteFilterSheet));
    expect(shadows, isNotEmpty);
    expect(
      shadows.every((s) => sameHue(s.color, sentinelShadow)),
      isTrue,
      reason: 'a shadow is fixed black instead of the theme shadow',
    );
  });
}
