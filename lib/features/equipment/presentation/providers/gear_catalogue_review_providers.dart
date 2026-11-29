import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_apply_service.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Writes the review list's answers to the diver's gear (issue #5196).
// no-tick: a service; it holds no data.
final gearCatalogueApplyServiceProvider = Provider<GearCatalogueApplyService>(
  (ref) => GearCatalogueApplyService(
    repository: ref.watch(equipmentRepositoryProvider),
  ),
);

/// The diver's gear items the equipment catalogue can add to, each with
/// its record. The notice on the gear list and the review list both read
/// this one list; it is found again whenever the gear or the catalogue
/// changes.
final gearCataloguePairsProvider = FutureProvider<List<GearCataloguePair>>((
  ref,
) async {
  final items = await ref.watch(allEquipmentProvider.future);
  final catalogue = await ref.watch(equipmentCatalogueProvider.future);
  return findGearCataloguePairs(items, catalogue);
});

/// What follows every write from the review list: the pairs are found
/// again, and the gear lists some screens hold in memory are told.
///
/// Takes the container, not a Ref: the diver may leave the page while the
/// write is under way, and this must still happen.
void gearCatalogueWritten(ProviderContainer container) {
  container
    ..invalidate(gearCataloguePairsProvider)
    ..invalidate(allEquipmentProvider)
    ..invalidate(activeEquipmentProvider)
    ..invalidate(equipmentByStatusProvider)
    ..invalidate(equipmentListNotifierProvider);
}

/// What the review list shows: the pairs, the ticked rows (by item id),
/// the fields chosen for a row in its comparison, and whether a write is
/// under way.
class GearCatalogueReviewState {
  const GearCatalogueReviewState({
    this.pairs = const [],
    this.ticked = const {},
    this.fieldsByKey = const {},
    this.isWriting = false,
  });

  final List<GearCataloguePair> pairs;
  final Set<String> ticked;

  /// By [GearCataloguePair.key], the fields the diver left ticked in the
  /// row's comparison. A grown offer is a new key, so its new fields are
  /// never turned down without having been shown.
  final Map<String, Set<String>> fieldsByKey;

  /// A write is under way and the pairs have not been found again since,
  /// so nothing more is sent until the list has caught up.
  final bool isWriting;

  int get tickedCount => ticked.length;

  /// The fields applying [pair] takes: what the diver chose in its
  /// comparison, else the ones its offer ticks.
  Set<String> fieldsFor(GearCataloguePair pair) =>
      fieldsByKey[pair.key] ??
      {
        for (final row in pair.offer.rows)
          if (row.startTicked) row.fieldName,
      };

  List<GearCataloguePair> of(GearPairKind kind) => [
    for (final pair in pairs)
      if (pair.kind == kind) pair,
  ];

  GearCatalogueReviewState copyWith({
    List<GearCataloguePair>? pairs,
    Set<String>? ticked,
    Map<String, Set<String>>? fieldsByKey,
    bool? isWriting,
  }) => GearCatalogueReviewState(
    pairs: pairs ?? this.pairs,
    ticked: ticked ?? this.ticked,
    fieldsByKey: fieldsByKey ?? this.fieldsByKey,
    isWriting: isWriting ?? this.isWriting,
  );
}

/// Holds the review list's ticks while the pairs are found again after
/// each change, as the site catalogue's review list does.
///
/// A Same model row is ticked when it first appears; a Check these row is
/// not. After that the tick is the diver's: finding the pairs again never
/// re-ticks a row they un-ticked, and drops what belonged to pairs that
/// have gone.
class GearCatalogueReviewNotifier
    extends StateNotifier<GearCatalogueReviewState> {
  GearCatalogueReviewNotifier(Ref ref)
    : _container = ref.container,
      super(const GearCatalogueReviewState()) {
    ref.listen<AsyncValue<List<GearCataloguePair>>>(
      gearCataloguePairsProvider,
      (_, next) => _take(next),
      fireImmediately: true,
    );
  }

  /// Every read goes through the container: a write started here must
  /// finish after the diver leaves the page.
  final ProviderContainer _container;
  static final _log = LoggerService.forClass(GearCatalogueReviewNotifier);

  /// The pairs already seeded, as item id and record id.
  Set<String> _seeded = const {};

  static String _seedKey(GearCataloguePair pair) =>
      '${pair.item.id}|${pair.record.id}';

  void _take(AsyncValue<List<GearCataloguePair>> next) {
    final pairs = next.value;
    if (pairs == null || !mounted) return;
    final seededBefore = _seeded;
    _seeded = {for (final pair in pairs) _seedKey(pair)};
    // A tick is about the record the diver saw the item paired with.
    final present = {
      for (final pair in pairs)
        if (seededBefore.contains(_seedKey(pair))) pair.item.id,
    };
    final keys = {for (final pair in pairs) pair.key};
    state = state.copyWith(
      pairs: pairs,
      ticked: {
        ...state.ticked.intersection(present),
        for (final pair in pairs)
          if (pair.kind == GearPairKind.sameModel &&
              !seededBefore.contains(_seedKey(pair)))
            pair.item.id,
      },
      fieldsByKey: {
        for (final entry in state.fieldsByKey.entries)
          if (keys.contains(entry.key)) entry.key: entry.value,
      },
    );
  }

  void toggle(String itemId) {
    final ticked = {...state.ticked};
    if (!ticked.remove(itemId)) ticked.add(itemId);
    state = state.copyWith(ticked: ticked);
  }

  /// Ticks every row of [kind], or unticks them all when they already are.
  void toggleSection(GearPairKind kind) {
    final ids = {for (final pair in state.of(kind)) pair.item.id};
    final all = ids.every(state.ticked.contains);
    state = state.copyWith(
      ticked: all ? state.ticked.difference(ids) : {...state.ticked, ...ids},
    );
  }

  /// Keeps the fields the diver left ticked in [pair]'s comparison.
  void setFields(GearCataloguePair pair, Set<String> fields) {
    state = state.copyWith(
      fieldsByKey: {...state.fieldsByKey, pair.key: fields},
    );
  }

  /// Applies every ticked row; returns how many items were written. Null
  /// when there is nothing to do: nothing ticked, or a write is running.
  Future<int?> applyTicked() => _apply([
    for (final pair in state.pairs)
      if (state.ticked.contains(pair.item.id))
        (pair: pair, ticked: state.fieldsFor(pair)),
  ]);

  /// Applies one pair now, with [fields].
  Future<int?> applyOne(GearCataloguePair pair, Set<String> fields) =>
      _apply([(pair: pair, ticked: fields)]);

  Future<int?> _apply(List<GearCatalogueApplyRequest> requests) =>
      requests.isEmpty
      ? Future.value()
      : _write(
          (service) async => service.apply(
            requests,
            catalogue: await _container.read(equipmentCatalogueProvider.future),
          ),
        );

  /// Remembers that [pair]'s record is not the item.
  Future<void> notSame(GearCataloguePair pair) =>
      _write((service) => service.notSame(pair));

  /// Turns down what [pair]'s record offers a linked item.
  Future<void> noThanks(GearCataloguePair pair) =>
      _write((service) => service.noThanks(pair));

  Future<T?> _write<T>(
    Future<T> Function(GearCatalogueApplyService service) write,
  ) async {
    if (state.isWriting) return null;
    state = state.copyWith(isWriting: true);
    try {
      final result = await write(
        _container.read(gearCatalogueApplyServiceProvider),
      );
      await _afterWrite();
      return result;
    } catch (error, stackTrace) {
      _log.error(
        'Could not write to gear from the catalogue review',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (mounted) state = state.copyWith(isWriting: false);
    }
  }

  /// Has the pairs found again and, while the list is on screen, waits for
  /// them, so rows the write dealt with are not sent a second time.
  Future<void> _afterWrite() async {
    gearCatalogueWritten(_container);
    if (!mounted) return;
    try {
      await _container.read(gearCataloguePairsProvider.future);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not find the gear catalogue pairs again after a write',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

final gearCatalogueReviewProvider =
    StateNotifierProvider.autoDispose<
      GearCatalogueReviewNotifier,
      GearCatalogueReviewState
    >((ref) => GearCatalogueReviewNotifier(ref));

const String kGearCatalogueNoticeSeenPrefsKey = 'gear_catalogue_notice_seen';

String gearCatalogueNoticeSeenPrefsKeyFor(String? diverId) => diverId == null
    ? kGearCatalogueNoticeSeenPrefsKey
    : '${kGearCatalogueNoticeSeenPrefsKey}_$diverId';

/// The pairs that were waiting when the diver last dismissed the notice on
/// the gear list, by [GearCataloguePair.key]. Device-local and per diver,
/// like the site catalogue's notice: what the diver answered about a pair
/// is stored with the item and synced, a dismissed notice is not.
class GearCatalogueNoticeNotifier extends StateNotifier<Set<String>> {
  GearCatalogueNoticeNotifier(this._prefs, this._diverId)
    : super(
        _prefs
                .getStringList(gearCatalogueNoticeSeenPrefsKeyFor(_diverId))
                ?.toSet() ??
            {},
      );

  static final _log = LoggerService.forClass(GearCatalogueNoticeNotifier);

  final SharedPreferences _prefs;
  final String? _diverId;

  /// Writes go one after another, so a later dismissal is never stored
  /// before an earlier one and then overwritten by it.
  Future<void> _writes = Future.value();

  /// Remembers [keys] as the pairs the diver has seen the notice for.
  void dismiss(Iterable<String> keys) {
    final next = keys.toSet();
    state = next;
    _writes = _writes.then((_) async {
      try {
        await _prefs.setStringList(
          gearCatalogueNoticeSeenPrefsKeyFor(_diverId),
          next.toList(),
        );
      } catch (error, stackTrace) {
        _log.warning(
          'Could not remember the dismissed gear catalogue notice; it will '
          'show again on the next launch',
          error: error,
          stackTrace: stackTrace,
        );
      }
    });
  }
}

final gearCatalogueNoticeSeenProvider =
    StateNotifierProvider<GearCatalogueNoticeNotifier, Set<String>>(
      (ref) => GearCatalogueNoticeNotifier(
        ref.watch(sharedPreferencesProvider),
        ref.watch(currentDiverIdProvider),
      ),
    );

/// How many items the notice on the gear list announces; 0 hides it. It
/// shows while at least one pair is new since the diver last dismissed it:
/// one that was not there, or one whose offer has grown.
final gearCatalogueNoticeCountProvider = Provider<int>((ref) {
  final pairs = ref.watch(gearCataloguePairsProvider).value ?? const [];
  if (pairs.isEmpty) return 0;
  final seen = ref.watch(gearCatalogueNoticeSeenProvider);
  return pairs.any((pair) => !seen.contains(pair.key)) ? pairs.length : 0;
});
