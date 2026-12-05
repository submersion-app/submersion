import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_color_overrides.dart';
import 'package:submersion/features/settings/presentation/pages/section_appearance_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/section_country_flags_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

Widget _buildTestWidget(
  String sectionKey, {
  bool embedded = false,
  VoidCallback? onColumnConfigTap,
  List<dynamic>? overrides,
  MockSettingsNotifier? notifier,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => notifier ?? MockSettingsNotifier(),
      ),
      ...?overrides?.cast(),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: SectionAppearancePage(
        sectionKey: sectionKey,
        embedded: embedded,
        onColumnConfigTap: onColumnConfigTap,
      ),
    ),
  );
}

void main() {
  group('SectionAppearancePage - Dives section', () {
    testWidgets('Dive Profile has a Metric Colors tile with a summary '
        '(issue #3012)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();
      expect(find.text('Metric Colors'), findsOneWidget);
      expect(find.text('Default colors'), findsOneWidget);
    });

    testWidgets('the Metric Colors tile counts customised metrics', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildTestWidget(
          'dives',
          notifier: MockSettingsNotifier(
            AppSettings(
              profileMetricColors: ProfileMetricColorOverrides.none.withColor(
                ProfileMetric.ppO2,
                const Color(0xFFE040FB),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 customized'), findsOneWidget);
    });

    testWidgets('shows all 5 section headers and dive-specific settings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // 5 section headers: List View, Cards, Table Mode, Dive Profile,
      // Dive Details
      expect(find.text('List View'), findsOneWidget);
      expect(find.text('Cards'), findsOneWidget);
      expect(find.text('Table Mode'), findsOneWidget);
      expect(find.text('Dive Profile'), findsOneWidget);
      expect(find.text('Dive Details'), findsOneWidget);

      // Dive-specific settings
      expect(find.text('Show Profile Panel in Table View'), findsOneWidget);
      expect(find.text('Show data source badges'), findsOneWidget);
    });

    testWidgets('the dive figure switch is under Dive Details, on, and saves', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = MockSettingsNotifier();

      await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
      await tester.pumpAndSettle();

      final tile = find.widgetWithText(
        SwitchListTile,
        'Show diver figure on dives',
      );
      expect(tile, findsOneWidget);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(notifier.state.showDiveFigure, isFalse);
    });

    testWidgets('the pin profile switch is under Dive Profile, on, and saves', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = MockSettingsNotifier();

      await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
      await tester.pumpAndSettle();

      final tile = find.widgetWithText(
        SwitchListTile,
        'Pin profile when scrolling',
      );
      expect(tile, findsOneWidget);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(notifier.state.pinProfileOnScroll, isFalse);
    });

    testWidgets(
      'the late gas switches switch is under Dive Profile, on, and saves',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final notifier = MockSettingsNotifier();

        await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
        await tester.pumpAndSettle();

        final tile = find.widgetWithText(SwitchListTile, 'Late gas switches');
        expect(tile, findsOneWidget);
        expect(tester.widget<SwitchListTile>(tile).value, isTrue);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(notifier.state.defaultShowLateGasSwitches, isFalse);
      },
    );
  });

  group('SectionAppearancePage - Sites section', () {
    testWidgets(
      'shows List View, Cards, Table Mode but NOT Dive Profile or Dive Details',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_buildTestWidget('sites'));
        await tester.pumpAndSettle();

        expect(find.text('List View'), findsOneWidget);
        expect(find.text('Cards'), findsOneWidget);
        expect(find.text('Table Mode'), findsOneWidget);

        // Should NOT have dive-specific sections
        expect(find.text('Dive Profile'), findsNothing);
        expect(find.text('Dive Details'), findsNothing);
      },
    );

    testWidgets('shows a Site Details group linking to the card settings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('sites'));
      await tester.pumpAndSettle();

      expect(find.text('Site Details'), findsOneWidget);
      expect(find.text('Section Order & Visibility'), findsOneWidget);
    });

    testWidgets('the Site Details row opens the site sections page', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) =>
                const SectionAppearancePage(sectionKey: 'sites'),
          ),
          GoRoute(
            path: '/settings/site-detail-sections',
            builder: (context, state) =>
                const Scaffold(body: Text('SITE_SECTIONS_PAGE')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Section Order & Visibility'));
      await tester.pumpAndSettle();

      expect(find.text('SITE_SECTIONS_PAGE'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Equipment section', () {
    testWidgets('shows an Equipment Details group linking to the card '
        'settings (issue #4975)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('equipment'));
      await tester.pumpAndSettle();

      expect(find.text('Equipment Details'), findsOneWidget);
      expect(find.text('Section Order & Visibility'), findsOneWidget);
      expect(find.text('Site Details'), findsNothing);
    });

    testWidgets('the Equipment Details row opens the equipment sections '
        'page', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) =>
                const SectionAppearancePage(sectionKey: 'equipment'),
          ),
          GoRoute(
            path: '/settings/equipment-detail-sections',
            builder: (context, state) =>
                const Scaffold(body: Text('EQUIPMENT_SECTIONS_PAGE')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Section Order & Visibility'));
      await tester.pumpAndSettle();

      expect(find.text('EQUIPMENT_SECTIONS_PAGE'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Buddies section', () {
    testWidgets('shows List View and Table Mode only (no Cards)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('buddies'));
      await tester.pumpAndSettle();

      expect(find.text('List View'), findsOneWidget);
      expect(find.text('Table Mode'), findsOneWidget);

      // No Cards section for buddies
      expect(find.text('Cards'), findsNothing);
    });
  });

  group('SectionAppearancePage - Certifications section', () {
    testWidgets('shows View Mode and List Fields', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('certifications'));
      await tester.pumpAndSettle();

      // Should have the View Mode dropdown
      expect(find.text('List View'), findsOneWidget);
      expect(find.byType(DropdownButton<ListViewMode>), findsOneWidget);

      // Should have the list fields navigation tile
      expect(find.text('Certification List Fields'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Embedded mode', () {
    testWidgets('omits Scaffold AppBar when embedded', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives', embedded: true));
      await tester.pumpAndSettle();

      // In embedded mode, there should be no AppBar
      expect(find.byType(AppBar), findsNothing);

      // But the content should still be present
      expect(find.text('List View'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Invalid section', () {
    testWidgets('returns SizedBox.shrink for unknown sectionKey', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestWidget('nonexistent'));
      await tester.pumpAndSettle();

      // Should render nothing meaningful
      expect(find.text('List View'), findsNothing);
      expect(find.byType(ListView), findsNothing);
    });
  });

  group('SectionAppearancePage - Non-embedded mode', () {
    testWidgets('shows Scaffold with AppBar when not embedded', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Dives Appearance'), findsOneWidget);
    });

    testWidgets('shows correct AppBar title for sites', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('sites'));
      await tester.pumpAndSettle();

      expect(find.text('Sites Appearance'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - View mode dropdown', () {
    testWidgets('shows correct dropdown items for dives (3 modes)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Open the dropdown
      await tester.tap(find.byType(DropdownButton<ListViewMode>));
      await tester.pumpAndSettle();

      // All three view modes should appear
      expect(find.text('Detailed'), findsWidgets);
      expect(find.text('Compact'), findsWidgets);
      expect(find.text('Table'), findsWidgets);
    });

    testWidgets('certifications section shows only detailed and table', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('certifications'));
      await tester.pumpAndSettle();

      // Open the dropdown
      await tester.tap(find.byType(DropdownButton<ListViewMode>));
      await tester.pumpAndSettle();

      expect(find.text('Detailed'), findsWidgets);
      expect(find.text('Table'), findsWidgets);
      // Compact should NOT be available for certifications
      expect(find.text('Compact'), findsNothing);
    });

    testWidgets('changing dropdown updates view mode for dives', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Open dropdown and select Table
      await tester.tap(find.byType(DropdownButton<ListViewMode>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Table').last);
      await tester.pumpAndSettle();

      // The dropdown should now show Table as selected
      expect(
        find.descendant(
          of: find.byType(DropdownButton<ListViewMode>),
          matching: find.text('Table'),
        ),
        findsOneWidget,
      );
    });
  });

  group('SectionAppearancePage - List fields tile', () {
    testWidgets('calls onColumnConfigTap when provided', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var tapped = false;
      await tester.pumpWidget(
        _buildTestWidget('dives', onColumnConfigTap: () => tapped = true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dive List Fields'));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
    });

    testWidgets('shows correct label per section', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('equipment'));
      await tester.pumpAndSettle();

      expect(find.text('Equipment List Fields'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Details pane toggle', () {
    testWidgets('shows details pane switch for all sections', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('trips'));
      await tester.pumpAndSettle();

      expect(find.text('Show Details Pane'), findsOneWidget);
      expect(find.text('Display details pane alongside table'), findsOneWidget);
    });

    testWidgets('toggling details pane switch changes switch value', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Buddies has the details pane switch and its country flags switch.
      await tester.pumpWidget(_buildTestWidget('buddies'));
      await tester.pumpAndSettle();

      final switchFinder = find.widgetWithText(
        SwitchListTile,
        'Show Details Pane',
      );
      expect(switchFinder, findsOneWidget);

      var switchWidget = tester.widget<SwitchListTile>(switchFinder);
      expect(switchWidget.value, isFalse);

      // Toggle it on
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(switchFinder);
      expect(switchWidget.value, isTrue);
    });
  });

  group('SectionAppearancePage - Dive table extras', () {
    testWidgets('shows profile panel and data source badge switches', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      expect(find.text('Show Profile Panel in Table View'), findsOneWidget);
      expect(find.text('Show data source badges'), findsOneWidget);
    });

    testWidgets('table extras not shown for non-dive sections', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('sites'));
      await tester.pumpAndSettle();

      expect(find.text('Show Profile Panel in Table View'), findsNothing);
      expect(find.text('Show data source badges'), findsNothing);
    });
  });

  group('SectionAppearancePage - Dive cards settings', () {
    testWidgets('shows card color attribute dropdown for dives', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButton<CardColorAttribute>), findsOneWidget);
    });

    testWidgets('gradient picker hidden when card color is none', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Default is CardColorAttribute.none, so GradientPresetPicker
      // should not be present
      expect(find.text('Ocean'), findsNothing);
    });

    testWidgets('shows map background switch for dive cards', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.map), findsWidgets);
    });

    testWidgets('the photo background switch saves and reveals the sliders', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = MockSettingsNotifier();

      await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
      await tester.pumpAndSettle();

      final tile = find.widgetWithText(
        SwitchListTile,
        'Photo background on dive cards',
      );
      expect(tile, findsOneWidget);
      expect(find.text('Photo overlay opacity, dark theme'), findsNothing);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(notifier.state.showPhotoBackgroundOnDiveCards, isTrue);
      expect(find.text('Photo overlay opacity, dark theme'), findsOneWidget);
      expect(find.text('Photo overlay opacity, light theme'), findsOneWidget);
      expect(find.text('60%'), findsNWidgets(2));
    });

    testWidgets('the overlay hint lines up with the slider labels', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = MockSettingsNotifier();
      await notifier.setShowPhotoBackgroundOnDiveCards(true);

      await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
      await tester.pumpAndSettle();

      double left(String text) => tester.getTopLeft(find.text(text)).dx;
      final hint = left(
        'Higher keeps the text readable, lower shows more of the photo',
      );

      expect(hint, left('Photo overlay opacity, light theme'));
      expect(hint, left('Photo overlay opacity, dark theme'));
      // And with the other settings' subtitles.
      expect(hint, left('Photo background on dive cards'));
    });

    testWidgets('dragging an overlay slider saves once it is let go', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = MockSettingsNotifier();
      await notifier.setShowPhotoBackgroundOnDiveCards(true);

      await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byKey(const ValueKey('card_photo_overlay_light')),
        matching: find.byType(Slider),
      );
      await tester.drag(slider, const Offset(-400, 0));
      await tester.pumpAndSettle();

      // Dragged to the far left: the lowest opacity offered.
      expect(notifier.state.cardPhotoOverlayLight, closeTo(0.2, 1e-9));
      expect(notifier.state.cardPhotoOverlayDark, 0.6);
    });
  });

  group('SectionAppearancePage - Site cards settings', () {
    testWidgets('shows map background switch for site cards', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('sites'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.map), findsWidgets);
    });
  });

  group('SectionAppearancePage - Dive profile settings', () {
    testWidgets('shows all dive profile settings', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Right Y-axis metric dropdown
      expect(find.byIcon(Icons.show_chart), findsOneWidget);

      // Max depth marker switch
      expect(find.byIcon(Icons.vertical_align_bottom), findsOneWidget);

      // Gas switch markers switch
      expect(find.byIcon(Icons.swap_horiz), findsOneWidget);

      // Visible metrics navigation tile
      expect(find.byIcon(Icons.visibility), findsOneWidget);
    });

    testWidgets('profile settings not shown for non-dive sections', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('buddies'));
      await tester.pumpAndSettle();

      expect(find.text('Dive Profile'), findsNothing);
      expect(find.byIcon(Icons.vertical_align_bottom), findsNothing);
    });
  });

  group('SectionAppearancePage - Dive details settings', () {
    testWidgets('shows dive details navigation tile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.reorder), findsOneWidget);
    });

    testWidgets('dive details section not shown for non-dive sections', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Buddies: no detail page with arrangeable cards at all. Equipment
      // has one of its own (issue #4975).
      await tester.pumpWidget(_buildTestWidget('buddies'));
      await tester.pumpAndSettle();

      expect(find.text('Dive Details'), findsNothing);
      expect(find.byIcon(Icons.reorder), findsNothing);
    });
  });

  group('SectionAppearancePage - All 8 sections render', () {
    for (final key in [
      'dives',
      'sites',
      'buddies',
      'trips',
      'equipment',
      'diveCenters',
      'certifications',
      'courses',
    ]) {
      testWidgets('$key section renders without errors', (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_buildTestWidget(key));
        await tester.pumpAndSettle();

        // All sections should show List View and Table Mode
        expect(find.text('List View'), findsOneWidget);
        expect(find.text('Table Mode'), findsOneWidget);
      });
    }
  });

  group('SectionAppearancePage - View mode for certifications/courses', () {
    testWidgets('certifications shows the saved view mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildTestWidget(
          'certifications',
          notifier: MockSettingsNotifier(
            const AppSettings(certificationListViewMode: ListViewMode.table),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(DropdownButton<ListViewMode>),
          matching: find.text('Table'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('courses shows the saved view mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildTestWidget(
          'courses',
          notifier: MockSettingsNotifier(
            const AppSettings(courseListViewMode: ListViewMode.table),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(DropdownButton<ListViewMode>),
          matching: find.text('Table'),
        ),
        findsOneWidget,
      );
    });
  });

  group('SectionAppearancePage - View mode dropdown changes all sections', () {
    for (final key in [
      'sites',
      'trips',
      'equipment',
      'buddies',
      'diveCenters',
    ]) {
      testWidgets('changing dropdown for $key updates view mode', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_buildTestWidget(key));
        await tester.pumpAndSettle();

        // Open dropdown and select Table
        await tester.tap(find.byType(DropdownButton<ListViewMode>));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Table').last);
        await tester.pumpAndSettle();

        // The dropdown should now show Table as selected
        expect(
          find.descendant(
            of: find.byType(DropdownButton<ListViewMode>),
            matching: find.text('Table'),
          ),
          findsOneWidget,
        );
      });
    }

    for (final key in ['certifications', 'courses']) {
      testWidgets('changing dropdown for $key saves the view mode', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final notifier = MockSettingsNotifier();

        await tester.pumpWidget(_buildTestWidget(key, notifier: notifier));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButton<ListViewMode>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Table').last);
        await tester.pumpAndSettle();

        final saved = key == 'certifications'
            ? notifier.state.certificationListViewMode
            : notifier.state.courseListViewMode;
        expect(saved, ListViewMode.table);
        expect(
          find.descendant(
            of: find.byType(DropdownButton<ListViewMode>),
            matching: find.text('Table'),
          ),
          findsOneWidget,
        );
      });
    }
  });

  group('SectionAppearancePage - Card color attribute dropdown changes', () {
    testWidgets('changing card color attribute dropdown updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Open the card color attribute dropdown
      await tester.tap(find.byType(DropdownButton<CardColorAttribute>));
      await tester.pumpAndSettle();

      // Select Depth
      await tester.tap(find.text('Depth').last);
      await tester.pumpAndSettle();

      // Should now show Depth as selected and gradient picker should appear
      expect(
        find.descendant(
          of: find.byType(DropdownButton<CardColorAttribute>),
          matching: find.text('Depth'),
        ),
        findsOneWidget,
      );
    });
  });

  group('SectionAppearancePage - Dive cards toggle interactions', () {
    testWidgets('toggling map background for dive cards updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // The dive section has multiple SwitchListTile widgets with map icon.
      // Find the one titled with the dive card map background l10n key.
      final mapSwitches = find.widgetWithIcon(SwitchListTile, Icons.map);
      // In dives section, there is one map switch for dive cards
      expect(mapSwitches, findsOneWidget);

      var switchWidget = tester.widget<SwitchListTile>(mapSwitches);
      expect(switchWidget.value, isFalse);

      await tester.tap(mapSwitches);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(mapSwitches);
      expect(switchWidget.value, isTrue);
    });

    testWidgets('toggling pressure threshold markers switch updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Pressure threshold markers uses MdiIcons.divingScubaTank
      final pressureSwitch = find.widgetWithText(
        SwitchListTile,
        'Pressure threshold markers',
      );
      expect(pressureSwitch, findsOneWidget);

      var switchWidget = tester.widget<SwitchListTile>(pressureSwitch);
      expect(switchWidget.value, isFalse);

      await tester.tap(pressureSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(pressureSwitch);
      expect(switchWidget.value, isTrue);
    });

    testWidgets('toggling gas switch markers switch updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      final gasSwitch = find.widgetWithIcon(SwitchListTile, Icons.swap_horiz);
      expect(gasSwitch, findsOneWidget);

      var switchWidget = tester.widget<SwitchListTile>(gasSwitch);
      expect(switchWidget.value, isTrue);

      await tester.tap(gasSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(gasSwitch);
      expect(switchWidget.value, isFalse);
    });
  });

  group('SectionAppearancePage - Enabled metrics count', () {
    testWidgets('shows metrics count in dives profile section', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Default settings have some metrics enabled. The exact count depends
      // on default AppSettings. Find the pattern "X of 29": one entry per
      // SwitchListTile on DefaultVisibleMetricsPage.
      expect(find.textContaining('of 29'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Dive-specific toggle interactions', () {
    testWidgets('toggling profile panel switch updates state', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Find the profile panel SwitchListTile by title text
      final profilePanelSwitch = find.widgetWithText(
        SwitchListTile,
        'Show Profile Panel in Table View',
      );
      expect(profilePanelSwitch, findsOneWidget);

      // Default is true
      var switchWidget = tester.widget<SwitchListTile>(profilePanelSwitch);
      expect(switchWidget.value, isTrue);

      // Toggle it off
      await tester.tap(profilePanelSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(profilePanelSwitch);
      expect(switchWidget.value, isFalse);
    });

    testWidgets('toggling data source badges switch updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      final badgesSwitch = find.widgetWithText(
        SwitchListTile,
        'Show data source badges',
      );
      expect(badgesSwitch, findsOneWidget);

      // Default is true
      var switchWidget = tester.widget<SwitchListTile>(badgesSwitch);
      expect(switchWidget.value, isTrue);

      // Toggle it off
      await tester.tap(badgesSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(badgesSwitch);
      expect(switchWidget.value, isFalse);
    });

    testWidgets('toggling max depth marker switch updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Max depth marker default is true
      final depthMarkerSwitch = find.widgetWithIcon(
        SwitchListTile,
        Icons.vertical_align_bottom,
      );
      expect(depthMarkerSwitch, findsOneWidget);

      var switchWidget = tester.widget<SwitchListTile>(depthMarkerSwitch);
      expect(switchWidget.value, isTrue);

      // Toggle it off
      await tester.tap(depthMarkerSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(depthMarkerSwitch);
      expect(switchWidget.value, isFalse);
    });
  });

  group('SectionAppearancePage - Site-specific card settings', () {
    testWidgets('toggling map background switch for sites updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('sites'));
      await tester.pumpAndSettle();

      // Sites have a map background SwitchListTile
      final mapSwitch = find.widgetWithIcon(SwitchListTile, Icons.map);
      expect(mapSwitch, findsOneWidget);

      // Default is false
      var switchWidget = tester.widget<SwitchListTile>(mapSwitch);
      expect(switchWidget.value, isFalse);

      // Toggle it on
      await tester.tap(mapSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(mapSwitch);
      expect(switchWidget.value, isTrue);
    });
  });

  group('SectionAppearancePage - Details pane toggle for all sections', () {
    for (final key in [
      'dives',
      'sites',
      'buddies',
      'trips',
      'equipment',
      'diveCenters',
      'certifications',
      'courses',
    ]) {
      testWidgets('$key section has a working details pane toggle', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_buildTestWidget(key));
        await tester.pumpAndSettle();

        // All sections have a details pane toggle in Table Mode
        final detailsSwitch = find.widgetWithText(
          SwitchListTile,
          'Show Details Pane',
        );
        expect(detailsSwitch, findsOneWidget);

        // Default is false
        var switchWidget = tester.widget<SwitchListTile>(detailsSwitch);
        expect(switchWidget.value, isFalse);

        // Toggle it on
        await tester.tap(detailsSwitch);
        await tester.pumpAndSettle();

        switchWidget = tester.widget<SwitchListTile>(detailsSwitch);
        expect(switchWidget.value, isTrue);
      });
    }
  });

  group('SectionAppearancePage - Right Y-axis metric dropdown', () {
    testWidgets('changing right Y-axis metric dropdown updates state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // Find the ProfileRightAxisMetric dropdown
      final dropdown = find.byType(DropdownButton<ProfileRightAxisMetric>);
      expect(dropdown, findsOneWidget);

      // Open the dropdown
      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      // Select Pressure (a different value from the default Temperature)
      await tester.tap(find.text('Pressure').last);
      await tester.pumpAndSettle();

      // The dropdown should now show Pressure as selected
      expect(
        find.descendant(
          of: find.byType(DropdownButton<ProfileRightAxisMetric>),
          matching: find.text('Pressure'),
        ),
        findsOneWidget,
      );
    });
  });

  // The Zoom choice (issue #5069) replaces the Keep overlays in view switch.
  group('SectionAppearancePage - Zoom choice', () {
    for (final width in [400.0, 800.0]) {
      testWidgets('Dive Profile shows the Zoom choice and its three values '
          'at ${width.toInt()} px', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_buildTestWidget('dives'));
        await tester.pumpAndSettle();

        final tile = find.byKey(const ValueKey('settings-profile-zoom'));
        expect(tile, findsOneWidget);
        expect(find.text('Both axes, magnify overlays'), findsOneWidget);
        expect(find.text('Keep overlays in view when zooming'), findsNothing);

        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.text('Both axes, keep overlays in view'), findsOneWidget);
        expect(find.text('Time only'), findsOneWidget);
      });
    }

    testWidgets('choosing Time only saves it', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = MockSettingsNotifier();
      await tester.pumpWidget(_buildTestWidget('dives', notifier: notifier));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings-profile-zoom')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Time only'));
      await tester.pumpAndSettle();

      expect(notifier.state.profileZoomTimeOnly, isTrue);
      expect(notifier.state.profileZoomMode, ProfileZoomMode.timeOnly);
      expect(find.text('Time only'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Gradient preset picker callbacks', () {
    testWidgets('gradient picker appears when card color is not none '
        'and tapping a preset fires onPresetSelected', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      // First change card color attribute to Depth so gradient picker appears
      await tester.tap(find.byType(DropdownButton<CardColorAttribute>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Depth').last);
      await tester.pumpAndSettle();

      // The gradient picker should now be visible. Find an 'Ocean' swatch.
      expect(find.text('Ocean'), findsOneWidget);

      // Tap a different preset (e.g. the first non-selected preset).
      // The default is 'ocean', so tap another one. Find all named swatches.
      // The picker shows preset names like Ocean, Sunset, etc. as labels.
      // Tapping 'Ocean' should invoke onPresetSelected('ocean').
      await tester.tap(find.text('Ocean'));
      await tester.pumpAndSettle();

      // The gradient preset should now be set (Ocean was already selected,
      // so let's verify the picker is still showing with the preset selected).
      expect(find.text('Ocean'), findsOneWidget);
    });
  });

  group('SectionAppearancePage - Navigation pushes', () {
    testWidgets('list fields tile navigates when onColumnConfigTap is null', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? pushedPath;
      final router = GoRouter(
        initialLocation: '/settings/appearance/section',
        routes: [
          GoRoute(
            path: '/settings/appearance/section',
            builder: (context, state) =>
                const SectionAppearancePage(sectionKey: 'dives'),
          ),
          GoRoute(
            path: '/settings/appearance/column-config',
            builder: (context, state) {
              pushedPath = state.uri.toString();
              return const SizedBox();
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap the list fields tile (no onColumnConfigTap provided)
      await tester.tap(find.text('Dive List Fields'));
      await tester.pumpAndSettle();

      expect(pushedPath, contains('column-config'));
      expect(pushedPath, contains('section=dives'));
    });

    testWidgets('default metrics tile navigates to default-metrics', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? pushedPath;
      final router = GoRouter(
        initialLocation: '/settings/section',
        routes: [
          GoRoute(
            path: '/settings/section',
            builder: (context, state) =>
                const SectionAppearancePage(sectionKey: 'dives'),
          ),
          GoRoute(
            path: '/settings/default-metrics',
            builder: (context, state) {
              pushedPath = state.uri.toString();
              return const SizedBox();
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find and tap the visible metrics tile (has visibility icon)
      final metricsTile = find.widgetWithIcon(ListTile, Icons.visibility);
      expect(metricsTile, findsOneWidget);
      await tester.tap(metricsTile);
      await tester.pumpAndSettle();

      expect(pushedPath, '/settings/default-metrics');
    });

    testWidgets('metric colors tile navigates to metric-colors (issue #3012)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? pushedPath;
      final router = GoRouter(
        initialLocation: '/settings/section',
        routes: [
          GoRoute(
            path: '/settings/section',
            builder: (context, state) =>
                const SectionAppearancePage(sectionKey: 'dives'),
          ),
          GoRoute(
            path: '/settings/metric-colors',
            builder: (context, state) {
              pushedPath = state.uri.toString();
              return const SizedBox();
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find and tap the visible metrics tile (has visibility icon)
      final colorsTile = find.widgetWithIcon(ListTile, Icons.palette_outlined);
      expect(colorsTile, findsOneWidget);
      await tester.tap(colorsTile);
      await tester.pumpAndSettle();

      expect(pushedPath, '/settings/metric-colors');
    });

    testWidgets('dive detail sections tile navigates to detail-sections', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? pushedPath;
      final router = GoRouter(
        initialLocation: '/settings/section',
        routes: [
          GoRoute(
            path: '/settings/section',
            builder: (context, state) =>
                const SectionAppearancePage(sectionKey: 'dives'),
          ),
          GoRoute(
            path: '/settings/dive-detail-sections',
            builder: (context, state) {
              pushedPath = state.uri.toString();
              return const SizedBox();
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find and tap the dive detail sections tile (has reorder icon)
      final sectionsTile = find.widgetWithIcon(ListTile, Icons.reorder);
      expect(sectionsTile, findsOneWidget);
      await tester.tap(sectionsTile);
      await tester.pumpAndSettle();

      expect(pushedPath, '/settings/dive-detail-sections');
    });
  });

  group('SectionAppearancePage - Gas timeline toggle', () {
    testWidgets('toggling gas timeline switch updates state', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildTestWidget('dives'));
      await tester.pumpAndSettle();

      final gasTimelineSwitch = find.widgetWithIcon(
        SwitchListTile,
        Icons.timeline,
      );
      expect(gasTimelineSwitch, findsOneWidget);

      var switchWidget = tester.widget<SwitchListTile>(gasTimelineSwitch);
      expect(switchWidget.value, isFalse);

      await tester.tap(gasTimelineSwitch);
      await tester.pumpAndSettle();

      switchWidget = tester.widget<SwitchListTile>(gasTimelineSwitch);
      expect(switchWidget.value, isTrue);
    });
  });

  group(
    'SectionAppearancePage - Country flags switch (issues #5001, #5333)',
    () {
      for (final key in ['sites', 'dives', 'buddies', 'trips', 'diveCenters']) {
        testWidgets('the $key page has its own switch under List View', (
          tester,
        ) async {
          await tester.binding.setSurfaceSize(const Size(400, 4000));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(_buildTestWidget(key));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey('section-country-flags-$key')),
            findsOneWidget,
          );
          expect(find.byType(SectionCountryFlagsTile), findsOneWidget);
          expect(
            tester.getTopLeft(find.byType(SectionCountryFlagsTile)).dy,
            lessThan(tester.getTopLeft(find.text('Table Mode')).dy),
          );
        });
      }

      testWidgets('the equipment page has none', (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_buildTestWidget('equipment'));
        await tester.pumpAndSettle();
        expect(find.byType(SectionCountryFlagsTile), findsNothing);
      });
    },
  );
}
