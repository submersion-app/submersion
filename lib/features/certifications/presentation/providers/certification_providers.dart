import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/models/sort_state_codec.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/certifications/domain/constants/certification_field.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/services/certification_supersession.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Repository provider
final certificationRepositoryProvider = Provider<CertificationRepository>((
  ref,
) {
  return CertificationRepository();
});

/// All certifications with their card images, for what renders or exports
/// them. Anything else reads [certificationMetadataProvider].
///
/// Self-invalidates whenever the `certifications` table changes -- including
/// when a sync applies remote changes -- so the list refreshes automatically,
/// while remaining a [FutureProvider] so imperative
/// `ref.read(provider.future)` reads still resolve.
final allCertificationsProvider = FutureProvider<List<Certification>>((
  ref,
) async {
  final repository = ref.watch(certificationRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCertificationsChanges());
  return repository.getAllCertifications(diverId: validatedDiverId);
});

/// Loads every certification of a given diver, with card images, whichever
/// profile is active: a dive's PDF export carries its owner's cards, and a
/// sibling dive from another profile (#2002) is not the active diver's
/// (#4458).
///
/// A loader rather than a cached family: an export reads it once, and a
/// family entry would keep that diver's card scans in memory for the rest of
/// the session.
typedef DiverCertificationsLoader =
    Future<List<Certification>> Function(String diverId);

// no-tick: the value is a CLOSURE, not a query result; each call reads fresh.
final diverCertificationsLoaderProvider = Provider<DiverCertificationsLoader>((
  ref,
) {
  final repository = ref.watch(certificationRepositoryProvider);
  return (diverId) => repository.getAllCertifications(diverId: diverId);
});

/// All certifications without their card images, so what depends on credential
/// data never waits on or holds the scans (issue #3848). Refreshes when a row
/// changes, and only then: a card's pages are not part of it.
final certificationMetadataProvider = FutureProvider<List<Certification>>((
  ref,
) async {
  final repository = ref.watch(certificationRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCertificationRowChanges());
  return repository.getCertificationMetadata(diverId: validatedDiverId);
});

/// The certifications the wallet draws, card images included. Auto-disposed
/// so the scans leave memory with the page (issue #3848).
final walletCertificationsProvider =
    FutureProvider.autoDispose<List<Certification>>((ref) async {
      final repository = ref.watch(certificationRepositoryProvider);
      // Before the await: leaving the page disposes this ref mid-build.
      ref.invalidateSelfWhen(repository.watchCertificationsChanges());
      final validatedDiverId = await ref.watch(
        validatedCurrentDiverIdProvider.future,
      );
      return repository.getAllCertifications(diverId: validatedDiverId);
    });

/// Certifications owned by a specific buddy (issue #553), without their card
/// images. Self-invalidates on any certifications-table change, including
/// sync.
final buddyCertificationsProvider =
    FutureProvider.family<List<Certification>, String>((ref, buddyId) async {
      final repository = ref.watch(certificationRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchCertificationRowChanges());
      return repository.getCertificationMetadataByBuddy(buddyId);
    });

/// Certifications for every buddy, keyed by buddy id — the picker-annotation
/// replacement for the removed allBuddyRolesProvider. Single batched query
/// (no N+1); self-invalidates on any certifications change (local or sync).
final allBuddyCertificationsProvider =
    FutureProvider<Map<String, List<Certification>>>((ref) async {
      final repository = ref.watch(certificationRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchCertificationRowChanges());
      final buddies = await ref.watch(allBuddiesProvider.future);
      return repository.getCertificationsForBuddies(
        buddies.map((b) => b.id).toList(),
      );
    });

/// Certification sort state provider
///
/// Comes back as the diver left it (issue #3748): the active diver's saved
/// sort, or the starting order below when there is none (or this build
/// cannot read it). Change it through `ListArrangementWrites`.
final certificationSortProvider = Provider<SortState<CertificationSortField>>(
  (ref) =>
      decodeSortState(
        ref.watch(
          settingsProvider.select((s) => s.listArrangements.certificationSort),
        ),
        CertificationSortField.values,
      ) ??
      const SortState(
        field: CertificationSortField.dateIssued,
        direction: SortDirection.descending,
      ),
);

