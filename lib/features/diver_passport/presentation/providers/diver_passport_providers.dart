import 'package:clock/clock.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/local_day_changes.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/diver_passport/domain/passport_certifications.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/career_totals.dart';
import 'package:submersion/features/insights/presentation/providers/career_totals_provider.dart';

/// Everything the diver passport shows for one diver.
class DiverPassport {
  final Diver diver;

  /// Logged dives plus those from before Submersion, as elsewhere in the app.
  final CareerTotals totals;

  /// Distinct sites in the logbook. Earlier dives name no site.
  final int siteCount;

  /// When the newest logged dive began, as wall clock; null with none.
  final DateTime? lastDive;

  /// The day the passport was read, which "3 days ago" counts from.
  final DateTime today;
  final PassportCertifications certifications;

  const DiverPassport({
    required this.diver,
    required this.totals,
    required this.siteCount,
    required this.lastDive,
    required this.today,
    required this.certifications,
  });

  /// This passport as it reads for [diver]: the same diver mid-edit, or as
  /// just saved. The totals follow the earlier dives [diver] has.
  DiverPassport withDiver(Diver diver) => DiverPassport(
    diver: diver,
    totals: CareerTotals.from(
      loggedDives: totals.loggedDives,
      loggedTimeSeconds: totals.loggedTimeSeconds,
      priorDives: diver.priorDiveCount,
      priorTimeSeconds: diver.priorDiveTimeSeconds,
      divingSince: diver.divingSince,
    ),
    siteCount: siteCount,
    lastDive: lastDive,
    today: today,
    certifications: certifications,
  );
}

/// The active diver's cards as the passport shows them: on the passport
/// itself and in its Home panel.
final passportCertificationsProvider =
    FutureProvider.autoDispose<PassportCertifications>((ref) async {
      final catalog = ref.watch(certificationCatalogSyncProvider);
      return PassportCertifications.from(
        await ref.watch(certificationMetadataProvider.future),
        catalog: catalog,
      );
    });

/// The active diver's passport, or null when there is no diver profile.
final diverPassportProvider = FutureProvider.autoDispose<DiverPassport?>((
  ref,
) async {
  // Every watch comes before the first await, so the reads run in parallel.
  // "3 days ago" is one day more after midnight.
  ref.invalidateSelfWhen(localDayChanges());
  final results = await (
    ref.watch(currentDiverProvider.future),
    ref.watch(careerTotalsProvider.future),
    ref.watch(diveStatisticsProvider.future),
    ref.watch(passportCertificationsProvider.future),
    ref.watch(recentDivesProvider.future),
  ).wait;
  final (diver, totals, statistics, certifications, recentDives) = results;
  if (diver == null) return null;
  return DiverPassport(
    diver: diver,
    totals: totals,
    siteCount: statistics.totalSites,
    lastDive: recentDives.firstOrNull?.effectiveEntryTime,
    today: clock.now(),
    certifications: certifications,
  );
});
