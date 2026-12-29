import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_lod.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_source_sheet.dart';
import 'package:submersion/features/site_scape/presentation/seascape_source_chip.dart';

import '../../../helpers/recording_url_launcher.dart';
import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

const _english = Locale('en');

final _dlde = LakeSource(
  id: 'dlde',
  name: 'Seenvermessung',
  attribution: 'LfU Brandenburg, dl-de/by-2-0, Daten geändert',
  license:
      'Datenlizenz Deutschland – Namensnennung – Version 2.0 (dl-de/by-2-0), '
      'https://www.govdata.de/dl-de/by-2-0; Daten geändert (modified): '
      'reprojected, tiled',
  url: Uri.parse('https://example.org/seenvermessung.zip'),
);

final _ogd = LakeSource(
  id: 'ogd',
  name: 'swissBATHY3D',
  attribution: '© swisstopo',
  license: 'Open Government Data (OGD), free use with attribution',
  url: Uri.parse('https://example.org/swissbathy3d/'),
);

void main() {
  late List<Uri> opened;
  late bool launchWorks;

  setUp(() {
    opened = [];
    launchWorks = true;
  });

  Widget app(Widget child) => testApp(
    locale: _english,
    overrides: [
      lakeSourceLinkLauncherProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return launchWorks;
      }),
    ],
    child: child,
  );

  group('LakeSourceSheet', () {
    testWidgets('shows name, credit, licence, changes and dataset of each '
        'source once', (tester) async {
      await tester.pumpWidget(
        app(LakeSourceSheet(sources: [_dlde, _ogd, _dlde])),
      );
      expect(find.text('Data sources'), findsOneWidget);
      expect(find.text('Seenvermessung'), findsOneWidget);
      expect(
        find.text('LfU Brandenburg, dl-de/by-2-0, Daten geändert'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Licence: Datenlizenz Deutschland – Namensnennung – Version 2.0 '
          '(dl-de/by-2-0)',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Daten geändert (modified): reprojected, tiled'),
        findsOneWidget,
      );
      expect(find.text('example.org/seenvermessung.zip'), findsOneWidget);
      expect(find.text('swissBATHY3D'), findsOneWidget);
      expect(find.text('example.org/swissbathy3d'), findsOneWidget);
      expect(find.byKey(const ValueKey('lakeSource_dlde')), findsOneWidget);
    });

    testWidgets('a source without a dataset link offers none', (tester) async {
      // A source the app has no entry for: named, and nothing to open.
      final unnamed = LakeSource(
        id: 'future',
        name: 'future',
        attribution: 'future',
        license: '',
        url: Uri(),
      );
      await tester.pumpWidget(app(LakeSourceSheet(sources: [unnamed, _ogd])));
      expect(find.byKey(const ValueKey('lakeSource_future')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('lakeSourceDataset_future')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('lakeSourceDataset_ogd')),
        findsOneWidget,
      );
    });

    testWidgets('a licence without a link or note offers no link and no '
        'note', (tester) async {
      await tester.pumpWidget(app(LakeSourceSheet(sources: [_ogd])));
      expect(
        find.text(
          'Licence: Open Government Data (OGD), free use with attribution',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('lakeSourceChanges_ogd')), findsNothing);
      final licence = tester.widget<ListTile>(
        find.byKey(const ValueKey('lakeSourceLicence_ogd')),
      );
      expect(licence.onTap, isNull);
    });

    testWidgets('opens the licence text and the dataset', (tester) async {
      await tester.pumpWidget(app(LakeSourceSheet(sources: [_dlde])));
      await tester.tap(find.byKey(const ValueKey('lakeSourceLicence_dlde')));
      await tester.tap(find.byKey(const ValueKey('lakeSourceDataset_dlde')));
      await tester.pump();
      expect(opened, [
        Uri.parse('https://www.govdata.de/dl-de/by-2-0'),
        Uri.parse('https://example.org/seenvermessung.zip'),
      ]);
    });

    testWidgets('opens the licence link the pack names, also when the licence '
        'text holds none', (tester) async {
      final source = _ogd.copyWith(
        license: 'CC BY (version not stated)',
        licenseUrl: Uri.parse('https://example.org/licence-page'),
      );
      await tester.pumpWidget(app(LakeSourceSheet(sources: [source])));
      await tester.tap(find.byKey(const ValueKey('lakeSourceLicence_ogd')));
      await tester.pump();
      expect(opened, [Uri.parse('https://example.org/licence-page')]);
    });

    testWidgets('the licence link the pack names wins over a web address in '
        'the licence text', (tester) async {
      final source = _dlde.copyWith(
        licenseUrl: Uri.parse('https://example.org/official-text'),
      );
      await tester.pumpWidget(app(LakeSourceSheet(sources: [source])));
      await tester.tap(find.byKey(const ValueKey('lakeSourceLicence_dlde')));
      await tester.pump();
      expect(opened, [Uri.parse('https://example.org/official-text')]);
    });

    testWidgets('a licence with two texts offers a link to each, and its '
        'name opens neither', (tester) async {
      final by4 = Uri.parse('https://example.org/by/4.0/');
      final by3 = Uri.parse('https://example.org/by/3.0/at/');
      final source = _ogd.copyWith(
        license: 'Both are given: CC BY 4.0, $by4, or CC BY 3.0 AT, $by3',
        licenseUrl: by4,
      );
      await tester.pumpWidget(app(LakeSourceSheet(sources: [source])));
      final name = tester.widget<ListTile>(
        find.byKey(const ValueKey('lakeSourceLicence_ogd')),
      );
      expect(name.onTap, isNull);
      expect(
        find.text('Licence: Both are given: CC BY 4.0, or CC BY 3.0 AT'),
        findsOneWidget,
      );
      await tester.tap(find.text('example.org/by/4.0'));
      await tester.tap(find.text('example.org/by/3.0/at'));
      await tester.pump();
      expect(opened, [by4, by3]);
    });

    testWidgets('a web address in the licence text opens only when it is '
        'https', (tester) async {
      final source = _ogd.copyWith(
        license: 'CC BY, http://example.org/licence; modified',
      );
      await tester.pumpWidget(app(LakeSourceSheet(sources: [source])));
      final licence = tester.widget<ListTile>(
        find.byKey(const ValueKey('lakeSourceLicence_ogd')),
      );
      expect(licence.onTap, isNull);
      expect(
        find.text('Licence: CC BY, http://example.org/licence'),
        findsOneWidget,
      );
    });

    testWidgets('says so inside the sheet when no app takes a link, and '
        'takes it back once one does', (tester) async {
      launchWorks = false;
      await tester.pumpWidget(app(LakeSourceSheet(sources: [_dlde])));
      await tester.tap(find.byKey(const ValueKey('lakeSourceDataset_dlde')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('lakeSourceLinkFailed_dlde')),
        findsOneWidget,
      );
      expect(find.text('The link could not be opened.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      launchWorks = true;
      await tester.tap(find.byKey(const ValueKey('lakeSourceDataset_dlde')));
      await tester.pump();
      expect(find.text('The link could not be opened.'), findsNothing);
    });

    testWidgets('the failure shows in front of the page when the sheet is '
        'open over it', (tester) async {
      launchWorks = false;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showLakeSourceSheet(context, [_dlde]),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lakeSourceDataset_dlde')));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(LakeSourceSheet),
          matching: find.text('The link could not be opened.'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a dataset link with escapes that are no text shows as '
        'written', (tester) async {
      final odd = _ogd.copyWith(
        id: 'odd',
        url: Uri.parse('https://example.org/data%FF.zip'),
      );
      await tester.pumpWidget(app(LakeSourceSheet(sources: [odd])));
      expect(tester.takeException(), isNull);
      expect(find.text('example.org/data%FF.zip'), findsOneWidget);
    });

    testWidgets('opens a link in the browser, outside the app', (tester) async {
      final launcher = useRecordingUrlLauncher();
      await tester.pumpWidget(
        testApp(
          locale: _english,
          child: LakeSourceSheet(sources: [_dlde]),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('lakeSourceDataset_dlde')));
      await tester.pump();
      expect(launcher.launched, ['https://example.org/seenvermessung.zip']);
      expect(launcher.modes, [PreferredLaunchMode.externalApplication]);
    });

    testWidgets('says so when opening a link throws', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: _english,
          overrides: [
            lakeSourceLinkLauncherProvider.overrideWithValue(
              (uri) async => throw StateError('no browser'),
            ),
          ],
          child: LakeSourceSheet(sources: [_dlde]),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('lakeSourceDataset_dlde')));
      await tester.pump();
      expect(find.text('The link could not be opened.'), findsOneWidget);
    });

    testWidgets('many sources scroll inside the sheet', (tester) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final many = [
        for (var i = 0; i < 12; i++)
          _dlde.copyWith(id: 'dlde$i', name: 'Survey $i'),
      ];
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showLakeSourceSheet(context, many),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Survey 0'), findsOneWidget);
      expect(find.text('Survey 11'), findsNothing);
      await tester.scrollUntilVisible(find.text('Survey 11'), 300);
      expect(find.text('Survey 11'), findsOneWidget);
    });

    testWidgets('nothing opens for no sources', (tester) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showLakeSourceSheet(context, const []),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(LakeSourceSheet), findsNothing);
    });
  });

  group('LakeMapAttribution', () {
    testWidgets('a tap on the depth credit opens the source sheet', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(LakeMapAttribution(sources: [lakeSource('a', 'Survey A')])),
      );
      await tester.tap(find.text('Depth data: Survey A'));
      await tester.pumpAndSettle();
      expect(find.byType(LakeSourceSheet), findsOneWidget);
      expect(find.text('Data sources'), findsOneWidget);
    });

    testWidgets('drags, pinches and the wheel over the credit reach the '
        'terrain below, a tap does not', (tester) async {
      var moved = Offset.zero, scale = 1.0, wheel = 0, taps = 0;
      await tester.pumpWidget(
        app(
          Stack(
            fit: StackFit.expand,
            children: [
              // Stands for the terrain.
              Listener(
                onPointerSignal: (e) =>
                    wheel += e is PointerScrollEvent ? 1 : 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  onScaleUpdate: (d) {
                    moved += d.focalPointDelta;
                    scale = d.scale;
                  },
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: LakeMapAttribution(
                  sources: [lakeSource('a', 'Survey A, ' * 30)],
                ),
              ),
            ],
          ),
        ),
      );
      final credit = find.byKey(const ValueKey('lakeMapAttribution'));
      final at = tester.getCenter(credit);
      await tester.dragFrom(at, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(moved.dy, lessThan(0));

      final one = await tester.startGesture(at);
      final two = await tester.startGesture(at - const Offset(0, 200));
      await two.moveBy(const Offset(0, -100));
      await two.moveBy(const Offset(0, -100));
      await one.up();
      await two.up();
      await tester.pumpAndSettle();
      expect(scale, greaterThan(1));

      await tester.sendEventToBinding(
        PointerScrollEvent(position: at, scrollDelta: const Offset(0, 20)),
      );
      expect(wheel, 1);
      expect(find.byType(LakeSourceSheet), findsNothing);

      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.byType(LakeSourceSheet), findsOneWidget);
      expect(taps, 0);
    });

    testWidgets('an imagery credit alone opens nothing', (tester) async {
      await tester.pumpWidget(
        app(const LakeMapAttribution(sources: [], imageryCredit: '© Co')),
      );
      expect(find.byType(InkWell), findsNothing);
    });
  });

  group('caption of a lake pack grid', () {
    // The coverage is process-wide; put back what the test sets.
    setUp(() {
      final previous = LakePackCoverage.locator;
      addTearDown(() => LakePackCoverage.locator = previous);
      LakePackCoverage.locator = lakeLocator(lakeManifest());
    });

    Widget chip(
      String sourceId, {
      Future<LakePackManifest?>? manifest,
      LakePackManifest? copy,
    }) => testApp(
      locale: _english,
      overrides: [
        lakePackManifestProvider.overrideWith(
          (ref) => manifest ?? Future.value(lakeManifest()),
        ),
        offlineLakeCopyProvider.overrideWith((ref, id) async => copy),
      ],
      child: SeascapeSourceChip(
        sourceId: sourceId,
        resolutionMeters: 1,
        stage: BathymetryLodStage.fine,
        depthUnit: DepthUnit.meters,
      ),
    );

    testWidgets('the seascape caption opens the sheet with the survey and '
        'the shore survey of its water', (tester) async {
      await tester.pumpWidget(chip('lakepack:bathy:ch-test:1'));
      await tester.tap(find.byKey(const ValueKey('lakeSourceCaptionTap')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lakeSource_bathy')), findsOneWidget);
      expect(find.byKey(const ValueKey('lakeSource_shore')), findsOneWidget);
    });

    testWidgets('a caption shown before the manifest is read becomes a link '
        'once it is', (tester) async {
      LakePackCoverage.locator = null;
      final manifest = Completer<LakePackManifest?>();
      await tester.pumpWidget(
        chip('lakepack:bathy:ch-test:1', manifest: manifest.future),
      );
      expect(find.byKey(const ValueKey('lakeSourceCaptionTap')), findsNothing);
      final read = lakeManifest();
      LakePackCoverage.locator = lakeLocator(read);
      manifest.complete(read);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('lakeSourceCaptionTap')),
        findsOneWidget,
      );
    });

    testWidgets('a grid read from an outdated offline copy is credited as that '
        'copy is', (tester) async {
      final current = lakeWater();
      final copy = lakeCopy(
        current.copyWith(asset: current.asset.copyWith(sha256: 'b' * 64)),
        attribution: 'Old survey',
      );
      await tester.pumpWidget(
        chip('lakepack:bathy:ch-test:${'b' * 12}-400.0', copy: copy),
      );
      await tester.pump();
      expect(find.textContaining('Old survey'), findsOneWidget);
      expect(find.textContaining('Survey A'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('lakeSourceCaptionTap')));
      await tester.pumpAndSettle();
      expect(find.text('Old survey'), findsOneWidget);
    });

    testWidgets('a caption of any other source is no link', (tester) async {
      await tester.pumpWidget(chip('gmrt'));
      expect(find.byKey(const ValueKey('lakeSourceCaptionTap')), findsNothing);
    });
  });
}
