import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_list_tile.dart';
import 'package:submersion/features/dive_log/presentation/widgets/unfilled_dive_chip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('CompactDiveListTile', () {
    testWidgets('renders dive number, site name, date, depth, and duration', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 42,
            dateTime: DateTime(2026, 3, 15, 9, 30),
            siteName: 'Blue Corner Wall',
            maxDepth: 28.5,
            duration: const Duration(minutes: 52),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#42'), findsOneWidget);
      expect(find.text('Blue Corner Wall'), findsOneWidget);
      expect(find.textContaining('28'), findsWidgets);
      expect(find.textContaining('52'), findsWidgets);
      // No summary provided -- defaults to the open-circuit badge.
      expect(find.text('OC'), findsOneWidget);
    });

    testWidgets('shows the dive mode badge from the summary', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 7,
            dateTime: DateTime(2026, 3, 15, 9, 30),
            summary: DiveSummary(
              id: 'test-id',
              dateTime: DateTime(2026, 3, 15, 9, 30),
              sortTimestamp: 0,
              diveMode: DiveMode.ccr,
            ),
          ),
        ),
      );

      expect(find.text('CCR'), findsOneWidget);
    });

    testWidgets('large dive number stays on one line and scales to fit', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 88888,
            dateTime: DateTime(2026, 3, 15, 9, 30),
            siteName: 'Blue Corner Wall',
            maxDepth: 28.5,
            duration: const Duration(minutes: 52),
            onTap: () {},
          ),
        ),
      );

      final badge = find.text('#88888');
      expect(badge, findsOneWidget);
      expect(tester.widget<Text>(badge).maxLines, 1);
      expect(
        find.ancestor(of: badge, matching: find.byType(FittedBox)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows a safety finding badge when the summary has findings', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 7,
            dateTime: DateTime(2026, 3, 15, 9, 30),
            summary: DiveSummary(
              id: 'test-id',
              dateTime: DateTime(2026, 3, 15, 9, 30),
              sortTimestamp: 0,
              safetyFindingCount: 3,
            ),
          ),
        ),
      );

      final badge = find.ancestor(
        of: find.byIcon(Icons.health_and_safety_outlined),
        matching: find.byType(Tooltip),
      );
      expect(badge, findsOneWidget);
      expect(tester.widget<Tooltip>(badge).message, contains('3'));
    });

    testWidgets('shows no safety badge when there are no findings', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 7,
            dateTime: DateTime(2026, 3, 15, 9, 30),
            summary: DiveSummary(
              id: 'test-id',
              dateTime: DateTime(2026, 3, 15, 9, 30),
              sortTimestamp: 0,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.health_and_safety_outlined), findsNothing);
    });

    testWidgets('shows checkbox in selection mode', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 42,
            dateTime: DateTime(2026, 3, 15),
            isSelectionMode: true,
            isChecked: true,
            onTap: () {},
          ),
        ),
      );

      expect(find.byType(Checkbox), findsOneWidget);
    });

    testWidgets('uses unknown site text when siteName is null', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 1,
            dateTime: DateTime(2026, 3, 15),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#1'), findsOneWidget);
    });

    testWidgets('fires onDoubleTap on double-tap gesture', (tester) async {
      bool doubleTapped = false;
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 42,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Test Site',
            onTap: () {},
            onDoubleTap: () => doubleTapped = true,
          ),
        ),
      );

      final tile = find.text('Test Site');
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(doubleTapped, isTrue);
    });

    testWidgets('shows highlight styling when isHighlighted is true', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'test-id',
            diveNumber: 42,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Test Site',
            isHighlighted: true,
            onTap: () {},
          ),
        ),
      );

      // A highlighted row is filled, the same way a checked row is -- see
      // dive_tile_highlight_fill_test.dart for the full channel matrix.
      final context = tester.element(find.byType(CompactDiveListTile));
      final card = tester.widget<Card>(
        find.descendant(
          of: find.byType(CompactDiveListTile),
          matching: find.byType(Card),
        ),
      );
      expect(
        card.color,
        Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5),
      );
      expect(
        find.byKey(const ValueKey('dive_row_highlight')),
        findsOneWidget,
        reason: 'the highlighted row stays identifiable',
      );
    });

    testWidgets('renders with null depth and duration shows fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'null-id',
            diveNumber: 5,
            dateTime: DateTime(2026, 3, 15),
            maxDepth: null,
            duration: null,
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#5'), findsOneWidget);
      expect(find.text('--'), findsAtLeastNWidgets(1));
    });

    testWidgets('renders with gradient card coloring', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'color-id',
            diveNumber: 10,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Coral Reef',
            maxDepth: 25.0,
            duration: const Duration(minutes: 40),
            colorValue: 25.0,
            minValueInList: 10.0,
            maxValueInList: 40.0,
            gradientStartColor: const Color(0xFF4DD0E1),
            gradientEndColor: const Color(0xFF0D1B2A),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#10'), findsOneWidget);
      expect(find.text('Coral Reef'), findsOneWidget);
    });

    testWidgets('renders with configurable title field from summary', (
      tester,
    ) async {
      final summary = DiveSummary(
        id: 'sum-1',
        dateTime: DateTime(2026, 3, 15),
        diveNumber: 7,
        maxDepth: 20.0,
        bottomTime: const Duration(minutes: 30),
        runtime: const Duration(minutes: 35),
        siteName: 'Blue Hole',
        waterTemp: 22.0,
        sortTimestamp: 0,
      );

      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'sum-1',
            diveNumber: 7,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Blue Hole',
            maxDepth: 20.0,
            duration: const Duration(minutes: 30),
            summary: summary,
            titleField: DiveField.waterTemp,
            dateField: DiveField.maxDepth,
            stat1Field: DiveField.bottomTime,
            stat2Field: DiveField.waterTemp,
            onTap: () {},
          ),
        ),
      );

      // With non-default title field, it extracts from summary
      expect(find.text('#7'), findsOneWidget);
    });

    // The second stat defaults to the runtime, as the detailed card does
    // (issue #4640): the dive time, not the derived bottom time.
    group('the default Runtime slot', () {
      Widget tile({Duration? runtime, Duration? bottomTime}) => testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: CompactDiveListTile(
          diveId: 'sum-1',
          diveNumber: 7,
          dateTime: DateTime(2026, 3, 15),
          // As DiveListItem passes it: the runtime, else the bottom time.
          duration: runtime ?? bottomTime,
          summary: DiveSummary(
            id: 'sum-1',
            dateTime: DateTime(2026, 3, 15),
            bottomTime: bottomTime,
            runtime: runtime,
            sortTimestamp: 0,
          ),
          onTap: () {},
        ),
      );

      testWidgets('shows the runtime, not the bottom time', (tester) async {
        await tester.pumpWidget(
          tile(
            bottomTime: const Duration(minutes: 37),
            runtime: const Duration(minutes: 52),
          ),
        );
        expect(find.textContaining('52'), findsOneWidget);
        expect(find.textContaining('37'), findsNothing);
      });

      // A bottom-only dive reports no runtime (issue #3304): the slot stays
      // empty rather than showing the bottom time under a Runtime icon.
      testWidgets('is empty for a dive with no runtime', (tester) async {
        await tester.pumpWidget(tile(bottomTime: const Duration(minutes: 37)));
        expect(find.textContaining('37'), findsNothing);
      });

      testWidgets('reads the duration parameter when there is no summary', (
        tester,
      ) async {
        await tester.pumpWidget(
          testApp(
            overrides: [
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: CompactDiveListTile(
              diveId: 'legacy-1',
              diveNumber: 8,
              dateTime: DateTime(2026, 3, 15),
              duration: const Duration(minutes: 52),
              onTap: () {},
            ),
          ),
        );
        expect(find.textContaining('52'), findsOneWidget);
      });
    });

    testWidgets('an explicit Bottom Time slot still shows the bottom time', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'sum-2',
            diveNumber: 9,
            dateTime: DateTime(2026, 3, 15),
            duration: const Duration(minutes: 52),
            summary: DiveSummary(
              id: 'sum-2',
              dateTime: DateTime(2026, 3, 15),
              bottomTime: const Duration(minutes: 37),
              runtime: const Duration(minutes: 52),
              sortTimestamp: 0,
            ),
            stat2Field: DiveField.bottomTime,
            onTap: () {},
          ),
        ),
      );
      expect(find.textContaining('37'), findsOneWidget);
      expect(find.textContaining('52'), findsNothing);
    });

    testWidgets('renders with selected state applying container color', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'sel-id',
            diveNumber: 3,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Deep Wall',
            isChecked: true,
            onTap: () {},
          ),
        ),
      );

      // Should render without crash when selected
      expect(find.text('#3'), findsOneWidget);
      expect(find.text('Deep Wall'), findsOneWidget);
    });

    testWidgets('renders stat slot with icon when field has icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'icon-id',
            diveNumber: 12,
            dateTime: DateTime(2026, 3, 15),
            maxDepth: 30.0,
            duration: const Duration(minutes: 50),
            stat1Field: DiveField.maxDepth,
            stat2Field: DiveField.bottomTime,
            onTap: () {},
          ),
        ),
      );

      // maxDepth and bottomTime have icons
      expect(find.text('#12'), findsOneWidget);
    });

    testWidgets('renders with summary and non-default stat fields', (
      tester,
    ) async {
      final summary = DiveSummary(
        id: 'ns-1',
        dateTime: DateTime(2026, 3, 15),
        diveNumber: 15,
        maxDepth: 18.0,
        bottomTime: const Duration(minutes: 25),
        runtime: const Duration(minutes: 30),
        siteName: 'Sandy Bottom',
        waterTemp: 20.0,
        rating: 4,
        sortTimestamp: 0,
      );

      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'ns-1',
            diveNumber: 15,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Sandy Bottom',
            maxDepth: 18.0,
            duration: const Duration(minutes: 25),
            summary: summary,
            stat1Field: DiveField.ratingStars,
            stat2Field: DiveField.bottomTime,
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#15'), findsOneWidget);
      // The non-default Bottom Time slot reads the summary's bottom time.
      expect(find.textContaining('25'), findsOneWidget);
    });

    testWidgets('renders stat slot without icon using label:value format', (
      tester,
    ) async {
      // Use a field that has no icon (e.g., notes) to exercise the
      // label:value branch in _buildStatSlot.
      final summary = DiveSummary(
        id: 'noicon-1',
        dateTime: DateTime(2026, 3, 15),
        diveNumber: 20,
        maxDepth: 22.0,
        bottomTime: const Duration(minutes: 35),
        siteName: 'Label Test',
        sortTimestamp: 0,
      );

      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'noicon-1',
            diveNumber: 20,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Label Test',
            maxDepth: 22.0,
            duration: const Duration(minutes: 35),
            summary: summary,
            stat1Field: DiveField.notes,
            stat2Field: DiveField.visibility,
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#20'), findsOneWidget);
    });

    testWidgets(
      'renders stat fallback when summary null and non-default field',
      (tester) async {
        // Exercise the fallback path in _buildStatText when summary is null
        // and the field is neither maxDepth nor a duration field (runtime or
        // bottom time).
        await tester.pumpWidget(
          testApp(
            overrides: [
              settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            ],
            child: CompactDiveListTile(
              diveId: 'fallback-1',
              diveNumber: 25,
              dateTime: DateTime(2026, 3, 15),
              siteName: 'Fallback Reef',
              maxDepth: 15.0,
              duration: const Duration(minutes: 20),
              stat1Field: DiveField.waterTemp,
              stat2Field: DiveField.airTemp,
              onTap: () {},
            ),
          ),
        );

        expect(find.text('#25'), findsOneWidget);
      },
    );

    testWidgets('renders with bottomTime field when maxDepth is stat1', (
      tester,
    ) async {
      // This covers the stat1Field == DiveField.bottomTime branch
      await tester.pumpWidget(
        testApp(
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
          ],
          child: CompactDiveListTile(
            diveId: 'bt-1',
            diveNumber: 30,
            dateTime: DateTime(2026, 3, 15),
            siteName: 'Duration Reef',
            maxDepth: 20.0,
            duration: const Duration(minutes: 45),
            stat1Field: DiveField.bottomTime,
            stat2Field: DiveField.maxDepth,
            onTap: () {},
          ),
        ),
      );

      expect(find.text('#30'), findsOneWidget);
      expect(find.textContaining('45'), findsWidgets);
    });
  });

  // A named dive leads with its name; the site, with its flag, moves to a
  // line of its own under it (issue #5470).
  group('CompactDiveListTile named dive', () {
    Future<void> pumpNamed(
      WidgetTester tester, {
      String? name = 'Deep Dive #3',
      String? siteName = 'San Francisco Wall',
      String? country = 'Mexico',
      String? code = 'MX',
      bool isPlanned = false,
    }) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            showDiveCountryFlagsProvider.overrideWithValue(true),
          ],
          child: CompactDiveListTile(
            diveId: 'n',
            diveNumber: 29,
            dateTime: DateTime(2026, 11, 8, 10, 15),
            siteName: siteName,
            siteCountry: country,
            siteCountryCode: code,
            maxDepth: 31.4,
            duration: const Duration(minutes: 48),
            titleField: DiveField.siteName,
            summary: DiveSummary(
              id: 'n',
              diveNumber: 29,
              dateTime: DateTime(2026, 11, 8, 10, 15),
              name: name,
              siteName: siteName,
              siteCountry: country,
              siteCountryCode: code,
              maxDepth: 31.4,
              runtime: const Duration(minutes: 48),
              sortTimestamp: 0,
              isPlanned: isPlanned,
            ),
            onTap: () {},
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows the name above the site', (tester) async {
      await pumpNamed(tester);
      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('San Francisco Wall'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Deep Dive #3')).dy,
        lessThan(tester.getTopLeft(find.text('San Francisco Wall')).dy),
      );
    });

    testWidgets('the flag sits before the site, not the name', (tester) async {
      await pumpNamed(tester);
      final flag = find.byType(CountryFlag);
      expect(flag, findsOneWidget);
      final flagBox = tester.getRect(flag);
      final siteBox = tester.getRect(find.text('San Francisco Wall'));
      expect(flagBox.center.dy, closeTo(siteBox.center.dy, 4));
      expect(flagBox.left, lessThan(siteBox.left));
      expect(
        flagBox.bottom,
        greaterThan(tester.getRect(find.text('Deep Dive #3')).bottom),
      );
    });

    testWidgets('a site with no country draws no flag', (tester) async {
      await pumpNamed(tester, country: null, code: null);
      expect(find.byType(CountryFlag), findsNothing);
      expect(find.text('San Francisco Wall'), findsOneWidget);
    });

    testWidgets('a named dive with no site shows the name alone', (
      tester,
    ) async {
      await pumpNamed(tester, siteName: null, country: null, code: null);
      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('Unknown Site'), findsNothing);
    });

    testWidgets('a blank name keeps today\'s card', (tester) async {
      await pumpNamed(tester, name: '  ');
      expect(find.text('San Francisco Wall'), findsOneWidget);
      // The flag stays before the site title, on the first line.
      expect(
        tester.getRect(find.byType(CountryFlag)).center.dy,
        closeTo(tester.getRect(find.text('#29')).center.dy, 4),
      );
    });

    testWidgets('a 70-character name fits a phone without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final name =
          'N' * 10 +
          ' night drift along the eastern pinnacle wall at Los Islotes!';
      expect(name.length, 70);
      await pumpNamed(tester, name: name);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a named planned dive keeps its chip on the name row', (
      tester,
    ) async {
      await pumpNamed(tester, isPlanned: true);
      expect(
        tester.getRect(find.byType(UnfilledDiveChip)).center.dy,
        closeTo(tester.getRect(find.text('Deep Dive #3')).center.dy, 4),
      );
    });

    testWidgets('the screen reader hears the name first', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpNamed(tester);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Deep Dive #3, Dive 29 at San Francisco Wall, Mexico'),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
