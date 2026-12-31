import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/findings_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = FindingsLayer();
  const elphinstone = LatLng(25.3, 34.86);
  const daedalus = LatLng(24.92, 35.87);
  const toggle = ValueKey('insights_map_findingsIncludeInfo');

  const mixed = MapFindingSite(
    siteId: 'a',
    name: 'Elphinstone',
    position: elphinstone,
    counts: [
      MapFindingCount('rapidAscent', SafetySeverity.caution, 3),
      MapFindingCount('gasSharing', SafetySeverity.significant, 1),
      MapFindingCount('sawtoothProfile', SafetySeverity.info, 5),
      MapFindingCount('ruleFromANewerBuild', SafetySeverity.caution, 2),
    ],
    dives: 6,
    divesAboveInfo: 4,
  );
  const infoOnly = MapFindingSite(
    siteId: 'b',
    name: 'Daedalus',
    position: daedalus,
    counts: [MapFindingCount('sawtoothProfile', SafetySeverity.info, 2)],
    dives: 2,
    divesAboveInfo: 0,
  );

  List<Object> data(
    List<MapFindingSite> sites, {
    int unplaced = 0,
    int unplacedAbove = 0,
    int unreviewed = 0,
  }) => [
    mapSafetyFindingsProvider.overrideWith(
      (ref) async => MapSafetyFindings(
        sites: sites,
        unplacedDives: unplaced,
        unplacedDivesAboveInfo: unplacedAbove,
        unreviewedDives: unreviewed,
      ),
    ),
  ];

  Finder onMap(Finder matching) =>
      find.descendant(of: find.byType(FlutterMap), matching: matching);

  testWidgets('a pill shows the count of caution and significant findings, '
      'in the muted tone of the worst', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed, infoOnly]),
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    final a = tester.widget<MapMark>(
      find.byKey(const ValueKey('finding_mark_a')),
    );
    expect(a.shape, MapMarkShape.pill);
    expect(a.label, '6');
    expect(a.color, MapDataColors.findingsSignificant);
    // A site with only info-level findings is not drawn by default.
    expect(find.byKey(const ValueKey('finding_mark_b')), findsNothing);
  });

  testWidgets('Include info-level adds the info findings and the sites '
      'that only have them', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed, infoOnly]),
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    expect(find.text('Include info-level'), findsOneWidget);
    await tester.tap(find.byKey(toggle));
    await settleMap(tester);

    expect(
      tester
          .widget<MapMark>(find.byKey(const ValueKey('finding_mark_a')))
          .label,
      '11',
    );
    final b = tester.widget<MapMark>(
      find.byKey(const ValueKey('finding_mark_b')),
    );
    expect(b.label, '2');
    expect(b.color, MapDataColors.findingsInfo);
  });

  testWidgets('switching info-level off closes a card it emptied', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed, infoOnly]),
      center: daedalus,
      zoom: 9,
    );
    await tester.tap(find.byKey(toggle));
    await settleMap(tester);
    await tester.tap(find.byKey(const ValueKey('finding_mark_b')));
    await settleMap(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);

    await tester.tap(find.byKey(toggle));
    await settleMap(tester);
    expect(find.byType(MapRecordCard), findsNothing);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('the card names each rule with its count and puts unknown '
      'rules under Other', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed]),
      center: elphinstone,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('finding_mark_a')));
    await settleMap(tester);

    expect(find.text('Elphinstone'), findsOneWidget);
    expect(find.textContaining('6 findings on 4 dives'), findsOneWidget);
    expect(find.text('Rapid ascents: 3'), findsOneWidget);
    expect(find.text('Gas sharing: 1'), findsOneWidget);
    expect(find.text('Other: 2'), findsOneWidget);
    // Info-level is off, so its rule is not listed.
    expect(find.textContaining('Sawtooth'), findsNothing);
    expect(find.text('View dives'), findsOneWidget);
    expect(find.text('Open site'), findsOneWidget);
  });

  testWidgets('View dives asks for the dives of that site with the switch '
      'as it stands', (tester) async {
    final asked = <(String, bool)>[];
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          ...data([mixed]),
          mapFindingsIncludeInfoProvider.overrideWith((ref) => true),
        ],
        child: FindingsCard(
          siteId: 'a',
          openDives: (context, ref, site, includeInfo) =>
              asked.add((site.siteId, includeInfo)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('11 findings on 6 dives'), findsOneWidget);
    await tester.tap(find.text('View dives'));
    expect(asked, [('a', true)]);
  });

  testWidgets('with the safety review switched off nothing is drawn and '
      'the legend says so', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed]),
      center: elphinstone,
      zoom: 9,
      settings: const AppSettings(safetyReviewEnabled: false),
    );
    expect(onMap(find.byType(MapMark)), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MapLegendBlock),
        matching: find.text('Safety review is switched off'),
      ),
      findsOneWidget,
    );
    // Under the layer's switch as well: on a phone the legend starts
    // closed, and a layer that draws nothing must still say why.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('insights_map_findingsNotes')),
        matching: find.text('Safety review is switched off'),
      ),
      findsOneWidget,
    );
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [
          ...await getBaseOverrides(
            settingsNotifier: MockSettingsNotifier(
              const AppSettings(safetyReviewEnabled: false),
            ),
          ),
          ...data([mixed]),
        ],
      ),
      isEmpty,
    );
  });

  testWidgets('with the safety review on, the switch carries no note', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data([mixed]));
    expect(
      find.byKey(const ValueKey('insights_map_findingsNotes')),
      findsNothing,
    );
  });

  testWidgets('the legend has a row per severity counted and notes '
      'unreviewed dives and findings with no site', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed], unplaced: 3, unplacedAbove: 1, unreviewed: 12),
      center: elphinstone,
      zoom: 9,
    );
    expect(find.text('Safety findings'), findsOneWidget);
    expect(find.text('Significant: 1'), findsOneWidget);
    expect(find.text('Caution: 5'), findsOneWidget);
    expect(find.textContaining('Info:'), findsNothing);
    expect(
      find.text("12 dives in this view haven't been reviewed"),
      findsOneWidget,
    );
    expect(
      find.text("Findings on 1 dive with no site aren't on the map"),
      findsOneWidget,
    );

    await tester.tap(find.byKey(toggle));
    await settleMap(tester);
    expect(find.text('Info: 5'), findsOneWidget);
    expect(
      find.text("Findings on 3 dives with no site aren't on the map"),
      findsOneWidget,
    );
  });

  testWidgets('with nothing counted the legend says None in this view', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data([infoOnly]));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('sites that merge show their findings added up, in the tone '
      'of the worst among them', (tester) async {
    const cautionOnly = MapFindingSite(
      siteId: 'c',
      name: 'Abu Dabbab',
      position: LatLng(25.34, 34.74),
      counts: [MapFindingCount('rapidAscent', SafetySeverity.caution, 2)],
      dives: 2,
      divesAboveInfo: 2,
    );
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([mixed, cautionOnly]),
      center: elphinstone,
      zoom: 4,
    );
    final merged = tester.widget<MapMark>(onMap(find.byType(MapMark)));
    expect(merged.shape, MapMarkShape.pill);
    expect(merged.label, '8');
    expect(merged.color, MapDataColors.findingsSignificant);
    expect(
      merged.semanticsLabel,
      allOf(
        startsWith('Safety findings'),
        contains('8 findings'),
        contains('2 in this area'),
      ),
    );

    // The switch counts for a merged mark as for a single one.
    await tester.tap(find.byKey(toggle));
    await settleMap(tester);
    expect(tester.widget<MapMark>(onMap(find.byType(MapMark))).label, '13');
  });

  testWidgets('frame points are the drawn sites only', (tester) async {
    final points = await readFramePoints(
      tester,
      layer,
      overrides: [
        ...await getBaseOverrides(),
        ...data([mixed, infoOnly]),
      ],
    );
    expect(points, [elphinstone]);
  });
}
