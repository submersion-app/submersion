import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/catalogue_seen.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/catalogue_seen_catch_up_gate.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_apply_service.dart';
import 'package:submersion/features/equipment/data/catalogue/gear_catalogue_seen_catch_up.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_identity_provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_success_provider.dart';

/// Writes the review list's answers to the diver's gear (issue #5196).
// no-tick: a service; it holds no data.
final gearCatalogueApplyServiceProvider = Provider<GearCatalogueApplyService>(
  (ref) => GearCatalogueApplyService(
    repository: ref.watch(equipmentRepositoryProvider),
    components: ref.watch(equipmentComponentRepositoryProvider),
  ),
);

/// The diver's gear items the equipment catalogue can add to, each with
/// its record. The notice on the gear list and the review list both read
/// this one list; it is found again whenever the gear or the catalogue
/// changes. Gear the diver does not own (#3326) is left out: its specs are
/// not theirs to keep up to date.
final gearCataloguePairsProvider = FutureProvider<List<GearCataloguePair>>((
  ref,
) async {
  final items = await ref.watch(allEquipmentProvider.future);
  final catalogue = await ref.watch(equipmentCatalogueProvider.future);
  final own = [
    for (final item in items)
      if (!item.isRental) item,
  ];
  return findGearCataloguePairs(
    own,
    catalogue,
    firstStages: await _firstStagesBySet(ref, own),
  );
});

/// The first stages of each regulator set among [items], by the set's id
/// (issue #5807). Parts are read only for a diver with a regulator. One that
/// is not among [items], such as another profile's, is read on its own.
Future<Map<String, List<EquipmentItem>>> _firstStagesBySet(
  Ref ref,
  List<EquipmentItem> items,
) async {
  final regulators = [
    for (final item in items)
      if (item.type == EquipmentType.regulator) item,
  ];
  if (regulators.isEmpty) return const {};
  final repository = ref.watch(equipmentRepositoryProvider);
  final index = await ref.watch(equipmentComponentsIndexProvider.future);
  final known = {for (final item in items) item.id: item};
  final others = {
    for (final set in regulators)
      for (final part in index.byParent[set.id] ?? const <EquipmentComponent>[])
        if (!known.containsKey(part.componentEquipmentId))
          part.componentEquipmentId,
  };
  if (others.isNotEmpty) {
    for (final item in await repository.getEquipmentByIds(others.toList())) {
      known[item.id] = item;
    }
  }
  return {
    for (final set in regulators)
      set.id: firstStagesOf(set, [
        for (final part
            in index.byParent[set.id] ?? const <EquipmentComponent>[])
          part.copyWith(component: known[part.componentEquipmentId]),
      ]),
  };
}

