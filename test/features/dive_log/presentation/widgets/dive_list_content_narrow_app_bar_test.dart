import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'package:submersion/shared/widgets/festive/festive_note.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// #3076: the app bar's title was squeezed to a few characters by four
/// action icons (map, search, sort, overflow) on any host narrower than the
/// fixed 440dp master-detail pane (`_buildCompactAppBar`) or a narrow phone
/// (`_buildAppBar`). Sort folds into the existing overflow menu below that
/// width instead, freeing room for the title; wide hosts are unaffected.
class _MockPaginatedNotifier
    extends StateNotifier<AsyncValue<PaginatedDiveListState>>
    implements PaginatedDiveListNotifier {
  _MockPaginatedNotifier(List<DiveSummary> dives)
    : super(
        AsyncValue.data(PaginatedDiveListState(dives: dives, hasMore: false)),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<Widget> buildContent({
    required bool showAppBar,
    bool pushed = false,
    bool showBackButton = false,
  }) async {
    final summaries = [
      DiveSummary.fromDive(
        Dive(id: 'd1', dateTime: DateTime(2026, 3, 15), diveNumber: 1),
      ),
    ];
    final base = await getBaseOverrides();

    return testApp(
      locale: const Locale('en'),
      overrides: [
        ...base,
        diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
        diveFilterProvider.overrideWith((ref) => const DiveFilterState()),
        paginatedDiveListProvider.overrideWith(
          (ref) => _MockPaginatedNotifier(summaries),
        ),
      ],
      child: pushed
          ? Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DiveListContent(showAppBar: showAppBar),
                  ),
                ),
                child: const Text('Open'),
              ),
            )
          : DiveListContent(
              showAppBar: showAppBar,
              showBackButton: showBackButton,
            ),
    );
  }

  testWidgets('a wide standalone app bar keeps Sort as its own icon', (
    tester,
  ) async {
    await tester.pumpWidget(await buildContent(showAppBar: true));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.sort), findsOneWidget);
  });

  testWidgets('a narrow standalone app bar folds Sort into the overflow menu', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(await buildContent(showAppBar: true));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.sort), findsNothing);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Sort'), findsOneWidget);
  });

  testWidgets('a festival mark leaves the title whole, or moves to the menu', (
    tester,
  ) async {
    addTearDown(applyGlobalTestDefaults);
    FestiveCalendar.enabled = true;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final width in [360.0, 412.0]) {
      tester.view.physicalSize = Size(width, 800);
      final content = await buildContent(showAppBar: true);
      await withClock(Clock.fixed(DateTime(2027, 12, 25)), () async {
        await tester.pumpWidget(content);
        await tester.pumpAndSettle();

        // The room the title gets, not whether it fits: the test font is far
        // wider than the app's. A long title such as the German one needs
        // about 120, and the section icon 32 more.
        final title = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text('Dives').first,
            matching: find.byType(RichText),
          ),
        );
        final room = title.constraints.maxWidth;
        expect(room, greaterThanOrEqualTo(width < 400 ? 120 : 152));
        if (width < 400) {
          expect(find.byType(FestiveAction), findsNothing);
          await tester.tap(find.byIcon(Icons.more_vert));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Today: Christmas'));
        } else {
          await tester.tap(find.byType(FestiveAction));
        }
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('a back button folds the festival mark on a wider phone', (
    tester,
  ) async {
    addTearDown(applyGlobalTestDefaults);
    FestiveCalendar.enabled = true;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final (width, folds) in [(412.0, true), (470.0, false)]) {
      tester.view.physicalSize = Size(width, 800);
      final content = await buildContent(showAppBar: true, pushed: true);
      await withClock(Clock.fixed(DateTime(2027, 12, 25)), () async {
        await tester.pumpWidget(content);
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsOneWidget);
        expect(
          find.byType(FestiveAction),
          folds ? findsNothing : findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('the compact bar folds the festival mark in a narrow pane', (
    tester,
  ) async {
    addTearDown(applyGlobalTestDefaults);
    FestiveCalendar.enabled = true;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final (width, hasBack, folds) in [
      (360.0, false, true),
      (440.0, false, false),
      (440.0, true, true),
    ]) {
      tester.view.physicalSize = Size(width, 800);
      final content = await buildContent(
        showAppBar: false,
        showBackButton: hasBack,
      );
      await withClock(Clock.fixed(DateTime(2027, 12, 25)), () async {
        await tester.pumpWidget(content);
        await tester.pumpAndSettle();
        expect(
          find.byType(BackButton),
          hasBack ? findsOneWidget : findsNothing,
        );
        if (folds) {
          expect(find.byType(FestiveAction), findsNothing);
          await tester.tap(find.byIcon(Icons.more_vert));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Today: Christmas'));
        } else {
          await tester.tap(find.byType(FestiveAction));
        }
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('the folded Sort menu entry opens the sort sheet', (
    tester,
  ) async {
    // 400dp, not 360dp: still well under the 480dp fold threshold, but
    // wide enough to dodge an unrelated, pre-existing overflow in
    // SortBottomSheet's own row at very narrow widths (not part of #3076).
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(await buildContent(showAppBar: true));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();

    expect(find.text('Sort Dives'), findsOneWidget);
  });

  testWidgets('a wide master-detail compact bar keeps Sort as its own icon', (
    tester,
  ) async {
    await tester.pumpWidget(await buildContent(showAppBar: false));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.sort), findsOneWidget);
  });

  testWidgets('a narrow master-detail compact bar (the fixed 440dp side pane) '
      'folds Sort into the overflow menu', (tester) async {
    final base = await getBaseOverrides();
    final summaries = [
      DiveSummary.fromDive(
        Dive(id: 'd1', dateTime: DateTime(2026, 3, 15), diveNumber: 1),
      ),
    ];

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          diveFilterProvider.overrideWith((ref) => const DiveFilterState()),
          paginatedDiveListProvider.overrideWith(
            (ref) => _MockPaginatedNotifier(summaries),
          ),
        ],
        // The real master pane fixes its width at kRefinePanelSideWidth's
        // sibling constant for the dive list master-detail pane (440dp,
        // see MasterDetailScaffold), well below the 480dp fold threshold.
        child: const SizedBox(
          width: 440,
          height: 800,
          child: DiveListContent(showAppBar: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.sort), findsNothing);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Sort'), findsOneWidget);
  });

  testWidgets("the compact bar's folded Sort menu entry opens the sort sheet", (
    tester,
  ) async {
    final base = await getBaseOverrides();
    final summaries = [
      DiveSummary.fromDive(
        Dive(id: 'd1', dateTime: DateTime(2026, 3, 15), diveNumber: 1),
      ),
    ];

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...base,
          diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          diveFilterProvider.overrideWith((ref) => const DiveFilterState()),
          paginatedDiveListProvider.overrideWith(
            (ref) => _MockPaginatedNotifier(summaries),
          ),
        ],
        // 440dp, not 360dp: the real master pane's own width, wide enough
        // to dodge the unrelated SortBottomSheet overflow at very narrow
        // widths (see the standalone-bar test above for the same reason).
        child: const SizedBox(
          width: 440,
          height: 800,
          child: DiveListContent(showAppBar: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort'));
    await tester.pumpAndSettle();

    expect(find.text('Sort Dives'), findsOneWidget);
  });
}
