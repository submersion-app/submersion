import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_issue_marker_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_kit.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_summary.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_warnings_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../helpers/info_sheets.dart';
import '../../../helpers/material_fonts.dart';
import '../../../helpers/test_app.dart';

/// Roboto under a name of its own, so the widths here are the ones a phone
/// draws and no other test file's text changes.
const _family = 'PlanResultsSummaryRoboto';

/// Registered in the middle of a test, to stand in for a font that arrives
/// after the first frame. The engine cannot unload it, so one test alone
/// draws with it.
const _lateFamily = 'PlanResultsSummaryLateRoboto';

/// Grows small text by [factor] and leaves large text alone, as Android 14
/// and later do.
class _NonLinearTextScaler extends TextScaler {
  const _NonLinearTextScaler(this.factor);

  final double factor;

  @override
  double scale(double fontSize) =>
      fontSize >= 100 ? fontSize : fontSize * factor;

  @override
  double get textScaleFactor => factor;
}

/// The outcome the summary and its warnings sheet read, for a test to replace
/// while the sheet is open.
final _shownOutcomeProvider = StateProvider<PlanOutcome>((ref) => _outcome());

const _bailoutGasOut = PlanIssue(
  type: PlanIssueType.bailoutGasOut,
  severity: PlanIssueSeverity.critical,
  message: 'Bailout gas out',
  value: -20,
);

/// One warning of every type, as many rows as the sheet can ever hold.
final _everyIssue = [
  for (final type in PlanIssueType.values)
    PlanIssue(
      type: type,
      severity: PlanIssueSeverity.warning,
      message: type.name,
      value: 10,
      threshold: 5,
      atDepth: 10,
    ),
];

PlanOutcome _outcome({
  bool deco = true,
  bool warnings = true,
  List<PlanIssue>? issues,
}) => PlanOutcome(
  runtimeSeconds: 3060,
  maxDepth: 40,
  ndlAtBottom: 600,
  ttsAtBottom: 1500,
  stops: deco
      ? const [
          PlanStop(
            depthMeters: 5,
            durationSeconds: 660,
            gasFO2: 0.5,
            gasFHe: 0,
            arrivalRuntimeSeconds: 2100,
          ),
        ]
      : const [],
  segmentOutcomes: const [],
  tankUsages: const [],
  cnsEnd: 15,
  otuTotal: 10,
  // Repeated occurrences of one issue must still count as one warning.
  issues:
      issues ??
      (warnings
          ? const [
              PlanIssue(
                type: PlanIssueType.cnsWarning,
                severity: PlanIssueSeverity.warning,
                message: 'CNS limit',
                value: 85,
                threshold: 80,
              ),
              PlanIssue(
                type: PlanIssueType.cnsWarning,
                severity: PlanIssueSeverity.warning,
                message: 'CNS limit',
                value: 90,
                threshold: 80,
              ),
            ]
          : const []),
  endTissue: const BuhlmannState(compartments: []),
  surfacedTissue: const BuhlmannState(compartments: []),
  tissueTimeline: const [],
  ceilingTrace: const [],
);