/// Apply sorting to a list of certifications
///
/// Ties on the chosen field fall through to the other visible keys, then to
/// the id, so the order is total (issue #5070): Date Issued orders a day's
/// certifications by agency then title, Agency orders by newest first then
/// title, and Title orders by agency then newest first.
/// Dates compare by the calendar day the row shows, not the time of day.
/// [SortDirection.descending] is each field's reading order (newest first;
/// A to Z for text) and [SortDirection.ascending] reverses the whole chain,
/// tiebreakers included.
List<Certification> applyCertificationSorting(
  List<Certification> certifications,
  SortState<CertificationSortField> sort, {
  required AppLocalizations l10n,
  CertificationCatalog? catalog,
}) {
  final cat = catalog ?? CertificationCatalog.builtInOnly;
  // Text keys compare what the rows show, alphabetically: accents fold in
  // with their base letter and case does not split the alphabet, the same
  // collation the agency grouping uses.
  final collator = TextCollator();
  // The title key is the localized title, not the raw stored name, which is
  // blank for a certification saved without a custom title and "PADI : ..."
  // for legacy rows. Computed at most once per certification, and only for
  // those a comparison reaches (under the date and agency sorts only ties
  // do), in an identity map: Certification's value hashCode walks its photo
  // bytes.
  final titles = Map<Certification, String>.identity();
  String titleOf(Certification c) => titles.putIfAbsent(
    c,
    () => certificationTitleL10n(c, l10n, catalog: cat),
  );
  // The agency key is the agency's localized name, as each row shows it.
  final agencyNames = <String, String>{};
  String agencyOf(Certification c) => agencyNames.putIfAbsent(
    c.agency,
    () => cat.agency(c.agency).localizedName(l10n),
  );

  // Each key compares in reading order.
  // The date key is the calendar day the row shows (the value's own year,
  // month and day, as the date formatter reads them), so certifications
  // stored with different times of day still tie and fall through to the
  // agency and title. Undated sorts as oldest.
  DateTime dayOf(Certification c) {
    final d = c.issueDate;
    return d == null
        ? DateTime.utc(1900)
        : DateTime.utc(d.year, d.month, d.day);
  }

  int byDate(Certification a, Certification b) => dayOf(b).compareTo(dayOf(a));
  // Two agencies showing the same name stay in separate blocks, by id, as
  // the agency grouping keeps them.
  int byAgency(Certification a, Certification b) {
    final byName = collator.compare(agencyOf(a), agencyOf(b));
    return byName != 0 ? byName : a.agency.compareTo(b.agency);
  }

  int byTitle(Certification a, Certification b) =>
      collator.compare(titleOf(a), titleOf(b));

  final keys = switch (sort.field) {
    CertificationSortField.dateIssued => [byDate, byAgency, byTitle],
    CertificationSortField.agency => [byAgency, byDate, byTitle],
    CertificationSortField.name => [byTitle, byAgency, byDate],
  };

  int readingOrder(Certification a, Certification b) {
    for (final key in keys) {
      final comparison = key(a, b);
      if (comparison != 0) return comparison;
    }
    return a.id.compareTo(b.id);
  }

  final sorted = List<Certification>.from(certifications);
  sorted.sort(
    (a, b) => sort.direction == SortDirection.descending
        ? readingOrder(a, b)
        : readingOrder(b, a),
  );
  return sorted;
}

/// Single certification provider
final certificationByIdProvider = FutureProvider.family<Certification?, String>(
  (ref, id) async {
    final repository = ref.watch(certificationRepositoryProvider);
    ref.invalidateSelfWhen(repository.watchCertificationsChanges());
    return repository.getCertificationById(id);
  },
);

/// Certification search provider
final certificationSearchProvider =
    FutureProvider.family<List<Certification>, String>((ref, query) async {
      final validatedDiverId = await ref.watch(
        validatedCurrentDiverIdProvider.future,
      );
      if (query.isEmpty) {
        return ref.watch(certificationMetadataProvider).value ?? [];
      }
      final repository = ref.watch(certificationRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchCertificationRowChanges());
      return repository.searchCertifications(query, diverId: validatedDiverId);
    });

