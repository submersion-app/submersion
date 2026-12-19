import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_charts.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_empty.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/keyboard_navigation_contract.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 400,
  double height = 180,
  double textScale = 1,
}) => tester.pumpWidget(
  MaterialApp(
    // Pinned, so the expected strings never follow the machine's locale.
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    ),
  ),
);

void main() {
  group('HomePanel', () {
    testWidgets('reads as its title and headline value', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        HomePanel(
          icon: Icons.scuba_diving,
          accentKey: HomeAccentKeys.dives,
          title: 'Dives',
          semanticsValue: '412 dives',
          onTap: () {},
          child: const Text('412'),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('Dives, 412 dives')), findsOneWidget);
      handle.dispose();
    });

    // Issue #5258: every panel looks like Quick Actions, a plain Card, so
    // each theme's card colour, edge, corners and shadow apply and no panel
    // draws an outline of its own.
    // Issue #5258: a postcard holding focus (where focus comes back after its
    // trip page closes) greyed the whole Recent outings panel, because an
    // InkWell shows its focus wash while any descendant has focus.
    group('focus wash', () {
      const boundary = Key('panel-boundary');

      Future<void> pumpFocusable(WidgetTester tester) => _pump(
        tester,
        RepaintBoundary(
          key: boundary,
          child: HomePanel(
            title: 'Dives',
            icon: Icons.scuba_diving,
            accentKey: HomeAccentKeys.dives,
            semanticsValue: '',
            onTap: () {},
            child: Align(
              alignment: Alignment.topCenter,
              child: InkWell(onTap: () {}, child: const Text('Inner')),
            ),
          ),
        ),
      );

      /// The panel's colour just inside its left edge, in its padding.
      Future<Color> panelEdge(WidgetTester tester) async {
        final render =
            tester.renderObject(find.byKey(boundary)) as RenderRepaintBoundary;
        final image = (await tester.runAsync(() => render.toImage()))!;
        final bytes = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!;
        final y = image.height ~/ 2;
        final i = (y * image.width + 4) * 4;
        return Color.fromARGB(
          255,
          bytes.getUint8(i),
          bytes.getUint8(i + 1),
          bytes.getUint8(i + 2),
        );
      }

      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      testWidgets('focus inside a panel leaves the panel its colour', (
        tester,
      ) async {
        useDesktopFocusHighlighting();
        await pumpFocusable(tester);
        final fill = homePanelFill(
          Theme.of(tester.element(find.byType(HomePanel))),
        );
        Focus.of(tester.element(find.text('Inner'))).requestFocus();
        await settle(tester);
        expect(await panelEdge(tester), fill);
      });

      testWidgets('a panel that holds focus itself still shows it', (
        tester,
      ) async {
        useDesktopFocusHighlighting();
        await pumpFocusable(tester);
        final fill = homePanelFill(
          Theme.of(tester.element(find.byType(HomePanel))),
        );
        Focus.of(tester.element(find.text('Dives'))).requestFocus();
        await settle(tester);
        expect(await panelEdge(tester), isNot(fill));
        // Focus moving on into the panel's content clears the panel's wash.
        Focus.of(tester.element(find.text('Inner'))).requestFocus();
        await settle(tester);
        expect(await panelEdge(tester), fill);
      });
    });

    testWidgets('frame is the theme card, with no outline of its own', (
      tester,
    ) async {
      await _pump(
        tester,
        const HomePanel(
          title: 'Dives',
          icon: Icons.scuba_diving,
          accentKey: HomeAccentKeys.dives,
          semanticsValue: '',
          child: Text('412'),
        ),
      );
      final card = tester.widget<Card>(
        find.descendant(
          of: find.byType(HomePanel),
          matching: find.byType(Card),
        ),
      );
      expect(card.color, isNull);
      expect(card.shape, isNull);
      expect(card.elevation, isNull);
      expect(card.margin, EdgeInsets.zero);
      final material = tester.widget<Material>(
        find
            .descendant(of: find.byType(Card), matching: find.byType(Material))
            .first,
      );
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.side, BorderSide.none);
      final theme = Theme.of(tester.element(find.byType(HomePanel)));
      expect(material.color, homePanelFill(theme));
    });

    testWidgets('title is shown in sentence case with its accent icon', (
      tester,
    ) async {
      await _pump(
        tester,
        const HomePanel(
          title: 'Gas mix',
          icon: Icons.science_outlined,
          accentKey: HomeAccentKeys.insights,
          semanticsValue: '',
          child: SizedBox.expand(),
        ),
      );
      expect(find.text('Gas mix'), findsOneWidget);
      expect(find.text('GAS MIX'), findsNothing);
      final theme = Theme.of(tester.element(find.byType(HomePanel)));
      final icon = tester.widget<Icon>(find.byIcon(Icons.science_outlined));
      expect(icon.color, homeAccent(theme, HomeAccentKeys.insights));
    });

    testWidgets('content reads the panel accent', (tester) async {
      Color? seen;
      await _pump(
        tester,
        HomePanel(
          title: 'Gas mix',
          icon: Icons.science_outlined,
          accentKey: HomeAccentKeys.equipment,
          semanticsValue: '',
          child: Builder(
            builder: (context) {
              seen = HomePanel.accentOf(context);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      final theme = Theme.of(tester.element(find.byType(HomePanel)));
      expect(seen, homeAccent(theme, HomeAccentKeys.equipment));
    });

    testWidgets('outside a panel there is no accent', (tester) async {
      Color? seen = Colors.black;
      await _pump(
        tester,
        Builder(
          builder: (context) {
            seen = HomePanel.accentOf(context);
            return const SizedBox();
          },
        ),
      );
      expect(seen, isNull);
    });

    testWidgets('a tap anywhere runs its action', (tester) async {
      var taps = 0;
      await _pump(
        tester,
        HomePanel(
          icon: Icons.scuba_diving,
          accentKey: HomeAccentKeys.dives,
          title: 'Dives',
          semanticsValue: '',
          onTap: () => taps++,
          child: const SizedBox.expand(),
        ),
      );
      await tester.tap(find.byType(HomePanel));
      expect(taps, 1);
    });

    testWidgets('long trailing text elides at 120 wide', (tester) async {
      await _pump(
        tester,
        const HomePanel(
          icon: Icons.scuba_diving,
          accentKey: HomeAccentKeys.dives,
          title: 'Latest profile',
          trailing:
              'Something Special, Kralendijk, Bonaire · 18.4 m · 52 min · 27°C',
          semanticsValue: '',
          child: SizedBox.expand(),
        ),
        width: 120,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('tall content is clipped, not overflowed', (tester) async {
      await _pump(
        tester,
        const HomePanel(
          icon: Icons.scuba_diving,
          accentKey: HomeAccentKeys.dives,
          title: 'Recent dives',
          semanticsValue: '',
          fit: HomePanelFit.clip,
          child: Column(children: [SizedBox(height: 900)]),
        ),
        height: 96,
      );
      expect(tester.takeException(), isNull);
    });

    group('given room to spare (issue #5818)', () {
      // The grid lets a row of lists close up under them: it offers each
      // panel up to the row's height and keeps what the panel takes.
      Future<double> heightUnder180(WidgetTester tester, Widget panel) async {
        await _pump(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: panel,
            ),
          ),
        );
        return tester.getSize(find.byType(Card)).height;
      }

      testWidgets('a list panel takes only its content', (tester) async {
        final h = await heightUnder180(
          tester,
          const HomePanel(
            icon: Icons.scuba_diving,
            accentKey: HomeAccentKeys.dives,
            title: 'Recent dives',
            semanticsValue: '',
            fit: HomePanelFit.clip,
            child: SizedBox(height: 40),
          ),
        );
        expect(h, lessThan(120));
        expect(h, greaterThan(40));
      });

      testWidgets('a chart panel still fills', (tester) async {
        final h = await heightUnder180(
          tester,
          const HomePanel(
            icon: Icons.show_chart,
            accentKey: HomeAccentKeys.dives,
            title: 'SAC trend',
            semanticsValue: '',
            child: SizedBox(height: 40),
          ),
        );
        expect(h, 180);
      });

      for (final (name, value) in [
        ('loading', const AsyncLoading<List<int>>()),
        ('an error', const AsyncError<List<int>>('x', StackTrace.empty)),
        ('nothing to show', const AsyncData<List<int>>([])),
      ]) {
        testWidgets('a list panel with $name keeps its full height', (
          tester,
        ) async {
          final h = await heightUnder180(
            tester,
            HomePanel(
              icon: Icons.scuba_diving,
              accentKey: HomeAccentKeys.dives,
              title: 'Recent dives',
              semanticsValue: '',
              fit: HomePanelFit.clip,
              child: HomePanelAsync<List<int>>(
                value: value,
                isEmpty: (v) => v.isEmpty,
                emptyText: 'Nothing yet',
                emptyIcon: Icons.scuba_diving,
                builder: (v) => Text('n=${v.length}'),
              ),
            ),
          );
          expect(h, 180, reason: 'the row must not jump as data arrives');
        });
      }

      testWidgets('an empty invitation taller than the panel is clipped', (
        tester,
      ) async {
        await _pump(
          tester,
          HomePanel(
            icon: Icons.build,
            accentKey: HomeAccentKeys.equipment,
            title: 'Gear service',
            semanticsValue: '',
            fit: HomePanelFit.clip,
            child: HomePanelAsync<List<int>>(
              value: const AsyncData([]),
              isEmpty: (v) => v.isEmpty,
              emptyText: 'No gear has a service schedule yet',
              emptyIcon: Icons.build,
              emptyAction: HomePanelEmptyAction(
                label: 'Add gear',
                onTap: () {},
              ),
              builder: (v) => Text('n=${v.length}'),
            ),
          ),
          width: 160,
          height: 96,
          textScale: 1.6,
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(Card)).height, 96);
      });

      testWidgets('the empty invitation still sits at the top', (tester) async {
        await heightUnder180(
          tester,
          HomePanel(
            icon: Icons.scuba_diving,
            accentKey: HomeAccentKeys.dives,
            title: 'Recent dives',
            semanticsValue: '',
            fit: HomePanelFit.clip,
            child: HomePanelAsync<List<int>>(
              value: const AsyncData([]),
              isEmpty: (v) => v.isEmpty,
              emptyText: 'Nothing yet',
              emptyIcon: Icons.inbox,
              builder: (v) => Text('n=${v.length}'),
            ),
          ),
        );
        final card = tester.getRect(find.byType(Card));
        final icon = tester.getRect(find.byIcon(Icons.inbox));
        expect(icon.top - card.top, lessThan(card.height / 3));
      });
    });
  });

  group('HomePanelAsync', () {
    Widget async(AsyncValue<List<int>> value) => HomePanelAsync<List<int>>(
      value: value,
      isEmpty: (v) => v.isEmpty,
      emptyText: 'Nothing yet',
      builder: (v) => Text('n=${v.length}'),
    );

    testWidgets('loading shows a quiet placeholder', (tester) async {
      await _pump(tester, async(const AsyncLoading()));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('error shows one line', (tester) async {
      await _pump(tester, async(const AsyncError('x', StackTrace.empty)));
      expect(find.text("Couldn't load this"), findsOneWidget);
    });

    testWidgets('empty shows the empty text', (tester) async {
      await _pump(tester, async(const AsyncData([])));
      expect(find.text('Nothing yet'), findsOneWidget);
    });

    testWidgets('data builds the child', (tester) async {
      await _pump(tester, async(const AsyncData([1, 2])));
      expect(find.text('n=2'), findsOneWidget);
    });
  });

  testWidgets('row height grows with text scale, capped at 1.6', (
    tester,
  ) async {
    late double h1, h2;
    await _pump(
      tester,
      Builder(
        builder: (context) {
          h1 = homeRowHeight(HomePanelHeight.short, context);
          return const SizedBox();
        },
      ),
    );
    await _pump(
      tester,
      Builder(
        builder: (context) {
          h2 = homeRowHeight(HomePanelHeight.short, context);
          return const SizedBox();
        },
      ),
      textScale: 2,
    );
    expect(h1, 96);
    expect(h2, closeTo(96 * 1.6, 0.01));
  });

  group('charts survive empty, single and all-zero data', () {
    for (final values in [
      const <double>[],
      const [5.0],
      const [0.0, 0.0, 0.0],
    ]) {
      testWidgets('$values', (tester) async {
        await _pump(
          tester,
          Column(
            children: [
              SizedBox(height: 30, child: HomeSparkline(values)),
              SizedBox(
                height: 60,
                child: HomeBars(
                  values,
                  labels: [for (var i = 0; i < values.length; i++) '$i'],
                ),
              ),
              const HomeBarRow(label: 'Nitrox', value: '61%', fraction: 0.61),
              SizedBox(
                height: 60,
                child: HomeDayGrid(
                  counts: const {},
                  from: DateTime(2025, 11, 21),
                  to: DateTime(2026, 11, 20),
                ),
              ),
            ],
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a bar row puts its value at the right edge', (tester) async {
    await _pump(
      tester,
      const Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: HomeBarRow(label: 'Nitrox', value: '61%', fraction: 0.61),
        ),
      ),
    );
    final row = tester.getRect(find.byType(HomeBarRow));
    final value = tester.getRect(find.text('61%'));
    expect(value.right, closeTo(row.right, 0.5));
  });

  testWidgets('a long value still leaves the label room', (tester) async {
    await _pump(
      tester,
      const Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          child: HomeBarRow(
            label: 'Max depth',
            value: '18.4 m · avg 21.0 m and a very long tail of text',
            fraction: 0.4,
          ),
        ),
      ),
    );
    expect(tester.getSize(find.text('Max depth')).width, greaterThan(60));
    expect(tester.takeException(), isNull);
  });

  test('the day grid fits a full year at 600 wide and trims when narrow', () {
    final from = DateTime(2025, 11, 21);
    final to = DateTime(2026, 11, 20);
    expect(HomeDayGrid.weeksShown(from, to, 600), 53);
    final narrow = HomeDayGrid.weeksShown(from, to, 200);
    expect(narrow, lessThan(53));
    expect(narrow * HomeDayGrid.minCell, lessThanOrEqualTo(200));
  });
}
