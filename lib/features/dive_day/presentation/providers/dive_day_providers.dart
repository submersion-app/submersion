import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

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
  final dives = await repository.getDivesInRange(
    today.subtract(const Duration(days: 1)),
    today
        .add(const Duration(days: 1))
        .subtract(const Duration(milliseconds: 1)),
    diverId: diverId,
  );
  return diveDayDives(dives, today: today);
});