/// Expiring certifications provider (within 90 days by default)
final expiringCertificationsProvider =
    FutureProvider.family<List<Certification>, int>((ref, days) async {
      final repository = ref.watch(certificationRepositoryProvider);
      final validatedDiverId = await ref.watch(
        validatedCurrentDiverIdProvider.future,
      );
      ref.invalidateSelfWhen(repository.watchCertificationsChanges());
      return _withoutSuperseded(
        ref,
        await repository.getExpiringCertifications(
          days,
          diverId: validatedDiverId,
        ),
      );
    });

/// Expired certifications provider
final expiredCertificationsProvider = FutureProvider<List<Certification>>((
  ref,
) async {
  final repository = ref.watch(certificationRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCertificationsChanges());
  return _withoutSuperseded(
    ref,
    await repository.getExpiredCertifications(diverId: validatedDiverId),
  );
});

/// [certifications] without the ones a newer card of the diver's supersedes
/// (issue #5601). The queries already skip archived rows; supersession needs
/// every card of the holder, so it is decided over the diver's whole list.
Future<List<Certification>> _withoutSuperseded(
  Ref ref,
  List<Certification> certifications,
) async {
  if (certifications.isEmpty) return certifications;
  final superseding = supersedingCertifications(
    await ref.read(certificationMetadataProvider.future),
  );
  return [
    for (final c in certifications)
      if (!superseding.containsKey(c.id)) c,
  ];
}

/// Certifications by agency id (built-in enum name or custom id) provider
final certificationsByAgencyProvider =
    FutureProvider.family<List<Certification>, String>((ref, agency) async {
      final repository = ref.watch(certificationRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchCertificationsChanges());
      return repository.getCertificationsByAgency(agency);
    });

/// Certification list notifier for mutations. Its list carries no card
/// images: the list, table, pickers and home screen read it, and none of them
/// draw a card (issue #3848).
class CertificationListNotifier
    extends StateNotifier<AsyncValue<List<Certification>>> {
  final CertificationRepository _repository;
  final Ref _ref;
  String? _validatedDiverId;

  CertificationListNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    logFailure(
      _initializeAndLoad(),
      CertificationListNotifier,
      'initialize and load',
    );

    // Listen for diver changes and reload
    _ref.listen<String?>(currentDiverIdProvider, (previous, next) {
      if (previous != next) {
        state = const AsyncValue.loading();
        _ref.invalidate(validatedCurrentDiverIdProvider);
        _ref.invalidate(allCertificationsProvider);
        _ref.invalidate(certificationMetadataProvider);
        logFailure(
          _initializeAndLoad(),
          CertificationListNotifier,
          'initialize and load',
        );
      }
    });

    // Refresh when the certifications table changes (e.g. a sync writes rows
    // directly).
    final tableChangeSub = _repository.watchCertificationRowChanges().listen(
      (_) => _silentReloadCertifications(),
    );
    _ref.onDispose(tableChangeSub.cancel);
  }

  Future<void> _initializeAndLoad() async {
    state = const AsyncValue.loading();
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadCertifications();
  }

  Future<void> _loadCertifications() async {
    state = const AsyncValue.loading();
    try {
      final certifications = await _repository.getCertificationMetadata(
        diverId: _validatedDiverId,
      );
      state = AsyncValue.data(certifications);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Reload without flipping to a loading state, so table-driven refreshes
  /// (e.g. after a sync write) do not flash a spinner over existing data.
  /// Resolves the validated diver id first so a tick arriving before
  /// initialization completes still scopes the query correctly.
  Future<void> _silentReloadCertifications() async {
    try {
      _validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final certifications = await _repository.getCertificationMetadata(
        diverId: _validatedDiverId,
      );
      if (mounted) state = AsyncValue.data(certifications);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> refresh() async {
    // Get fresh validated diver ID before loading
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadCertifications();
    _ref.invalidate(allCertificationsProvider);
    _ref.invalidate(certificationMetadataProvider);
    _ref.invalidate(expiringCertificationsProvider(90));
    _ref.invalidate(expiredCertificationsProvider);
  }

  Future<void> updateCertification(Certification cert) async {
    await _repository.updateCertification(cert);
    await refresh();
    _ref.invalidate(certificationByIdProvider(cert.id));
  }

  Future<void> deleteCertification(String id) async {
    await _repository.deleteCertification(id);
    await refresh();
  }

  /// Archives [id], or restores it (issue #5601).
  Future<void> setArchived(String id, {required bool archived}) async {
    await _repository.setArchived(id, archived: archived);
    await refresh();
    _ref.invalidate(certificationByIdProvider(id));
  }
}

/// Each of the active diver's superseded certifications mapped to the newest
/// card that replaces it (issue #5601). Over [certificationMetadataProvider],
/// the list currency is evaluated over, so the two never disagree. Empty
/// until it loads, or when it fails, so a card never reads as superseded on
/// a guess.
final certificationSupersessionProvider = Provider<Map<String, Certification>>(
  (ref) => supersedingCertifications(
    ref.watch(certificationMetadataProvider).value ?? const [],
  ),
);

/// [certification]'s activity: archived by hand, superseded by a newer card
/// of the diver's, or active.
CertificationActivity watchCertificationActivity(
  WidgetRef ref,
  Certification certification,
) => certificationActivity(
  certification,
  ref.watch(certificationSupersessionProvider),
);

final certificationListNotifierProvider =
    StateNotifierProvider<
      CertificationListNotifier,
      AsyncValue<List<Certification>>
    >((ref) {
      final repository = ref.watch(certificationRepositoryProvider);
      return CertificationListNotifier(repository, ref);
    });

// ============================================================================
// Certification List View Mode
// ============================================================================

/// The certification list's view mode, as the diver left it (issue #3748);
/// same contract as [diveListViewModeProvider].
final certificationListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.certificationListViewMode));
});

