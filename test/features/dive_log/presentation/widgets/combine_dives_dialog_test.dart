import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/presentation/widgets/dive_sparkline.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/unmatched_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/domain/services/profile_alignment.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/combine_dives_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';

import '../../../../helpers/fake_dive_consolidation_service.dart';

/// Builds a bare-bones dive at [entry] with a [runtimeMin]-minute runtime.
/// Mirrors the `dive()` helper from dive_merge_builder_test.dart.
domain.Dive diveAt(
  String id,
  DateTime entry, {
  int runtimeMin = 30,
  String? diverId = 'diver1',
  List<domain.DiveProfilePoint> profile = const [],
  String? diveComputerModel,
  String? diveComputerSerial,
  String? computerId,
}) => domain.Dive(
  id: id,
  diverId: diverId,
  dateTime: entry,
  entryTime: entry,
  runtime: Duration(minutes: runtimeMin),
  profile: profile,
  diveComputerModel: diveComputerModel,
  diveComputerSerial: diveComputerSerial,
  computerId: computerId,
);

/// A short descend-bottom-ascend profile for the given [runtimeMin].
List<domain.DiveProfilePoint> _profile(int runtimeMin) {
  final end = runtimeMin * 60;
  return [
    const domain.DiveProfilePoint(timestamp: 0, depth: 0),
    domain.DiveProfilePoint(timestamp: end ~/ 2, depth: 15),
    domain.DiveProfilePoint(timestamp: end, depth: 0),
  ];
}

/// A multilevel reef dive sampled every 10 s; [lead] seconds at the surface
/// first, depths multiplied by [scale].
List<domain.DiveProfilePoint> _reef({int lead = 0, double scale = 1.0}) {
  const knots = <(int, double)>[
    (0, 0),
    (120, 18),
    (240, 22),
    (600, 21),
    (900, 16),
    (1300, 14),
    (1700, 10),
    (2200, 8),
    (2400, 5),
    (2580, 5),
    (2760, 4.8),
    (2880, 0),
  ];
  double at(int t) {
    for (var i = 1; i < knots.length; i++) {
      final (t0, d0) = knots[i - 1];
      final (t1, d1) = knots[i];
      if (t <= t1) return d0 + (d1 - d0) * (t - t0) / (t1 - t0);
    }
    return 0;
  }

  return [
    for (var t = 0; t <= 2880 + lead; t += 10)
      domain.DiveProfilePoint(
        timestamp: t,
        depth: t < lead ? 0 : at(t - lead) * scale,
      ),
  ];
}

/// A 35 m square dive, nothing like [_reef].
List<domain.DiveProfilePoint> _square() => [
  for (var t = 0; t <= 2040; t += 10)
    domain.DiveProfilePoint(
      timestamp: t,
      depth: t < 90 ? t * 35 / 90 : (t < 1800 ? 35 : 6),
    ),
];

/// One dive on two computers, the second's clock 66 minutes fast.
List<domain.Dive> _skewedPair({String? serialB = 'serial-b'}) => [
  diveAt(
    'a',
    DateTime.utc(2026, 7, 1, 9),
    runtimeMin: 48,
    diveComputerModel: 'Perdix',
    diveComputerSerial: 'serial-a',
    profile: _reef(),
  ),
  diveAt(
    'b',
    DateTime.utc(2026, 7, 1, 10, 6),
    runtimeMin: 48,
    diveComputerModel: 'Teric',
    diveComputerSerial: serialB,
    profile: _reef(lead: 40, scale: 1.03),
  ),
];

const _sameDiveHint =
    'These profiles look like the same dive recorded by two computers.';
const _notOverlapping =
    "These dives don't overlap in time, so they can't be merged as the same "
    'dive.';

/// Answers each load of the unmatched cylinders only when the test does.
class _SlowConsolidationService extends FakeDiveConsolidationService {
  _SlowConsolidationService() : super(mergedDiveId: 'a');

  final loads = <Completer<List<UnmatchedCylinder>>>[];

  @override
  Future<List<UnmatchedCylinder>> unmatchedCylinders(
    DiveConsolidationPlan plan,
  ) {
    final load = Completer<List<UnmatchedCylinder>>();
    loads.add(load);
    return load.future;
  }
}

/// Fake [DiveRepository] whose `getDivesByIds` returns canned dives.
class _FakeDiveRepository implements DiveRepository {
  _FakeDiveRepository(this.dives);
  final List<domain.Dive> dives;

