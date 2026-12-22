import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/safety/domain/entities/cns_otu_snapshot.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/pages/cns_otu_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/info_sheets.dart';

void main() {
  const units = UnitFormatter(AppSettings());
  final lastDive = Dive(
    id: 'dive-1',
    dateTime: DateTime.utc(2026, 7, 17, 10),
    entryTime: DateTime.utc(2026, 7, 17, 10),
    diveNumber: 42,
    name: 'Blue Hole',
  );

  // 30m for 40 minutes on air: loaded well above surface equilibrium, so
  // TissueLiveService.hasResidualLoad reads true for a while after.
  List<TissueCompartment> loadedCompartments() {
    final algorithm = BuhlmannAlgorithm();
    algorithm.calculateSegment(
      depthMeters: 30,
      durationSeconds: 40 * 60,
      fN2: airN2Fraction,
      fHe: 0.0,
    );
    return algorithm.compartments;
  }

  Future<void> pumpCard(
    WidgetTester tester,
    CnsOtuSnapshot? snapshot, {
    double gfLow = 0.30,
    double gfHigh = 0.70,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          diveProvider.overrideWith((ref, id) async => lastDive),
          diveTypesProvider.overrideWith(
            (ref) async => const <DiveTypeEntity>[],
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            // Scrollable, same as CnsOtuPage's real ListView: the card can
            // now render an O2ToxicityCard, a tissue loading card and two
            // About cards, taller than the fixed test viewport.
            body: SingleChildScrollView(
              child: CnsOtuStatusCard(
                snapshot: snapshot,
                units: units,
                gfLow: gfLow,
                gfHigh: gfHigh,
              ),
            ),
          ),
        ),
      ),
    );
    // diveProvider resolves asynchronously; let _LastDiveHeader's second
    // build (with data) land before assertions run.
    await tester.pump();
  }

  /// The true instant of a dive that ended [ago] in real time.
  DateTime endedAgo(Duration ago) => clock.now().subtract(ago).toUtc();

  CnsOtuSnapshot snapshotOf({
    required DateTime lastDiveEnd,
    required O2Exposure? exposure,
    OtuRun? otuRun,
    DateTime? otuRunLastDay,
    DateTime? computedAt,
    List<TissueCompartment>? endOfDiveCompartments,
    EsotStatus? esot,
  }) {
    final now = NoFlyService.wallClockNowUtc();
    return CnsOtuSnapshot(
      esot: esot,
      lastDiveId: 'dive-1',
      lastDiveEnd: lastDiveEnd,
      exposure: exposure,
      otuRun: otuRun,
      // Today unless given: the run is current.
      otuRunLastDay:
          otuRunLastDay ?? DateTime.utc(now.year, now.month, now.day),
      computedAt: computedAt ?? now,
      endOfDiveCompartments: endOfDiveCompartments,
    );
  }

  testWidgets('shows no active load without a snapshot', (tester) async {
    await pumpCard(tester, null);
    expect(find.text('No active load'), findsOneWidget);
  });

  testWidgets('shows no active load once CNS and OTU have both cleared', (
    tester,
  ) async {
    final lastDiveEnd = endedAgo(const Duration(hours: 30));
    await pumpCard(
      tester,
      snapshotOf(
        lastDiveEnd: lastDiveEnd,
        exposure: const O2Exposure(cnsEnd: 40.0),
      ),
    );
    expect(find.text('No active load'), findsOneWidget);
  });

  testWidgets('shows the live CNS/OTU card for a recent dive', (tester) async {
    final lastDiveEnd = endedAgo(const Duration(minutes: 30));
    await pumpCard(
      tester,
      snapshotOf(
        lastDiveEnd: lastDiveEnd,
        exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
        otuRun: const OtuRun.singleDay(50.0),
      ),
    );

    expect(find.text('No active load'), findsNothing);
    expect(find.textContaining('Oxygen Toxicity'), findsOneWidget);
    // "This dive"/"this-dive" wording would wrongly imply a dive in
    // progress; the card must use the "last dive" phrasing instead.
    expect(find.textContaining('this dive'), findsNothing);
    expect(find.textContaining('Before last dive'), findsOneWidget);
    expect(find.textContaining('Last dive:'), findsOneWidget);
    expect(find.text('Last Dive'), findsOneWidget);
    // Identifies which dive this live readout is projected from.
    expect(find.text('#42'), findsOneWidget);
    expect(find.text('Blue Hole'), findsOneWidget);
  });

  testWidgets(
    'the "last dive" CNS delta stays at the dive\'s own value as CNS decays, '
    'not shrinking toward 0',
    (tester) async {
      // cnsStart 10, cnsEnd 50 -> the dive itself added 40 points. Long
      // enough ago that live CNS has decayed well below that 40-point delta,
      // so a delta re-derived from the LIVE value would read lower than 40.
      final lastDiveEnd = endedAgo(const Duration(hours: 3));
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: lastDiveEnd,
          exposure: const O2Exposure(cnsStart: 10.0, cnsEnd: 50.0),
        ),
      );

      expect(find.textContaining('Last dive: +40.0%'), findsOneWidget);
    },
  );

  testWidgets(
    'drops the OTU bar once a whole day without a dive has passed since the '
    'run\'s last diving day',
    (tester) async {
      final now = NoFlyService.wallClockNowUtc();
      final twoDaysAgo = DateTime.utc(now.year, now.month, now.day - 2);
      await pumpCard(
        tester,
        snapshotOf(
          // A recent CNS keeps the card up, so the OTU part renders to check.
          lastDiveEnd: endedAgo(const Duration(minutes: 30)),
          exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
          otuRun: const OtuRun(otu: 250.0, days: 2, dayOtu: 125.0),
          otuRunLastDay: twoDaysAgo,
        ),
      );

      expect(find.text('Last Dive'), findsOneWidget);
      expect(find.textContaining('Days in a row'), findsNothing);
      expect(find.textContaining('250 /'), findsNothing);
    },
  );

  testWidgets('the day and the run from the snapshot (#5215)', (tester) async {
    await pumpCard(
      tester,
      snapshotOf(
        lastDiveEnd: endedAgo(const Duration(minutes: 30)),
        // The dive's own-day total (otuStart + otu) is not the run's.
        exposure: const O2Exposure(otuStart: 200.0, otu: 20.0),
        otuRun: const OtuRun(otu: 930.0, days: 3, dayOtu: 310.0),
      ),
    );

    expect(find.text('Days in a row: 3'), findsOneWidget);
    expect(find.textContaining('930 / 1860 OTU (50%)'), findsOneWidget);
    expect(find.textContaining('310 / 850 OTU (36%)'), findsOneWidget);
    expect(find.text('Weekly'), findsNothing);
  });

  testWidgets('a run read the day after it was computed goes on into today '
      'with nothing dived yet', (tester) async {
    final now = NoFlyService.wallClockNowUtc();
    final yesterday = DateTime.utc(now.year, now.month, now.day - 1);
    await pumpCard(
      tester,
      snapshotOf(
        lastDiveEnd: endedAgo(const Duration(hours: 1)),
        exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
        otuRun: const OtuRun(otu: 930.0, days: 3, dayOtu: 310.0),
        otuRunLastDay: yesterday,
        computedAt: yesterday.add(const Duration(hours: 22)),
      ),
    );

    expect(find.text('Days in a row: 4'), findsOneWidget);
    expect(find.textContaining('930 / 2100 OTU (44%)'), findsOneWidget);
    expect(find.textContaining('0 / 850 OTU (0%)'), findsOneWidget);
  });

  testWidgets('a multi-day gap reads in days and hours', (tester) async {
    await pumpCard(
      tester,
      snapshotOf(
        lastDiveEnd: endedAgo(const Duration(days: 3, hours: 4, minutes: 30)),
        exposure: const O2Exposure(otu: 20.0),
        otuRun: const OtuRun(otu: 200.0, days: 2, dayOtu: 100.0),
      ),
    );

    expect(find.text('Last dive ended 3d 4h ago'), findsOneWidget);
  });

  group('CNS that is only a minimum', () {
    const note = 'An earlier dive has no oxygen data, so this may be higher.';

    testWidgets('keeps the card on screen, however low the figure', (
      tester,
    ) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(hours: 1)),
          exposure: const O2Exposure(cnsUnknownDiveAge: Duration.zero),
        ),
      );

      expect(find.text('No active load'), findsNothing);
      expect(find.text(note), findsOneWidget);
    });

    testWidgets('reads as clear once the unknown dive is outside the recovery '
        'window', (tester) async {
      // Fixed, not wallClockNowUtc() off the live clock: that reinterprets
      // the process's local digits as UTC, and the widget separately reads
      // clock.now().toUtc() (the true instant) for elapsed time. Outside
      // UTC (the Test job runs Sydney, see ci.yaml) those two diverge by
      // the zone offset, eating into this test's 1-hour margin between its
      // 13-hour dive age and the 24-hour recovery window (issue #3659's
      // bug class).
      final fixedNow = DateTime.utc(2026, 1, 1, 12);
      await withClock(Clock.fixed(fixedNow), () async {
        await pumpCard(
          tester,
          snapshotOf(
            lastDiveEnd: fixedNow.subtract(const Duration(hours: 13)),
            exposure: const O2Exposure(cnsUnknownDiveAge: Duration(hours: 12)),
          ),
        );

        expect(find.text('No active load'), findsOneWidget);
      });
    });

    testWidgets('drops the note when OTU alone keeps the card up', (
      tester,
    ) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(days: 2)),
          exposure: const O2Exposure(cnsUnknownDiveAge: Duration(hours: 1)),
          otuRun: const OtuRun(otu: 120, days: 2, dayOtu: 60),
        ),
      );

      expect(find.text('No active load'), findsNothing);
      expect(find.text(note), findsNothing);
    });
  });

  group('last dive without a profile', () {
    testWidgets('warns and shows the known OTU of the run', (tester) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(hours: 2)),
          exposure: null,
          otuRun: const OtuRun(otu: 150.0, days: 2, dayOtu: 75.0),
        ),
      );

      expect(find.text('Last dive has no profile'), findsOneWidget);
      expect(find.text('No active load'), findsNothing);
      expect(find.text('Days in a row: 2'), findsOneWidget);
      expect(find.textContaining('150 / 1400 OTU'), findsOneWidget);
      expect(find.textContaining('75 / 850 OTU'), findsOneWidget);
      // CNS is unknown, so no CNS reading is offered at all.
      expect(find.text('CNS Oxygen Clock'), findsNothing);
      expect(find.text('#42'), findsOneWidget);
      // The no-profile warning already explains the missing tissue data.
      expect(find.text('Tissue loading not available'), findsNothing);
    });

    testWidgets('warns even with no known OTU', (tester) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(hours: 2)),
          exposure: null,
          otuRun: const OtuRun.singleDay(0),
        ),
      );

      expect(find.text('Last dive has no profile'), findsOneWidget);
    });

    testWidgets('reads as clear once the run it ended has lapsed', (
      tester,
    ) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(days: 2, minutes: 1)),
          exposure: null,
        ),
      );

      expect(find.text('Last dive has no profile'), findsNothing);
      expect(find.text('No active load'), findsOneWidget);
    });
  });

  testWidgets('OTU carried over from earlier days of the run alone counts '
      'as an active load', (tester) async {
    // The last dive itself added no CNS/OTU, but the earlier days of the run
    // did.
    final lastDiveEnd = endedAgo(const Duration(hours: 10));
    await pumpCard(
      tester,
      snapshotOf(
        lastDiveEnd: lastDiveEnd,
        exposure: const O2Exposure(cnsEnd: 0.0, otu: 0.0),
        otuRun: const OtuRun(otu: 200.0, days: 2, dayOtu: 100.0),
      ),
    );

    expect(find.text('No active load'), findsNothing);
    expect(find.textContaining('Oxygen Toxicity'), findsOneWidget);
  });

  group('tissue loading', () {
    testWidgets('renders the tissue card for a recent, loaded dive', (
      tester,
    ) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(minutes: 30)),
          exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
          otuRun: const OtuRun.singleDay(50.0),
          endOfDiveCompartments: loadedCompartments(),
        ),
      );

      expect(find.text('Tissue Loading'), findsOneWidget);
    });

    testWidgets(
      'a tissue load alone counts as active even once CNS/OTU have cleared',
      (tester) async {
        // Long enough that CNS and daily OTU have both decayed under their
        // epsilon, short enough that the loaded compartments have not yet
        // off-gassed down to hasResidualLoad's own epsilon. Without the
        // hasActiveLoad fix this used to read as "No active load".
        final lastDiveEnd = endedAgo(const Duration(hours: 20));
        await pumpCard(
          tester,
          snapshotOf(
            lastDiveEnd: lastDiveEnd,
            exposure: const O2Exposure(cnsEnd: 40.0),
            endOfDiveCompartments: loadedCompartments(),
          ),
        );

        expect(find.text('No active load'), findsNothing);
        expect(find.text('Tissue Loading'), findsOneWidget);
      },
    );

    testWidgets(
      'says why there is no tissue card without end-of-dive compartments '
      '(e.g. gauge mode, withheld rebreather)',
      (tester) async {
        final lastDiveEnd = endedAgo(const Duration(minutes: 30));
        await pumpCard(
          tester,
          snapshotOf(
            lastDiveEnd: lastDiveEnd,
            exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
            otuRun: const OtuRun.singleDay(50.0),
          ),
        );

        expect(find.text('Tissue Loading'), findsNothing);
        expect(find.text('Tissue loading not available'), findsOneWidget);
      },
    );

    testWidgets(
      'keeps the tissue card once the compartments are back at surface '
      'equilibrium, with a no residual load note (issue #4228)',
      (tester) async {
        await pumpCard(
          tester,
          snapshotOf(
            // Four days: every compartment is at surface equilibrium, while
            // a current run keeps the CNS/OTU part in its active state.
            lastDiveEnd: endedAgo(const Duration(days: 4)),
            exposure: const O2Exposure(),
            otuRun: const OtuRun.singleDay(50.0),
            endOfDiveCompartments: loadedCompartments(),
          ),
        );

        expect(find.text('Tissue Loading'), findsOneWidget);
        expect(find.text('No residual tissue load'), findsOneWidget);
        // The tissue card explains itself through its header info icon
        // (#4377), not a separate About card.
        expect(find.text('About Tissue Loading'), findsNothing);
        expect(find.byType(InfoButton), findsWidgets);
        expect(await openEveryInfoSheet(tester), greaterThan(0));
      },
    );

    testWidgets(
      'still shows the tissue card once CNS, OTU and tissues have all '
      'cleared (issue #4228)',
      (tester) async {
        await pumpCard(
          tester,
          snapshotOf(
            lastDiveEnd: endedAgo(const Duration(days: 9)),
            exposure: const O2Exposure(),
            endOfDiveCompartments: loadedCompartments(),
          ),
        );

        expect(find.text('No active load'), findsOneWidget);
        expect(find.text('No residual tissue load'), findsOneWidget);
        expect(find.text('Tissue Loading'), findsOneWidget);
        // Which dive the readout is projected from stays identified.
        expect(find.text('#42'), findsOneWidget);
      },
    );

    testWidgets(
      'tissues still refilling after oxygen deco keep the load active '
      '(issue #4228)',
      (tester) async {
        // Surface-saturated, then 20 minutes on pure oxygen at 6 m: the fast
        // compartments end far below the surface N2 level. Ten minutes on
        // air later, nothing sits above it (hasResidualLoad reads clear) but
        // the medium compartments are still taking nitrogen back up. With
        // CNS and OTU clear this used to read "No active load" next to a
        // tissue card that was visibly still moving.
        final algorithm = BuhlmannAlgorithm();
        algorithm.calculateSegment(
          depthMeters: 6,
          durationSeconds: 20 * 60,
          fN2: 0.0,
          fHe: 0.0,
        );
        await pumpCard(
          tester,
          snapshotOf(
            lastDiveEnd: endedAgo(const Duration(minutes: 10)),
            exposure: const O2Exposure(),
            endOfDiveCompartments: algorithm.compartments,
          ),
        );

        expect(find.text('No active load'), findsNothing);
        expect(find.text('No residual tissue load'), findsNothing);
        expect(find.text('Tissue Loading'), findsOneWidget);
      },
    );

    testWidgets(
      'an empty tissue status reads as not available, without the tissue '
      'explanation',
      (tester) async {
        await pumpCard(
          tester,
          snapshotOf(
            lastDiveEnd: endedAgo(const Duration(minutes: 30)),
            exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
            otuRun: const OtuRun.singleDay(50.0),
            endOfDiveCompartments: const [],
          ),
        );

        expect(find.text('Tissue loading not available'), findsOneWidget);
        expect(find.text('About Tissue Loading'), findsNothing);
        expect(find.text('Tissue Loading'), findsNothing);
      },
    );

    testWidgets('no residual load note while a load remains', (tester) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(minutes: 30)),
          exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
          otuRun: const OtuRun.singleDay(50.0),
          endOfDiveCompartments: loadedCompartments(),
        ),
      );

      expect(find.text('Tissue Loading'), findsOneWidget);
      expect(find.text('No residual tissue load'), findsNothing);
    });
  });

  group('ESOT (#5254)', () {
    EsotStatus esotOf(double dose) {
      final today = NoFlyService.wallClockNowUtc();
      return EsotStatus(
        esot: dose,
        start: EsotDose.zero,
        end: EsotDose(dose: dose, exposureHours: 1),
        run: EsotRun(
          countedDays: [DateTime.utc(today.year, today.month, today.day)],
          highestDose: dose,
        ),
      );
    }

    testWidgets('shows the dose now and the run under the OTU rows', (
      tester,
    ) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(minutes: 30)),
          exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
          otuRun: const OtuRun.singleDay(50.0),
          esot: esotOf(200),
        ),
      );

      expect(find.text('Equivalent Surface Oxygen Time'), findsOneWidget);
      expect(find.text('Since 12 h rest'), findsOneWidget);
      expect(find.text('Diving days: 1 of 7'), findsOneWidget);
      // A live readout, not a dive: no "This Dive" ESOT row.
      expect(find.text('200 ESOT'), findsNothing);
    });

    testWidgets('a run that still binds is an active load', (tester) async {
      // Five days at 480 ended two days ago: the dose has long cleared and
      // OTU's run is over, but a dive today would be day 6 of a 5-day run.
      final today = NoFlyService.wallClockNowUtc();
      final lastDay = DateTime.utc(today.year, today.month, today.day - 1);
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(hours: 30)),
          exposure: const O2Exposure(cnsEnd: 40.0),
          esot: EsotStatus(
            esot: 200,
            start: EsotDose.zero,
            end: const EsotDose(dose: 480, exposureHours: 10),
            run: EsotRun(
              countedDays: [
                for (var d = 4; d >= 0; d--)
                  DateTime.utc(lastDay.year, lastDay.month, lastDay.day - d),
              ],
              highestDose: 480,
            ),
          ),
        ),
      );

      expect(find.text('No active load'), findsNothing);
      expect(find.text('Diving days: 5 of 5'), findsOneWidget);
    });

    testWidgets('omits the section when the status is unknown', (tester) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(minutes: 30)),
          exposure: const O2Exposure(cnsEnd: 40.0, otu: 20.0),
          otuRun: const OtuRun.singleDay(50.0),
        ),
      );

      expect(find.text('Equivalent Surface Oxygen Time'), findsNothing);
    });

    testWidgets('shows it beside OTU when the last dive has no profile', (
      tester,
    ) async {
      await pumpCard(
        tester,
        snapshotOf(
          lastDiveEnd: endedAgo(const Duration(minutes: 30)),
          exposure: null,
          otuRun: const OtuRun.singleDay(50.0),
          esot: esotOf(150),
        ),
      );

      expect(find.text('Equivalent Surface Oxygen Time'), findsOneWidget);
    });
  });
}