/// The one-time catch-up of what the diver saw of their gear's records
/// (issue #5218), started once after launch: it seeds each link from the
/// catalogue when it is read, and with sync set up only once a pull has
/// completed in this session, and again after each later pull, so links
/// that arrive by sync are seeded too. The gate is returned for tests.
// no-tick: starts work; it holds no data.
final gearCatalogueSeenCatchUpProvider =
    Provider<CatalogueSeenCatchUpGate<EquipmentCatalogue>>((ref) {
      final catchUp = GearCatalogueSeenCatchUp(
        repository: ref.watch(equipmentRepositoryProvider),
      );
      final container = ref.container;
      final gate = CatalogueSeenCatchUpGate<EquipmentCatalogue>((
        catalogue,
      ) async {
        final written = await catchUp.run(catalogue);
        if (written > 0) gearCatalogueWritten(container);
        return written;
      });
      // The sync the device was on when the running sync started: its pull
      // is credited to that sync, not to one switched to meanwhile.
      String? identity;
      String? startedOn;
      ref
        ..listen<String?>(syncIdentityProvider, (_, next) {
          identity = next;
          gate.syncIdentity(next);
        }, fireImmediately: true)
        ..listen<SyncRuns>(syncRunsProvider, (before, now) {
          if (now.started > (before?.started ?? 0)) startedOn = identity;
          if (now.completed > (before?.completed ?? 0)) {
            gate.pullCompleted(startedOn);
          }
        }, fireImmediately: true)
        ..listen<AsyncValue<EquipmentCatalogue>>(equipmentCatalogueProvider, (
          _,
          next,
        ) {
          if (next.value case final catalogue?) gate.catalogueRead(catalogue);
        }, fireImmediately: true);
      return gate;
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

/// What the review list shows: the pairs, the ticked rows (by item id), and
/// whether a write is under way.
class GearCatalogueReviewState {
  const GearCatalogueReviewState({
    this.pairs = const [],
    this.ticked = const {},
    this.isWriting = false,
  });

  final List<GearCataloguePair> pairs;
  final Set<String> ticked;

  /// A write is under way and the pairs have not been found again since,
  /// so nothing more is sent until the list has caught up.
  final bool isWriting;

  /// The ticked rows Apply would write: a linked item's row whose only
  /// changes are updates that start unticked applies nothing from the list
  /// (issue #5218), so it is not counted.
  int get tickedCount => pairs
      .where(
        (pair) =>
            ticked.contains(pair.item.id) &&
            (pair.offer.addsLink || fieldsFor(pair).isNotEmpty),
      )
      .length;

  /// The fields applying [pair]'s row takes: the ones its offer ticks. A
  /// different choice is made in the row's review sheet, which applies it
  /// at once.
  Set<String> fieldsFor(GearCataloguePair pair) => {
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
    bool? isWriting,
  }) => GearCatalogueReviewState(
    pairs: pairs ?? this.pairs,
    ticked: ticked ?? this.ticked,
    isWriting: isWriting ?? this.isWriting,
  );
}

/// Holds the review list's ticks while the pairs are found again after
/// each change, as the site catalogue's review list does.
///
/// A Same model row is ticked when it first appears, and an Updated row
/// when one of its fields starts ticked (issue #5218); a Check these row is
/// not. After that the tick is the diver's: finding the pairs again never
/// re-ticks a row they un-ticked, and drops what belonged to pairs that
/// have gone. A row that now corrects a spelling the diver has not seen it
/// correct is un-ticked (issue #5770): a tick never agrees to that unseen.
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

  /// The pairs already seeded, as item id, record id and the new value of
  /// each update: a tick is about the record and the updates the diver
  /// saw, so an update that now offers another value seeds the row afresh
  /// (issue #5218).
  Set<String> _seeded = const {};

  static String _seedKey(GearCataloguePair pair) {
    final updates = catalogueUpdatesKey({
      for (final row in pair.offer.updates) row.fieldName: row.recordValue,
    });
    return '${pair.item.id}|${pair.record.id}|$updates';
  }

  /// The spellings each listed item's row corrects, by item id, when it
  /// corrects any.
  Map<String, String> _corrections = const {};

  static Map<String, String> _correctionsOf(List<GearCataloguePair> pairs) => {
    for (final pair in pairs)
      if ([
            for (final row in pair.offer.rows)
              if (row.isCorrection) '${row.fieldName}=${row.itemValue}',
          ]
          case final fields when fields.isNotEmpty)
        pair.item.id: fields.join('|'),
  };

  void _take(AsyncValue<List<GearCataloguePair>> next) {
    final pairs = next.value;
    if (pairs == null || !mounted) return;
    final seededBefore = _seeded;
    _seeded = {for (final pair in pairs) _seedKey(pair)};
    final correctedBefore = _corrections;
    _corrections = _correctionsOf(pairs);
    bool correctsAnew(String id) =>
        _corrections[id] != null && _corrections[id] != correctedBefore[id];
    // A tick is about the record the diver saw the item paired with, and
    // the spelling they saw it correct.
    final present = {
      for (final pair in pairs)
        if (seededBefore.contains(_seedKey(pair)) &&
            !correctsAnew(pair.item.id))
          pair.item.id,
    };
    state = state.copyWith(
      pairs: pairs,
      ticked: {
        ...state.ticked.intersection(present),
        for (final pair in pairs)
          if (_startsTicked(pair) && !seededBefore.contains(_seedKey(pair)))
            pair.item.id,
      },
    );
  }

  static bool _startsTicked(GearCataloguePair pair) => switch (pair.kind) {
    GearPairKind.sameModel => true,
    GearPairKind.updated => pair.offer.tickedByDefault > 0,
    GearPairKind.checkThese => false,
  };

  void toggle(String itemId) {
    state = state.copyWith(
      ticked: state.ticked.contains(itemId)
          ? state.ticked.difference({itemId})
          : {...state.ticked, itemId},
    );
  }

  /// Ticks every row of [kind], or unticks them all when they already are.
  void toggleSection(GearPairKind kind) {
    final ids = {for (final pair in state.of(kind)) pair.item.id};
    final all = ids.every(state.ticked.contains);
    state = state.copyWith(
      ticked: all ? state.ticked.difference(ids) : {...state.ticked, ...ids},
    );
  }

  /// Applies every ticked row; returns how many items were written. Null
  /// when there is nothing to do: nothing ticked, or a write is running.
  ///
  /// A row applies only the fields that start ticked; an update that starts
  /// unticked is neither taken nor kept, and stays offered until the diver
  /// answers it in the row's sheet (issue #5218). A linked item's row with
  /// no such field has nothing to apply and is left as it is.
  Future<int?> applyTicked() => _apply(settleUnticked: false, [
    for (final pair in state.pairs)
      if (state.ticked.contains(pair.item.id))
        if (state.fieldsFor(pair) case final fields
            when fields.isNotEmpty || pair.offer.addsLink)
          (pair: pair, ticked: fields),
  ]);

  /// Applies one pair now, with [fields], as chosen in its sheet: a field
  /// left unticked there is the diver's to keep.
  Future<int?> applyOne(GearCataloguePair pair, Set<String> fields) =>
      _apply([(pair: pair, ticked: fields)]);

  Future<int?> _apply(
    List<GearCatalogueApplyRequest> requests, {
    bool settleUnticked = true,
  }) => requests.isEmpty
      ? Future.value()
      : _write(
          (service, diverId) async => service.apply(
            requests,
            catalogue: await _container.read(equipmentCatalogueProvider.future),
            diverId: diverId,
            settleUnticked: settleUnticked,
          ),
        );

  /// Remembers that [pair]'s record is not the item.
  Future<void> notSame(GearCataloguePair pair) =>
      _write((service, diverId) => service.notSame(pair, diverId: diverId));

  /// Turns down what [pair]'s record offers a linked item.
  Future<void> noThanks(GearCataloguePair pair) =>
      _write((service, diverId) => service.noThanks(pair, diverId: diverId));

  Future<T?> _write<T>(
    Future<T> Function(GearCatalogueApplyService service, String? diverId)
    write,
  ) async {
    if (state.isWriting) return null;
    state = state.copyWith(isWriting: true);
    try {
      // The diver the list was built for: an item unshared since is not
      // written.
      final diverId = await _container.read(
        validatedCurrentDiverIdProvider.future,
      );
      final result = await write(
        _container.read(gearCatalogueApplyServiceProvider),
        diverId,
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

final gearCatalogueReviewNotifierProvider =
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

/// Keyed by the diver whose gear the pairs come from: the validated diver,
/// which is the default diver while none is chosen, so a dismissal stays
/// with that diver once they are chosen by name.
final gearCatalogueNoticeSeenNotifierProvider =
    StateNotifierProvider<GearCatalogueNoticeNotifier, Set<String>>(
      (ref) => GearCatalogueNoticeNotifier(
        ref.watch(sharedPreferencesProvider),
        ref.watch(validatedCurrentDiverIdProvider).value,
      ),
    );

/// Whether the notice on the gear list shows: the number of waiting pairs,
/// or 0 to hide it (the notice itself shows no number). It shows while at
/// least one pair is new since the diver last dismissed it: one that was
/// not there, or one whose offer has grown.
final gearCatalogueNoticeCountProvider = Provider<int>((ref) {
  final pairs = ref.watch(gearCataloguePairsProvider).value ?? const [];
  if (pairs.isEmpty) return 0;
  final seen = ref.watch(gearCatalogueNoticeSeenNotifierProvider);
  return pairs.any((pair) => !seen.contains(pair.key)) ? pairs.length : 0;
});