  @override
  Future<List<domain.Dive>> getDivesByIds(List<String> ids) async =>
      dives.where((d) => ids.contains(d.id)).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake [DiveRepository] whose `getDivesByIds` throws, as the real one does on
/// a DB/query failure.
class _ThrowingDiveRepository implements DiveRepository {
  @override
  Future<List<domain.Dive>> getDivesByIds(List<String> ids) async =>
      throw StateError('load failed');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake [DiveMergeService] whose `apply` always fails.
class _ThrowingMergeService implements DiveMergeService {
  @override
  Future<DiveMergeOutcome> apply(List<String> diveIds) async {
    throw StateError('apply failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake [DiveMergeService] whose `apply` succeeds with merged dive 'm'.
class _OkMergeService implements DiveMergeService {
  @override
  Future<DiveMergeOutcome> apply(List<String> diveIds) async =>
      DiveMergeOutcome(
        mergedDive: domain.Dive(id: 'm', dateTime: DateTime.utc(2026, 7, 1)),
        snapshot: const DiveMergeSnapshot(
          mergedDiveId: 'm',
          diveRows: [],
          tankRows: [],
          weightRows: [],
          customFieldRows: [],
          equipmentRows: [],
          diveTypeRows: [],
          tagRows: [],
          buddyRows: [],
          sightingRows: [],
          eventRows: [],
          gasSwitchRows: [],
          dataSourceRows: [],
          tideRows: [],
          mediaDiveIds: {},
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal SettingsNotifier override that returns default AppSettings.
class _FakeSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _FakeSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Pumps a [MaterialApp] + [ProviderScope] (with l10n delegates wired) and
/// opens the [CombineDivesDialog] via [showCombineDivesDialog].
Future<void> pumpCombineDialog(
  WidgetTester tester, {
  required List<domain.Dive> dives,
  DiveMergeService? mergeService,
  DiveConsolidationService? consolidationService,
  List<String>? requestIds,
  DiveRepository? repository,
  bool consolidateOnly = false,
  Future<List<DiveComputer>> Function()? computers,
  Size size = const Size(1024, 768),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  late BuildContext savedContext;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        diveRepositoryProvider.overrideWithValue(
          repository ?? _FakeDiveRepository(dives),
        ),
        settingsProvider.overrideWith((ref) => _FakeSettingsNotifier()),
        allDiveComputersProvider.overrideWith(
          (ref) => computers == null ? Future.value(const []) : computers(),
        ),
        if (mergeService != null)
          diveMergeServiceProvider.overrideWithValue(mergeService),
        if (consolidationService != null)
          diveConsolidationServiceProvider.overrideWithValue(
            consolidationService,
          ),
      ],
      child: MaterialApp(
        // The tests assert English literals; without a pinned locale the app
        // resolves against the host machine's locale list and a translated
        // UI makes every find.text miss.
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              savedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  showCombineDivesDialog(
    context: savedContext,
    diveIds: requestIds ?? dives.map((d) => d.id).toList(),
    consolidateOnly: consolidateOnly,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sequential selection shows preview and confirm button', (
    tester,
  ) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9)),
        diveAt('b', DateTime.utc(2026, 7, 1, 10)),
      ],
    );
    expect(find.text('Combine dives'), findsOneWidget);
    expect(find.textContaining('Surface interval'), findsOneWidget);
    expect(find.text('Combine into one dive'), findsOneWidget);
  });

  testWidgets('a gap of days between picked dives reads in days', (
    tester,
  ) async {
    // The first dive ends at 09:30; the second starts three days later.
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9)),
        diveAt('b', DateTime.utc(2026, 7, 4, 9, 30)),
      ],
    );
    expect(find.text('Surface interval: 3d 0h'), findsOneWidget);
  });

  testWidgets('sequential preview shows a depth-line profile chart when the '
      'sources carry profile data', (tester) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt(
          'a',
          DateTime.utc(2026, 7, 1, 9),
          runtimeMin: 5,
          profile: _profile(5),
        ),
        diveAt(
          'b',
          DateTime.utc(2026, 7, 1, 10),
          runtimeMin: 5,
          profile: _profile(5),
        ),
      ],
    );
    expect(find.text('Combined profile'), findsOneWidget);
    expect(find.byType(DiveSparkline), findsOneWidget);

    // The surface interval is passed as a highlight band so it renders in a
    // distinct colour, apart from the real dive data.
    final sparkline = tester.widget<DiveSparkline>(find.byType(DiveSparkline));
    expect(sparkline.highlightBands, hasLength(1));
    expect(
      sparkline.highlightBands.single.endX,
      greaterThan(sparkline.highlightBands.single.startX),
    );
    // Surface time is shaded green.
    expect(sparkline.highlightColor, Colors.green);
  });

  testWidgets('sequential preview omits the chart when sources have no '
      'profile data', (tester) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9)),
        diveAt('b', DateTime.utc(2026, 7, 1, 10)),
      ],
    );
    // Still a valid sequential preview...
    expect(find.text('Combine into one dive'), findsOneWidget);
    // ...but no chart to show.
    expect(find.byType(DiveSparkline), findsNothing);
    expect(find.text('Combined profile'), findsNothing);
  });

  testWidgets('shows the error panel when loading the dives fails', (
    tester,
  ) async {
    await pumpCombineDialog(
      tester,
      dives: const [],
      repository: _ThrowingDiveRepository(),
      requestIds: const ['a', 'b'],
    );
    // Not stuck on the spinner; the generic combine error is shown.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.text("Couldn't combine the dives. Nothing was changed."),
      findsOneWidget,
    );
  });

  testWidgets('warns when a surface interval is longer than 30 minutes', (
    tester,
  ) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9), runtimeMin: 5), // ends 9:05
        diveAt('b', DateTime.utc(2026, 7, 1, 9, 40)), // ~35min surface gap
      ],
    );
    expect(find.textContaining('longer than 30 minutes'), findsOneWidget);
  });

  testWidgets('no long-surface warning for a short surface interval', (
    tester,
  ) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9), runtimeMin: 5), // ends 9:05
        diveAt('b', DateTime.utc(2026, 7, 1, 9, 20)), // ~15min surface gap
      ],
    );
    expect(find.textContaining('longer than 30 minutes'), findsNothing);
    expect(find.text('Combine into one dive'), findsOneWidget);
  });

  group('overlapping selection -- multi-computer consolidation', () {
    /// Two overlapping dives from different computers, each with a short
    /// profile so the preview chart has something to draw.
    List<domain.Dive> consolidatableDives() => [
      diveAt(
        'a',
        DateTime.utc(2026, 7, 1, 9),
        runtimeMin: 30,
        diveComputerModel: 'Perdix',
        diveComputerSerial: 'serial-a',
        profile: _profile(30),
      ),
      diveAt(
        'b',
        DateTime.utc(2026, 7, 1, 9, 5),
        runtimeMin: 25,
        diveComputerModel: 'Teric',
        diveComputerSerial: 'serial-b',
        profile: _profile(25),
      ),
    ];

    testWidgets(
      'shows a preview chart with both dives\' depth series on the shared '
      'timeline',
      (tester) async {
        await pumpCombineDialog(tester, dives: consolidatableDives());

        expect(find.byType(DiveSparkline), findsOneWidget);
        final sparkline = tester.widget<DiveSparkline>(
          find.byType(DiveSparkline),
        );
        expect(sparkline.profile, isNotEmpty);
        expect(sparkline.extraSeries, hasLength(1));
        expect(sparkline.extraSeries.single.profile, isNotEmpty);
      },
    );

    testWidgets(
      'shows a primary selector with one radio tile per dive, defaulting to '
      'the earliest entry time',
      (tester) async {
        await pumpCombineDialog(tester, dives: consolidatableDives());

        expect(find.byType(RadioListTile<String>), findsNWidgets(2));
        // 'a' (9:00) is earliest -> preselected as the primary via the
        // ancestor RadioGroup.
        final radioGroup = tester.widget<RadioGroup<String>>(
          find.byType(RadioGroup<String>),
        );
        expect(radioGroup.groupValue, 'a');
        expect(find.textContaining('Perdix'), findsOneWidget);
        expect(find.textContaining('Teric'), findsOneWidget);
      },
    );

    testWidgets(
      'confirming calls DiveConsolidationService.apply with the selected '
      'primary as target and shows an Undo snackbar',
      (tester) async {
        final service = FakeDiveConsolidationService(mergedDiveId: 'a');
        await pumpCombineDialog(
          tester,
          dives: consolidatableDives(),
          consolidationService: service,
        );

        await tester.tap(find.text('Keep as one dive with both computers'));
        await tester.pumpAndSettle();

        expect(service.capturedTargetDiveId, 'a');
        expect(service.capturedSecondaryDiveIds, ['b']);
        // A fully overlapping selection keeps the strict overlap check.
        expect(service.capturedAlignment, isNull);

        // The dialog itself is gone.
        expect(find.text('Combine dives'), findsNothing);

        final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(snackBar.action, isNotNull);
        expect(snackBar.action!.label, 'Undo');
        expect(snackBar.persist, isFalse);
        expect(snackBar.showCloseIcon, isTrue);
      },
    );

    testWidgets(
      'picking the later dive as primary calls apply with that dive as '
      'target',
      (tester) async {
        final service = FakeDiveConsolidationService(mergedDiveId: 'a');
        await pumpCombineDialog(
          tester,
          dives: consolidatableDives(),
          consolidationService: service,
        );

        await tester.tap(find.textContaining('Teric'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Keep as one dive with both computers'));
        await tester.pumpAndSettle();

        expect(service.capturedTargetDiveId, 'b');
        expect(service.capturedSecondaryDiveIds, ['a']);
      },
    );

    testWidgets(
      'dives sharing a dive computer serial show the sameComputer error '
      'instead of the confirm button',
      (tester) async {
        await pumpCombineDialog(
          tester,
          dives: [
            diveAt(
              'a',
              DateTime.utc(2026, 7, 1, 9),
              runtimeMin: 30,
              diveComputerSerial: 'same-serial',
            ),
            diveAt(
              'b',
              DateTime.utc(2026, 7, 1, 9, 5),
              runtimeMin: 25,
              diveComputerSerial: 'same-serial',
            ),
          ],
        );

        expect(
          find.text(
            "These dives are from the same dive computer and can't be "
            'merged this way.',
          ),
          findsOneWidget,
        );
        expect(find.text('Keep as one dive with both computers'), findsNothing);
      },
    );

    testWidgets(
      'a same-computer copy of a stretch of the other dive can be combined and '
      'says its raw data is kept',
      (tester) async {
        final whole = _reef();
        // The second half of the same dive, re-downloaded from the same
        // computer as its own entry: same samples, clock restarted at 0.
        final secondHalf = [
          for (final p in whole)
            if (p.timestamp >= 1300)
              domain.DiveProfilePoint(
                timestamp: p.timestamp - 1300,
                depth: p.depth,
              ),
        ];
        await pumpCombineDialog(
          tester,
          dives: [
            diveAt(
              'a',
              DateTime.utc(2026, 7, 1, 9),
              runtimeMin: 48,
              diveComputerSerial: 'same-serial',
              profile: whole,
            ),
            diveAt(
              'b',
              DateTime.utc(2026, 7, 1, 9, 21, 40),
              runtimeMin: 26,
              diveComputerSerial: 'same-serial',
              profile: secondHalf,
            ),
          ],
        );

        expect(
          find.textContaining('imported again as its own dive'),
          findsOneWidget,
        );
        // No second computer joins the dive, so the button does not say so.
        expect(find.text('Keep as one dive'), findsOneWidget);
        expect(find.text('Keep as one dive with both computers'), findsNothing);
        expect(find.textContaining("can't be merged this way"), findsNothing);
        // Only the whole dive can be the primary: the copy's radio is off, so
        // the diver cannot pick it and lose the panel to an error.
        RadioListTile<String> tile(String id) => tester.widget(
          find.byWidgetPredicate(
            (w) => w is RadioListTile<String> && w.value == id,
          ),
        );
        expect(tile('a').enabled, isTrue);
        expect(tile('b').enabled, isFalse);
      },
    );

    testWidgets('two different computers show no copy hint', (tester) async {
      await pumpCombineDialog(tester, dives: consolidatableDives());

      expect(
        find.textContaining('imported again as its own dive'),
        findsNothing,
      );
    });
  });

  group('opened for a duplicate finding (consolidateOnly)', () {
    // The data quality inbox opens the dialog for a duplicate pair so the
    // diver picks which recording survives (#1690). A duplicate never wants
    // the sequential combine, so a pair that does not overlap is rejected the
    // way the consolidation service would reject it.
    testWidgets(
      'an overlapping pair still shows the primary selector and confirm',
      (tester) async {
        await pumpCombineDialog(
          tester,
          dives: [
            diveAt(
              'a',
              DateTime.utc(2026, 7, 1, 9),
              diveComputerSerial: 'serial-a',
            ),
            diveAt(
              'b',
              DateTime.utc(2026, 7, 1, 9, 5),
              diveComputerSerial: 'serial-b',
            ),
          ],
          consolidateOnly: true,
        );

        expect(find.byType(RadioListTile<String>), findsNWidgets(2));
        expect(
          find.text('Keep as one dive with both computers'),
          findsOneWidget,
        );
      },
    );
  });

  group('non-overlapping dives from different computers (#552)', () {
    testWidgets('preselects Merge with the hint when the profiles match', (
      tester,
    ) async {
      await pumpCombineDialog(tester, dives: _skewedPair());

      expect(find.text('Join into one dive'), findsOneWidget);
      expect(find.text('Merge as another computer'), findsOneWidget);
      expect(find.text(_sameDiveHint), findsOneWidget);
      expect(find.text('Best fit'), findsOneWidget);
      expect(
        find.textContaining("don't overlap in time, so one"),
        findsOneWidget,
      );
      expect(find.text('Keep as one dive with both computers'), findsOneWidget);
      expect(find.text('Combine into one dive'), findsNothing);
    });

    testWidgets('Join stays selected when the profiles differ', (tester) async {
      final dives = _skewedPair();
      await pumpCombineDialog(
        tester,
        dives: [
          dives.first,
          diveAt(
            'b',
            DateTime.utc(2026, 7, 1, 10, 6),
            runtimeMin: 34,
            diveComputerSerial: 'serial-b',
            profile: _square(),
          ),
        ],
      );

      expect(find.text('Merge as another computer'), findsOneWidget);
      expect(find.text(_sameDiveHint), findsNothing);
      expect(find.text('Combine into one dive'), findsOneWidget);
    });

    testWidgets('no preselect when a dive has no computer serial', (
      tester,
    ) async {
      await pumpCombineDialog(tester, dives: _skewedPair(serialB: null));

      expect(find.text('Merge as another computer'), findsOneWidget);
      expect(find.text(_sameDiveHint), findsNothing);
      expect(find.text('Combine into one dive'), findsOneWidget);
    });

    testWidgets('no Merge choice when both dives come from one computer', (
      tester,
    ) async {
      await pumpCombineDialog(tester, dives: _skewedPair(serialB: 'serial-a'));

      expect(find.text('Merge as another computer'), findsNothing);
      expect(find.text('Combine into one dive'), findsOneWidget);
    });

    testWidgets('no Merge choice when both dives share a computer id but '
        'carry no serial', (tester) async {
      final dives = _skewedPair(serialB: null);
      await pumpCombineDialog(
        tester,
        dives: [
          dives.first.copyWith(diveComputerSerial: '', computerId: 'comp-1'),
          dives.last.copyWith(computerId: 'comp-1'),
        ],
      );

      expect(find.text('Merge as another computer'), findsNothing);
      expect(find.text('Combine into one dive'), findsOneWidget);
    });

    testWidgets('the same-dive hint follows the chosen primary', (
      tester,
    ) async {
      // 'a' matches both others within tolerance, but 'b' and 'c' carry
      // opposite depth-sensor offsets, so they do not match each other.
      List<domain.DiveProfilePoint> biased(double bias) => [
        for (final p in _reef())
          domain.DiveProfilePoint(
            timestamp: p.timestamp,
            depth: p.depth > 1 ? p.depth + bias : p.depth,
          ),
      ];
      await pumpCombineDialog(
        tester,
        dives: [
          diveAt(
            'a',
            DateTime.utc(2026, 7, 1, 9),
            runtimeMin: 48,
            diveComputerModel: 'Perdix',
            diveComputerSerial: 'serial-a',
            profile: _reef(),
          ),
          diveAt(
            'b',
            DateTime.utc(2026, 7, 1, 10, 6),
            runtimeMin: 48,
            diveComputerModel: 'Teric',
            diveComputerSerial: 'serial-b',
            profile: biased(0.9),
          ),
          diveAt(
            'c',
            DateTime.utc(2026, 7, 1, 11, 30),
            runtimeMin: 48,
            diveComputerModel: 'Suunto',
            diveComputerSerial: 'serial-c',
            profile: biased(-0.9),
          ),
        ],
      );
      expect(find.text(_sameDiveHint), findsOneWidget);

      // Three radio tiles plus the alignment controls run past the
      // dialog's scroll viewport; an off-screen tap would hit the barrier
      // and dismiss the dialog, passing this test for the wrong reason.
      await tester.ensureVisible(find.textContaining('Teric'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Teric'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
            .groupValue,
        'b',
      );
      expect(find.text(_sameDiveHint), findsNothing);
    });

    testWidgets('switching to Join shows the sequential preview', (
      tester,
    ) async {
      await pumpCombineDialog(tester, dives: _skewedPair());

      await tester.tap(find.text('Join into one dive'));
      await tester.pumpAndSettle();

      expect(find.text('Combine into one dive'), findsOneWidget);
      expect(find.text('Best fit'), findsNothing);
    });

    testWidgets('Align starts redraws the preview at offset 0', (tester) async {
      await pumpCombineDialog(tester, dives: _skewedPair());
      int secondStart() => tester
          .widget<DiveSparkline>(find.byType(DiveSparkline))
          .extraSeries
          .single
          .profile
          .first
          .timestamp;

      expect(secondStart(), closeTo(-40, 2));
      await tester.tap(find.text('Align starts'));
      await tester.pumpAndSettle();
      expect(secondStart(), 0);
    });

    testWidgets('confirming Merge passes the alignment to apply', (
      tester,
    ) async {
      final service = FakeDiveConsolidationService(mergedDiveId: 'a');
      await pumpCombineDialog(
        tester,
        dives: _skewedPair(),
        consolidationService: service,
      );

      await tester.tap(find.text('Align starts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep as one dive with both computers'));
      await tester.pumpAndSettle();

      expect(service.capturedTargetDiveId, 'a');
      expect(service.capturedSecondaryDiveIds, ['b']);
      expect(service.capturedAlignment, ConsolidationAlignment.starts);
    });

    // Issue #6410: the cylinders only the other computer lists.
    group('unmatched cylinders', () {
      UnmatchedCylinder cylinder(
        String id, {
        CylinderHold? hold,
        bool leftOut = false,
      }) => UnmatchedCylinder(
        tankId: id,
        diveId: 'b',
        hold: hold,
        fromBackup: leftOut,
      );

      Future<void> openWith(
        WidgetTester tester,
        FakeDiveConsolidationService service,
      ) async {
        final pair = _skewedPair();
        await pumpCombineDialog(
          tester,
          dives: [
            pair.first,
            pair.last.copyWith(
              tanks: const [
                domain.DiveTank(
                  id: 'b1',
                  gasMix: domain.GasMix(o2: 99),
                  role: TankRole.bailout,
                ),
                domain.DiveTank(
                  id: 'b2',
                  gasMix: domain.GasMix(o2: 50),
                  role: TankRole.bailout,
                ),
              ],
            ),
          ],
          consolidationService: service,
        );
      }

      Future<FakeDiveConsolidationService> open(
        WidgetTester tester,
        List<UnmatchedCylinder> unmatched,
      ) async {
        final service = FakeDiveConsolidationService(mergedDiveId: 'a')
          ..unmatched = unmatched;
        await openWith(tester, service);
        return service;
      }

      Future<void> tap(WidgetTester tester, Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> confirm(WidgetTester tester) async {
        await tester.tap(find.text('Keep as one dive with both computers'));
        await tester.pumpAndSettle();
      }

      testWidgets('a backup\'s start unticked and the choice reaches apply', (
        tester,
      ) async {
        final service = await open(tester, [
          cylinder('b1', leftOut: true),
          cylinder('b2', hold: CylinderHold.readings),
        ]);
        expect(
          find.text('Cylinders only on the other computer'),
          findsOneWidget,
        );
        expect(find.text('Has pressures or a gas switch'), findsOneWidget);
        bool? ticked(String id) => tester
            .widget<CheckboxListTile>(find.byKey(ValueKey('unmatched_$id')))
            .value;
        expect(ticked('b1'), isFalse);
        expect(ticked('b2'), isTrue);

        for (final id in const ['b1', 'b2']) {
          final tile = find.byKey(ValueKey('unmatched_$id'));
          await tester.ensureVisible(tile);
          await tester.tap(tile);
          await tester.pumpAndSettle();
        }
        await confirm(tester);
        expect(service.capturedLeaveOutTankIds, {'b2'});
      });

      testWidgets('the choice survives another alignment', (tester) async {
        final service = await open(tester, [
          cylinder('b1', leftOut: true),
          cylinder('b2'),
        ]);
        for (final id in const ['b1', 'b2']) {
          final tile = find.byKey(ValueKey('unmatched_$id'));
          await tester.ensureVisible(tile);
          await tester.tap(tile);
          await tester.pumpAndSettle();
        }

        final starts = find.text('Align starts');
        await tester.ensureVisible(starts);
        await tester.tap(starts);
        await tester.pumpAndSettle();
        await confirm(tester);

        expect(service.capturedAlignment, ConsolidationAlignment.starts);
        expect(service.capturedLeaveOutTankIds, {'b2'});
      });

      testWidgets('the choice survives a look at Join', (tester) async {
        final service = await open(tester, [
          cylinder('b1', leftOut: true),
          cylinder('b2'),
        ]);
        await tap(tester, find.byKey(const ValueKey('unmatched_b1')));
        await tap(tester, find.byKey(const ValueKey('unmatched_b2')));
        await tap(tester, find.text('Join into one dive'));
        await tap(tester, find.text('Merge as another computer'));
        await confirm(tester);
        expect(service.capturedLeaveOutTankIds, {'b2'});
      });

      testWidgets('a load that ends late leaves the choice alone', (
        tester,
      ) async {
        final service = _SlowConsolidationService();
        await openWith(tester, service);
        // To the other dive as primary and back, before anything has loaded.
        await tap(tester, find.byType(RadioListTile<String>).at(1));
        await tap(tester, find.byType(RadioListTile<String>).at(0));
        expect(service.loads, hasLength(3));

        final cylinders = [cylinder('b1', leftOut: true), cylinder('b2')];
        service.loads.last.complete(cylinders);
        await tester.pumpAndSettle();
        await tap(tester, find.byKey(const ValueKey('unmatched_b2')));
        service.loads.first.complete(cylinders);
        await tester.pumpAndSettle();

        await confirm(tester);
        expect(service.capturedLeaveOutTankIds, {'b1', 'b2'});
      });

      testWidgets('untouched, the preset choice is passed on', (tester) async {
        final service = await open(tester, [cylinder('b1', leftOut: true)]);
        await confirm(tester);
        expect(service.capturedLeaveOutTankIds, {'b1'});
      });

      group('the preselected primary', () {
        DiveComputer computer(String id, {bool isBackup = false}) =>
            DiveComputer(
              id: id,
              name: id,
              isBackup: isBackup,
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            );

        Future<FakeDiveConsolidationService> merge(
          WidgetTester tester, {
          required Future<List<DiveComputer>> Function() computers,
        }) async {
          final service = FakeDiveConsolidationService(mergedDiveId: 'a');
          final pair = _skewedPair();
          await pumpCombineDialog(
            tester,
            dives: [
              pair.first.copyWith(computerId: 'backup'),
              pair.last.copyWith(computerId: 'main'),
            ],
            computers: computers,
            consolidationService: service,
          );
          return service;
        }

        testWidgets('is not the backup that started first', (tester) async {
          final service = await merge(
            tester,
            computers: () async => [
              computer('backup', isBackup: true),
              computer('main'),
            ],
          );
          await confirm(tester);
          expect(service.capturedTargetDiveId, 'b');
        });

        testWidgets('stays the earliest dive without a backup, among backups '
            'only, or when the computers cannot be read', (tester) async {
          for (final computers in <Future<List<DiveComputer>> Function()>[
            () async => [computer('backup'), computer('main')],
            () async => [
              computer('backup', isBackup: true),
              computer('main', isBackup: true),
            ],
            () async => throw StateError('no database'),
          ]) {
            final service = await merge(tester, computers: computers);
            await confirm(tester);
            expect(service.capturedTargetDiveId, 'a');
            await tester.pumpWidget(const SizedBox.shrink());
          }
        });
      });

      testWidgets('with none, the list stays away', (tester) async {
        final service = await open(tester, const []);
        expect(find.text('Cylinders only on the other computer'), findsNothing);
        await confirm(tester);
        expect(service.capturedLeaveOutTankIds, isEmpty);
      });
    });

    testWidgets('a mixed selection shows the alignment toggle instead of the '
        'not-overlapping error', (tester) async {
      final service = FakeDiveConsolidationService(mergedDiveId: 'a');
      await pumpCombineDialog(
        tester,
        dives: [
          diveAt(
            'a',
            DateTime.utc(2026, 7, 1, 9),
            runtimeMin: 48,
            diveComputerSerial: 'serial-a',
            profile: _reef(),
          ),
          diveAt(
            'b',
            DateTime.utc(2026, 7, 1, 9, 5),
            runtimeMin: 48,
            diveComputerSerial: 'serial-b',
            profile: _reef(),
          ),
          diveAt(
            'c',
            DateTime.utc(2026, 7, 1, 10, 30),
            runtimeMin: 48,
            diveComputerSerial: 'serial-c',
            profile: _reef(lead: 40),
          ),
        ],
        consolidationService: service,
      );

      expect(find.text(_notOverlapping), findsNothing);
      expect(find.text('Best fit'), findsOneWidget);
      expect(find.byType(RadioListTile<String>), findsNWidgets(3));
      expect(find.text('Join into one dive'), findsNothing);

      await tester.tap(find.text('Keep as one dive with both computers'));
      await tester.pumpAndSettle();
      expect(service.capturedAlignment, ConsolidationAlignment.bestFit);
    });

    testWidgets('an overlapping pair whose clock is wrong by under the '
        'runtime offers the toggle and lines up by profile (#4296)', (
      tester,
    ) async {
      final service = FakeDiveConsolidationService(mergedDiveId: 'a');
      await pumpCombineDialog(
        tester,
        dives: [
          diveAt(
            'a',
            DateTime.utc(2026, 7, 1, 9),
            runtimeMin: 48,
            diveComputerSerial: 'serial-a',
            profile: _reef(),
          ),
          // The same dive, its computer's clock 20 minutes fast: the records
          // still overlap.
          diveAt(
            'b',
            DateTime.utc(2026, 7, 1, 9, 20),
            runtimeMin: 48,
            diveComputerSerial: 'serial-b',
            profile: _reef(lead: 40),
          ),
        ],
        consolidationService: service,
      );

      expect(find.text('Best fit'), findsOneWidget);
      expect(find.textContaining("don't overlap in time"), findsNothing);
      expect(
        find.textContaining('match at a different time than the computers'),
        findsOneWidget,
      );
      final secondStart = tester
          .widget<DiveSparkline>(find.byType(DiveSparkline))
          .extraSeries
          .single
          .profile
          .first
          .timestamp;
      expect(secondStart, closeTo(-40, 2));

      await tester.tap(find.text('Keep as one dive with both computers'));
      await tester.pumpAndSettle();
      expect(service.capturedAlignment, ConsolidationAlignment.bestFit);
    });

    testWidgets('a mixed selection with an overlapping clock mismatch does '
        "not claim the records don't overlap (#4296)", (tester) async {
      await pumpCombineDialog(
        tester,
        dives: [
          diveAt(
            'a',
            DateTime.utc(2026, 7, 1, 9),
            runtimeMin: 48,
            diveComputerSerial: 'serial-a',
            profile: _reef(),
          ),
          // Overlaps 'a', its clock 20 minutes fast.
          diveAt(
            'b',
            DateTime.utc(2026, 7, 1, 9, 20),
            runtimeMin: 48,
            diveComputerSerial: 'serial-b',
            profile: _reef(lead: 40),
          ),
          // Does not overlap 'a' at all.
          diveAt(
            'c',
            DateTime.utc(2026, 7, 1, 10, 30),
            runtimeMin: 48,
            diveComputerSerial: 'serial-c',
            profile: _reef(lead: 40),
          ),
        ],
      );

      expect(find.text('Best fit'), findsOneWidget);
      expect(find.textContaining("don't overlap in time"), findsNothing);
      expect(
        find.textContaining('match at a different time than the computers'),
        findsOneWidget,
      );
    });

    testWidgets('consolidateOnly: a non-overlapping pair opens the Merge '
        'panel with the toggle and no Join choice', (tester) async {
      await pumpCombineDialog(
        tester,
        dives: [
          diveAt('a', DateTime.utc(2026, 7, 1, 9)),
          diveAt('b', DateTime.utc(2026, 7, 1, 10)),
        ],
        consolidateOnly: true,
      );

      expect(find.text(_notOverlapping), findsNothing);
      expect(find.text('Best fit'), findsOneWidget);
      expect(find.text('Keep as one dive with both computers'), findsOneWidget);
      expect(find.text('Join into one dive'), findsNothing);
      expect(find.text('Combine into one dive'), findsNothing);
    });

    testWidgets('consolidateOnly: one computer still shows the '
        'same-computer error', (tester) async {
      await pumpCombineDialog(
        tester,
        dives: [
          diveAt('a', DateTime.utc(2026, 7, 1, 9), diveComputerSerial: 'x'),
          diveAt('b', DateTime.utc(2026, 7, 1, 10), diveComputerSerial: 'x'),
        ],
        consolidateOnly: true,
      );

      expect(find.textContaining('same dive computer'), findsOneWidget);
    });

    testWidgets('the sequential preview fits a phone-width dialog', (
      tester,
    ) async {
      await pumpCombineDialog(
        tester,
        dives: _skewedPair(serialB: 'serial-a'),
        size: const Size(390, 844),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Combine into one dive'), findsOneWidget);
    });

    testWidgets('the Merge panel fits a phone-width dialog', (tester) async {
      await pumpCombineDialog(
        tester,
        dives: _skewedPair(),
        size: const Size(390, 844),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Best fit'), findsOneWidget);
    });
  });

  testWidgets('a combine rebuilds the sensor summaries it changed', (
    tester,
  ) async {
    // The condition engine reads the summaries; the originals are gone and
    // the merged dive is new, so its summary is built now.
    final requests = <String>[];
    SensorSummaryScheduler.instance.summaryRequestListener = (ids, force) =>
        requests.add('${(ids.toList()..sort()).join(',')}:$force');
    addTearDown(
      () => SensorSummaryScheduler.instance.summaryRequestListener = null,
    );
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9)),
        diveAt('b', DateTime.utc(2026, 7, 1, 10)),
      ],
      mergeService: _OkMergeService(),
    );
    await tester.tap(find.text('Combine into one dive'));
    await tester.pumpAndSettle();
    expect(requests, ['a,b,m:true']);
  });

  testWidgets('apply failure closes dialog and shows error snackbar', (
    tester,
  ) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9)),
        diveAt('b', DateTime.utc(2026, 7, 1, 10)),
      ],
      mergeService: _ThrowingMergeService(),
    );

    await tester.tap(find.text('Combine into one dive'));
    await tester.pumpAndSettle();

    // Dialog is gone; failure is surfaced as an error snackbar.
    expect(find.text('Combine dives'), findsNothing);
    expect(
      find.text("Couldn't combine the dives. Nothing was changed."),
      findsOneWidget,
    );
  });

  testWidgets('mixed-diver selection shows the mixed-divers message', (
    tester,
  ) async {
    await pumpCombineDialog(
      tester,
      dives: [
        diveAt('a', DateTime.utc(2026, 7, 1, 9)),
        diveAt('b', DateTime.utc(2026, 7, 1, 10), diverId: 'diver2'),
      ],
    );
    expect(
      find.text(
        "The selected dives belong to different divers and can't be combined.",
      ),
      findsOneWidget,
    );
    expect(find.text('Combine into one dive'), findsNothing);
  });

  testWidgets('selection that loads too few dives shows the generic error, '
      'not the mixed-divers message', (tester) async {
    // Two ids requested, but only one dive still exists by load time
    // (e.g. deleted locally or via sync) -> tooFewDives.
    await pumpCombineDialog(
      tester,
      dives: [diveAt('a', DateTime.utc(2026, 7, 1, 9))],
      requestIds: ['a', 'ghost'],
    );
    expect(
      find.text("Couldn't combine the dives. Nothing was changed."),
      findsOneWidget,
    );
    expect(
      find.text(
        "The selected dives belong to different divers and can't be combined.",
      ),
      findsNothing,
    );
    expect(find.text('Combine into one dive'), findsNothing);
  });
}