// ============================================================================
// Certification Highlighted ID (for table mode detail pane)
// ============================================================================

/// Tracks the currently highlighted certification. Used by the table's
/// row highlight and by the phone-mode list to tint the last-visited
/// certification card on return from the detail page.
final highlightedCertificationIdProvider = StateProvider<String?>(
  (ref) => null,
);

// ============================================================================
// Certification Table View Config
// ============================================================================

/// Provider for the certification table view column configuration.
///
/// Persists column visibility, order, widths, and sort state per diver using
/// [ViewConfigRepository] under the key 'table_certifications'.
final certificationTableConfigProvider =
    StateNotifierProvider<
      EntityTableConfigNotifier<CertificationField>,
      EntityTableViewConfig<CertificationField>
    >((ref) {
      final notifier = EntityTableConfigNotifier<CertificationField>(
        defaultConfig: EntityTableViewConfig<CertificationField>(
          columns: [
            EntityTableColumnConfig(
              field: CertificationField.certName,
              isPinned: true,
            ),
            EntityTableColumnConfig(field: CertificationField.agency),
            EntityTableColumnConfig(field: CertificationField.level),
            EntityTableColumnConfig(field: CertificationField.issueDate),
            EntityTableColumnConfig(field: CertificationField.expiryDate),
            EntityTableColumnConfig(field: CertificationField.expiryStatus),
          ],
        ),
        fieldFromName: CertificationFieldAdapter.instance.fieldFromName,
      );
      final diverId = ref.watch(currentDiverIdProvider);
      if (diverId != null) {
        final repo = ref.watch(viewConfigRepositoryProvider);
        notifier.init(repo, diverId, 'table_certifications');
      }
      return notifier;
    });

// ============================================================================
// Certification Card View Config
// ============================================================================

/// Default card slot configuration for the detailed certification card view.
/// Certifications only support the detailed card layout (no compact variant).
final certificationDetailedCardConfigProvider =
    StateProvider<EntityCardViewConfig<CertificationField>>(
      (ref) => const EntityCardViewConfig<CertificationField>(
        slots: [
          EntityCardSlotConfig(
            slotId: 'title',
            field: CertificationField.certName,
          ),
          EntityCardSlotConfig(
            slotId: 'subtitle',
            field: CertificationField.agency,
          ),
          EntityCardSlotConfig(
            slotId: 'stat1',
            field: CertificationField.level,
          ),
          EntityCardSlotConfig(
            slotId: 'stat2',
            field: CertificationField.issueDate,
          ),
        ],
        extraFields: [],
      ),
    );