List<dynamic> _overrides(PlanOutcome outcome) => [
  _shownOutcomeProvider.overrideWith((ref) => outcome),
  activePlanOutcomeProvider.overrideWith(
    (ref) => ref.watch(_shownOutcomeProvider),
  ),
  planIssueMarkersProvider.overrideWithValue(const []),
  highlightedPlanIssuesProvider.overrideWith((ref) => const {}),
  unitFormatterProvider.overrideWithValue(const UnitFormatter(AppSettings())),
];

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  double textScale = 1,
  TextScaler? textScaler,
  bool boldText = false,
  double? letterSpacing,
  double? wordSpacing,
  String fontFamily = _family,
  Locale locale = const Locale('en'),
  bool deco = true,
  bool warnings = true,
  List<PlanIssue>? issues,
}) async {
  final outcome = _outcome(deco: deco, warnings: warnings, issues: issues);
  await tester.pumpWidget(
    testApp(
      locale: locale,
      overrides: _overrides(outcome),
      child: MediaQuery(
        data: MediaQueryData(
          textScaler: textScaler ?? TextScaler.linear(textScale),
          boldText: boldText,
          letterSpacingOverride: letterSpacing,
          wordSpacingOverride: wordSpacing,
        ),
        child: Theme(
          data: ThemeData(fontFamily: fontFamily),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: PlanResultsSummary(outcome: outcome),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Every word in the summary that is drawn over more than one line.
List<String> _brokenWords(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byType(PlanResultsSummary),
    matching: find.byType(RichText),
  );
  return [
    for (final element in texts.evaluate())
      if (element.renderObject case final RenderParagraph paragraph)
        for (final word in RegExp(
          r'\S+',
        ).allMatches(paragraph.text.toPlainText()))
          if (paragraph
                  .getBoxesForSelection(
                    TextSelection(
                      baseOffset: word.start,
                      extentOffset: word.end,
                    ),
                  )
                  .map((box) => box.top.round())
                  .toSet()
                  .length >
              1)
            word.group(0)!,
  ];
}

void main() {
  late ByteData lateFont;
  setUpAll(() async {
    lateFont = await materialFont('Roboto-Regular');
    await (FontLoader(_family)
          ..addFont(materialFont('Roboto-Regular'))
          ..addFont(materialFont('Roboto-Medium'))
          ..addFont(materialFont('Roboto-Bold')))
        .load();
  });

  for (final width in [296.0, 366.0, 776.0]) {
    testWidgets('four metrics stay in one compact row at width $width', (
      tester,
    ) async {
      await _pump(tester, width: width);

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(PlanResultsSummary)).height,
        lessThanOrEqualTo(80),
      );
      final values = ["51'", "25'", '15%', '1'];
      final baseline = tester.getBottomLeft(find.text(values.first)).dy;
      for (final value in values) {
        expect(find.text(value), findsOneWidget);
        expect(tester.getBottomLeft(find.text(value)).dy, baseline);
      }
    });
  }

  for (final locale in [
    const Locale('en'),
    const Locale('pt'),
    const Locale('de'),
  ]) {
    testWidgets('larger text and $locale labels fit without clipping', (
      tester,
    ) async {
      await _pump(tester, width: 296, textScale: 2, locale: locale);

      expect(tester.takeException(), isNull);
      expect(find.text("51'"), findsOneWidget);
      expect(find.text('15%'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('15%')).dy,
        greaterThan(tester.getBottomLeft(find.text("51'")).dy),
      );
    });
  }

  // 296 is the desktop pane's 320 px less its padding.
  for (final width in [296.0, 336.0, 366.0]) {
    for (final deco in [true, false]) {
      testWidgets('no word is split at width $width in any language, '
          '${deco ? 'TTS' : 'NDL'} shown', (tester) async {
        for (final locale in AppLocalizations.supportedLocales) {
          await _pump(tester, width: width, locale: locale, deco: deco);
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: '$locale');
          expect(_brokenWords(tester), isEmpty, reason: '$locale');
          final first = find.text("51'");
          final last = find.text('1');
          expect(
            tester.getBottomLeft(last).dy,
            tester.getBottomLeft(first).dy,
            reason: '$locale keeps one row',
          );
        }
      });
    }
  }

  testWidgets('large text on Android 14 wraps to two rows, no word split', (
    tester,
  ) async {
    await _pump(
      tester,
      width: 366,
      textScaler: const _NonLinearTextScaler(2),
      locale: const Locale('en'),
    );

    expect(tester.takeException(), isNull);
    expect(_brokenWords(tester), isEmpty);
    expect(
      tester.getTopLeft(find.text('15%')).dy,
      greaterThan(tester.getBottomLeft(find.text("51'")).dy),
    );
  });

  testWidgets('a word too long for two columns gets a row of its own', (
    tester,
  ) async {
    await _pump(tester, width: 296, textScale: 2, locale: const Locale('nl'));

    expect(tester.takeException(), isNull);
    expect(_brokenWords(tester), isEmpty);
  });

  testWidgets('system bold text is measured as it is drawn', (tester) async {
    await _pump(tester, width: 296, locale: const Locale('fr'), boldText: true);

    expect(tester.takeException(), isNull);
    expect(_brokenWords(tester), isEmpty);
  });

  // A browser's own text spacing, at the size WCAG 1.4.12 asks pages to bear.
  for (final width in [296.0, 366.0]) {
    testWidgets('text spacing from the browser is measured as it is drawn '
        'at width $width', (tester) async {
      for (final locale in AppLocalizations.supportedLocales) {
        await _pump(
          tester,
          width: width,
          locale: locale,
          letterSpacing: 0.12 * 16,
          wordSpacing: 0.16 * 16,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: '$locale');
        expect(_brokenWords(tester), isEmpty, reason: '$locale');
      }
    });
  }

  // A theme's own font, or a web fallback for a language's glyphs, can finish
  // loading while the planner is on screen.
  testWidgets('a font that arrives late is measured again', (tester) async {
    final summary = find.byType(PlanResultsSummary);
    await _pump(
      tester,
      width: 296,
      fontFamily: _lateFamily,
      locale: const Locale('nl'),
    );
    await tester.pumpAndSettle();
    // The test font's wide letters need two rows.
    expect(tester.getSize(summary).height, greaterThan(100));

    await tester.runAsync(
      () => (FontLoader(_lateFamily)..addFont(Future.value(lateFont))).load(),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.getSize(summary).height, lessThanOrEqualTo(80));
    expect(_brokenWords(tester), isEmpty);
  });

  testWidgets('no-deco plans show NDL and an unaccented zero warning count', (
    tester,
  ) async {
    await _pump(tester, deco: false, warnings: false);

    expect(find.text('NDL'), findsOneWidget);
    expect(find.text("10'"), findsOneWidget);
    expect(find.text('TTS'), findsNothing);
    expect(find.text('0'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
  });

  testWidgets('warning count opens the grouped warning details', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();

    expect(find.byType(PlanWarningsSection), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a screen reader follows keyboard focus to the warnings', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel("Runtime: 51'")),
      isSemantics(label: "Runtime: 51'", isButton: false, hasTapAction: false),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Warnings: 1')),
      isSemantics(
        label: 'Warnings: 1',
        isButton: true,
        isFocusable: true,
        isFocused: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(PlanWarningsSection), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a warning that arrives while the sheet is open joins it', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    final rows = find.descendant(
      of: find.byType(PlanWarningsSection),
      matching: find.byType(PlanWarningRow),
    );
    expect(rows, findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanWarningsSection)),
    );
    container.read(_shownOutcomeProvider.notifier).state = _outcome(
      issues: [..._outcome().issues, _bailoutGasOut],
    );
    await tester.pumpAndSettle();

    expect(rows, findsNWidgets(2));
  });

  testWidgets('a long warnings list still closes by dragging its handle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, width: 366, issues: _everyIssue);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    final list = find.ancestor(
      of: find.byType(PlanWarningsSection),
      matching: find.byType(SingleChildScrollView),
    );
    // Capped, with the page still showing above it to tap, and more to
    // scroll to inside it.
    expect(tester.getSize(list).height, lessThanOrEqualTo(700 * 0.85));
    expect(
      tester.getSize(find.byType(PlanWarningsSection)).height,
      greaterThan(700),
    );

    await tester.dragFrom(
      tester.getTopLeft(sheet) + Offset(tester.getSize(sheet).width / 2, 16),
      const Offset(0, 600),
    );
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets("a long warnings list leaves some of the page to tap in the "
      "app's phone shell", (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);
    final outcome = _outcome(issues: _everyIssue);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: _overrides(outcome),
        // The shell's own navigator, which ends above the navigation bar.
        child: Scaffold(
          body: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(),
                body: PlanResultsSummary(outcome: outcome),
              ),
            ),
          ),
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.map), label: 'Dives'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(tester.getTopLeft(sheet).dy, greaterThan(70));
    expect(
      find.text('Dives').hitTestable(),
      findsNothing,
      reason: 'the sheet covers the navigation bar',
    );

    // Just under the status bar, on the page above the sheet.
    await tester.tapAt(const Offset(195, 60));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('summary help keeps a 48 px target and opens the results info', (
    tester,
  ) async {
    await _pump(tester);
    expect(tester.getSize(find.byType(InfoButton)), const Size(48, 48));
    expect(await openEveryInfoSheet(tester), 1);
  });
}
