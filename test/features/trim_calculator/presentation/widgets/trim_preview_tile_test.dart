import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_figure_painter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_preview_tile.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../dive_log/presentation/widgets/buoyancy_outcome_fixture.dart';

/// The small trim figure on a dive's Weights and buoyancy card, which opens
/// the Trim Calculator (issue #5976).
void main() {
  const units = UnitFormatter(AppSettings());
  final dive = Dive(
    id: 'd1',
    dateTime: DateTime.utc(2026, 3, 15, 10),
    profile: const [
      DiveProfilePoint(timestamp: 0, depth: 0),
      DiveProfilePoint(timestamp: 30, depth: 5),
      DiveProfilePoint(timestamp: 60, depth: 5),
    ],
    weights: const [
      DiveWeight(
        id: 'w1',
        diveId: 'd1',
        weightType: WeightType.integrated,
        amountKg: 4,
      ),
      DiveWeight(
        id: 'w2',
        diveId: 'd1',
        weightType: WeightType.trimWeights,
        amountKg: 2,
      ),
    ],
  );

  // The test font is as wide in bold as in regular; the bold-text test needs
  // a family whose bold is wider, as a phone's is.
  const inter = 'TrimTileInter';
  setUpAll(() async {
    final loader = FontLoader(inter);
    for (final weight in ['Medium', 'ExtraBold']) {
      final bytes = File(
        p.join('scripts', 'brand', 'fonts', 'InterDisplay-$weight.ttf'),
      ).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester, {
    VoidCallback? onPressed,
    double width = 400,
    Locale locale = const Locale('en'),
    DiverWeightEntry? body,
    Dive? shown,
    BuoyancyTwinOutcome? outcome,
    TextScaler? textScaler,
    bool? boldText,
    String? fontFamily,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          latestDiverWeightProvider.overrideWith((ref) async => body),
          latestDiverHeightProvider.overrideWith((ref) async => body?.heightCm),
          diverBodyProfileProvider.overrideWith(
            (ref) async => (sex: null, ageYears: null),
          ),
        ],
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: ThemeData(fontFamily: fontFamily),
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: textScaler, boldText: boldText),
                child: child!,
              ),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: TrimPreviewTile(
                    dive: shown ?? dive,
                    outcome: outcome ?? buoyancyOutcome(),
                    units: units,
                    onPressed: onPressed ?? () {},
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TrimFigure figureOf(WidgetTester tester) =>
      tester.widget<TrimFigure>(find.byType(TrimFigure));

  String verdictOf(WidgetTester tester) =>
      trimVerdictLine(figureOf(tester).result, AppLocalizationsEn());

  testWidgets('shows the trim verdict and Check trim', (tester) async {
    await pump(tester);

    expect(find.text('Check trim'), findsOneWidget);
    expect(find.text(verdictOf(tester)), findsOneWidget);
  });

  testWidgets('draws the figure without labels', (tester) async {
    await pump(tester);

    final painter =
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(TrimFigure),
                    matching: find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is TrimFigurePainter,
                    ),
                  ),
                )
                .painter!
            as TrimFigurePainter;
    expect(figureOf(tester).scene.elements, isNotEmpty);
    expect(painter.chips, isEmpty);
  });

  testWidgets('with no profile cursor shows the safety-stop check', (
    tester,
  ) async {
    await pump(tester);

    // The fixture's verdict is anchored at 60 s.
    expect(figureOf(tester).scene.timestamp, 60);
  });

  testWidgets('follows the profile cursor, and back to the stop when it '
      'clears', (tester) async {
    await pump(tester);

    container.read(profileTrackingIndexProvider('d1').notifier).state = 1;
    await tester.pump();
    expect(figureOf(tester).scene.timestamp, 30);

    container.read(profileTrackingIndexProvider('d1').notifier).state = null;
    await tester.pump();
    expect(figureOf(tester).scene.timestamp, 60);
  });

  testWidgets('a cursor past the profile reads as no cursor', (tester) async {
    await pump(tester);

    container.read(profileTrackingIndexProvider('d1').notifier).state = 9;
    await tester.pump();
    expect(figureOf(tester).scene.timestamp, 60);
  });

  testWidgets('with no model samples the cursor leaves the trim at the stop, '
      'as the buoyancy readout does', (tester) async {
    // The chart can draw a profile the model never read.
    await pump(tester, outcome: buoyancyOutcome(samples: const []));
    final atStop = figureOf(tester).scene;
    expect(atStop.suitLiftKg, greaterThan(0));

    container.read(profileTrackingIndexProvider('d1').notifier).state = 1;
    await tester.pump();
    expect(figureOf(tester).scene.timestamp, atStop.timestamp);
    expect(figureOf(tester).scene.suitLiftKg, atStop.suitLiftKg);
  });

  for (final type in [WeightType.mixed, WeightType.belt]) {
    final known = type != WeightType.mixed;
    testWidgets(
      '${type.name} lead ${known ? 'adds no note' : 'says its spot '
                'is not known'} under the verdict',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pump(
          tester,
          shown: Dive(
            id: 'd1',
            dateTime: DateTime.utc(2026, 3, 15, 10),
            weights: [
              DiveWeight(id: 'w1', diveId: 'd1', weightType: type, amountKg: 6),
            ],
          ),
        );

        expect(find.text(verdictOf(tester)), findsOneWidget);
        expect(
          find.text('Lead: spot not known'),
          known ? findsNothing : findsOneWidget,
        );
        // A screen reader hears it with the verdict.
        expect(
          tester.getSemantics(find.byType(TrimPreviewTile)).label,
          known
              ? isNot(contains('spot not known'))
              : contains('Lead: spot not known'),
        );
        handle.dispose();
      },
    );
  }

  testWidgets('with no lead recorded says so instead of a verdict', (
    tester,
  ) async {
    await pump(
      tester,
      shown: Dive(id: 'd1', dateTime: DateTime.utc(2026, 3, 15, 10)),
      outcome: buoyancyOutcome(leadKg: 0, droppableLeadKg: 0),
    );

    expect(find.text(verdictOf(tester)), findsNothing);
    expect(find.text('Lead: Not recorded'), findsOneWidget);
    // Still the way into the calculator.
    expect(find.byType(TrimFigure), findsOneWidget);
    expect(find.text('Check trim'), findsOneWidget);
  });

  testWidgets("poses the diver's own body, as the calculator does", (
    tester,
  ) async {
    await pump(
      tester,
      body: DiverWeightEntry(
        id: 'b1',
        diverId: 'diver',
        measuredAt: DateTime.utc(2026, 3, 1),
        weightKg: 92,
        heightCm: 186,
        createdAt: DateTime.utc(2026, 3, 1),
        updatedAt: DateTime.utc(2026, 3, 1),
      ),
    );

    expect(figureOf(tester).scene.body.heightM, closeTo(1.86, 1e-9));
    expect(figureOf(tester).scene.body.massKg, 92);
  });

  testWidgets('draws the figure on the card, edged in outline, with no '
      'fill of its own', (tester) async {
    // The figure's palette is toned against the page and the card tints;
    // a fill of the tile's own washed the body out (issue #5976).
    await pump(tester);

    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(TrimPreviewTile),
            matching: find.byType(Material),
          )
          .first,
    );
    final scheme = Theme.of(
      tester.element(find.byType(TrimPreviewTile)),
    ).colorScheme;
    expect(material.type, MaterialType.transparency);
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side.color, scheme.outline);
  });

  testWidgets('a tap anywhere on the tile opens the calculator', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onPressed: () => opened++);

    await tester.tap(find.byType(TrimFigure));
    await tester.tap(find.text('Check trim'));
    expect(opened, 2);
  });

  testWidgets('reads as one button naming the verdict and Check trim', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);

    expect(
      tester.getSemantics(find.byType(TrimPreviewTile)),
      isSemantics(
        label: '${verdictOf(tester)}\nCheck trim',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('sits beside the verdict with room, and above it without '
      '(#5976)', (tester) async {
    await pump(tester, width: 1100);
    final figureWide = tester.getRect(find.byType(TrimFigure));
    final verdictWide = tester.getRect(find.text(verdictOf(tester)));
    expect(verdictWide.left, greaterThan(figureWide.right));
    expect(verdictWide.top, lessThan(figureWide.bottom));

    await pump(tester, width: 240);
    final figureNarrow = tester.getRect(find.byType(TrimFigure));
    final verdictNarrow = tester.getRect(find.text(verdictOf(tester)));
    expect(verdictNarrow.top, greaterThanOrEqualTo(figureNarrow.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('goes above the verdict when Android scales the text '
      'nonlinearly', (tester) async {
    // Just room for both at the default text size.
    const width = 336.0;
    await pump(tester, width: width);
    expect(
      tester.getRect(find.text(verdictOf(tester))).left,
      greaterThan(tester.getRect(find.byType(TrimFigure)).right),
    );

    await pump(tester, width: width, textScaler: const _NonlinearScaler());
    expect(
      tester.getRect(find.text(verdictOf(tester))).top,
      greaterThanOrEqualTo(tester.getRect(find.byType(TrimFigure)).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('stacked, fills the card whatever the verdict\'s length '
      '(#5976)', (tester) async {
    // Too narrow for the verdict beside the figure, wide enough for it on
    // one line: the outline must not shrink to the verdict, or it would
    // change width as the cursor changes the verdict.
    const width = 300.0;
    await pump(tester, width: width);

    final figure = tester.getRect(find.byType(TrimFigure));
    final verdict = tester.getRect(find.text(verdictOf(tester)));
    expect(verdict.top, greaterThanOrEqualTo(figure.bottom));
    expect(verdict.width, lessThan(width - 2 * Spacing.s12));
    expect(tester.getSize(find.byType(TrimPreviewTile)).width, width);
  });

  testWidgets('keeps one height whichever verdict the cursor brings, so '
      'the chart below stays put (#5976)', (tester) async {
    Dive rig(WeightSide? side) => Dive(
      id: 'd1',
      dateTime: DateTime.utc(2026, 3, 15, 10),
      weights: [
        DiveWeight(
          id: 'w1',
          diveId: 'd1',
          weightType: WeightType.integrated,
          amountKg: 4,
          side: side,
        ),
      ],
    );
    // Stacked, where the pitch alone fits on one line and pitch and roll
    // wrap.
    const width = 300.0;
    await pump(tester, width: width, shown: rig(null));
    final pitchOnly = verdictOf(tester);
    final short = tester.getSize(find.byType(TrimPreviewTile)).height;

    await pump(tester, width: width, shown: rig(WeightSide.right));
    final twoAxis = verdictOf(tester);
    final long = tester.getSize(find.byType(TrimPreviewTile)).height;

    expect(twoAxis, isNot(pitchOnly));
    expect(
      tester.getSize(find.text(twoAxis)).height,
      greaterThan(tester.getSize(find.text('Check trim')).height),
      reason: 'the two-axis verdict wraps',
    );
    expect(long, short);
  });

  testWidgets('reserves the verdict\'s height in bold when the system asks '
      'for bold text', (tester) async {
    // The longest verdict fits on one line here, and in bold wraps.
    const width = 248.0 + 2 * Spacing.s12;
    await pump(tester, width: width, fontFamily: inter);
    final regular = tester.getSize(find.byType(TrimPreviewTile)).height;

    await pump(tester, width: width, fontFamily: inter, boldText: true);
    final bold = tester.getSize(find.byType(TrimPreviewTile)).height;
    expect(bold, greaterThan(regular));
  });

  for (final width in [320.0, 1100.0]) {
    testWidgets('fits at ${width.round()} px in German', (tester) async {
      await pump(tester, width: width, locale: const Locale('de'));

      expect(tester.takeException(), isNull);
      final figure = tester.getSize(find.byType(TrimFigure));
      // The figure keeps its small size on a wide card.
      expect(figure.width, lessThanOrEqualTo(TrimPreviewTile.figureWidth));
      // One row on a wide card; a narrow one stacks the verdict under it.
      if (width > 1000) {
        expect(
          tester.getSize(find.byType(TrimPreviewTile)).height,
          lessThan(100),
        );
      }
    });
  }
}

/// Android's nonlinear font scaling in small: body text sizes double, while
/// sizes from 100 up do not grow.
class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize >= 100 ? fontSize : (fontSize * 2).clamp(0, 100).toDouble();

  @override
  double get textScaleFactor => 2;
}
