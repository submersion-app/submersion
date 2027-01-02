import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_day/domain/dive_day_step.dart';
import 'package:submersion/features/dive_day/data/manual_pressure_observation_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';

/// The time now as dive times are stored: the device's wall clock flagged
/// UTC, so it compares with a dive's entry and exit as they are.
DateTime _wallClockNow() => asWallClockUtc(DateTime.now());

/// The Dive day page's clock (issue #6052): the wall clock now, then once a
/// second, for the time in the water and the surface interval. Lives only
/// while the page watches it.
// no-tick: a clock; it reads no table.
final diveDayClockProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  yield _wallClockNow();
  yield* Stream.periodic(const Duration(seconds: 1), (_) => _wallClockNow());
});

/// The start of today on the wall clock. Changes only at midnight, so what
/// watches it is rebuilt once a day rather than once a second.
// no-tick: derived from the clock; it reads no table.
final diveDayTodayProvider = Provider.autoDispose<DateTime>((ref) {
  final day = ref.watch(
    diveDayClockProvider.select((clock) {
      final now = clock.value;
      return now == null ? null : wallClockUtcDayStart(now);
    }),
  );
  return day ?? wallClockUtcDayStart(_wallClockNow());
});

/// The current diver's dives of today, oldest first (see [diveDayDives]).
/// Follows the dives table, so a dive marked from the lock screen, filled
/// by a download or synced from another device shows up, and follows the
/// date, so a page left open past midnight moves on to the new day.
final diveDayDivesProvider = FutureProvider.autoDispose<List<Dive>>((
  ref,
) async {
  final repository = ref.watch(diveRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchDivesChanges());
  final diverId = ref.watch(currentDiverIdProvider);
  final today = ref.watch(diveDayTodayProvider);
  if (diverId == null) return const [];
  // A day either side of today's start: a dive that went in late yesterday
  // and came out today is filed under yesterday's date.
  final recent = await repository.getDivesInRange(
    today.subtract(const Duration(days: 1)),
    today
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1)),
    diverId: diverId,
  );
  // And the diver's drafts, whenever they began: one left open for days (a
  // forgotten Surfaced) and closed today came out today, but is filed under
  // the date it went in, outside that range.
  final drafts = await repository.getDraftDives(diverId: diverId);
  final seen = <String>{};
  return diveDayDives([
    for (final dive in [...recent, ...drafts])
      if (seen.add(dive.id)) dive,
  ], today: today);
});

final manualPressureObservationsForDayProvider = FutureProvider.autoDispose((
  ref,
) async {
  final id = ref.watch(currentDiverIdProvider);
  if (id == null) return <ManualPressureObservation>[];
  final repository = ManualPressureObservationRepository();
  ref.invalidateSelfWhen(repository.watchChanges());
  return repository.getForDay(ref.watch(diveDayTodayProvider), diverId: id);
});

/// The dive whose debrief the page is showing, or null. Held in memory
/// only: a debrief is a few taps, not something to come back to after a
/// restart.
///
/// Auto-disposed, so it lasts only while the page is open: a debrief left
/// open when the page is left (a tap on the navigation bar or the recording
/// strip) is over. Kept, it would be the first thing shown on coming back,
/// after other dives had been made, and its answers would go to the wrong
/// dive.
class OpenDebrief extends Notifier<String?> {
  @override
  String? build() => null;

  void open(String diveId) => state = diveId;

  void close() => state = null;
}

// no-tick: page state; it reads no table.
final openDebriefProvider = NotifierProvider.autoDispose<OpenDebrief, String?>(
  OpenDebrief.new,
);

/// The dives whose debrief has opened by itself this app session, so each
/// does so once. Not auto-disposed: leaving the page and coming back must
/// not offer the same dive again.
class OfferedDebriefs extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void add(String diveId) {
    if (!state.contains(diveId)) state = {...state, diveId};
  }
}

// no-tick: page state; it reads no table.
final offeredDebriefsProvider = NotifierProvider<OfferedDebriefs, Set<String>>(
  OfferedDebriefs.new,
);

/// The step the page shows (see [diveDayStep]), from the draft open on this
/// device, the debrief in hand and the recorder.
// no-tick: derived from providers that follow their own tables.
final diveDayStepProvider = Provider.autoDispose<DiveDayStep>(
  (ref) => diveDayStep(
    draftOpen: ref.watch(markingDraftProvider).value != null,
    debriefOpen: ref.watch(openDebriefProvider) != null,
    recording: ref.watch(activeGpsRecordingProvider) != null,
  ),
);

/// Review is independent of the live marking clock. Include adjoining days
/// so a pre-entry reading can be matched to a dive after midnight.
final pressureReviewDivesProvider = FutureProvider.autoDispose
    .family<List<Dive>, DateTime>((ref, day) async {
      final id = ref.watch(currentDiverIdProvider);
      if (id == null) return const [];
      final repo = ref.watch(diveRepositoryProvider);
      ref.invalidateSelfWhen(repo.watchDivesChanges());
      final dives = await repo.getDivesInRange(
        DateTime.utc(day.year, day.month, day.day - 1),
        DateTime.utc(
          day.year,
          day.month,
          day.day + 2,
        ).subtract(const Duration(milliseconds: 1)),
        diverId: id,
      );
      return dives.where((d) => !d.isPlanned).toList()
        ..sort((a, b) => a.effectiveEntryTime.compareTo(b.effectiveEntryTime));
    });

final pressureHistoryProvider = FutureProvider.autoDispose
    .family<List<ManualPressureObservation>, DateTime>((ref, day) async {
      final id = ref.watch(currentDiverIdProvider);
      if (id == null) return const [];
      final repo = ManualPressureObservationRepository();
      ref.invalidateSelfWhen(repo.watchChanges());
      return repo.getForDay(day, diverId: id);
    });
