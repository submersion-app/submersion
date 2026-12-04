import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// Serves the list from the real database and fails every favourite write.
///
/// [DiveRepository]'s only public constructor is a factory, so this delegates
/// rather than extends, forwarding the methods the notifier calls.
class _FavoriteFailsRepository implements DiveRepository {
  _FavoriteFailsRepository(this._inner);

  final DiveRepository _inner;

  /// Every favourite write fails while set.
  bool failAll = true;

  /// When set, the next favourite write waits for it before failing.
  Completer<void>? gate;

  @override
  Future<void> setFavorite(String diveId, bool isFavorite) async {
    final held = gate;
    if (held != null) {
      gate = null;
      await held.future;
      throw StateError('disk full');
    }
    if (failAll) throw StateError('disk full');
    return _inner.setFavorite(diveId, isFavorite);
  }

  @override
  Future<List<DiveSummary>> getDiveSummaries({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    DiveSummaryCursor? cursor,
    int? offset,
    int limit = 50,
    SortState<DiveSortField>? sort,
    Set<String> disabledSafetyRules = const {},
    bool loggedOnly = false,
  }) => _inner.getDiveSummaries(
    diverId: diverId,
    filter: filter,
    cursor: cursor,
    offset: offset,
    limit: limit,
    sort: sort,
    disabledSafetyRules: disabledSafetyRules,
  );

  @override
  Future<int> getDiveCount({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _inner.getDiveCount(diverId: diverId, filter: filter);

  @override
  Stream<void> watchDivesChanges() => _inner.watchDivesChanges();

  @override
  Stream<void> watchDiveListChanges() => _inner.watchDiveListChanges();

  @override
  Future<Map<String, List<DiveProfilePoint>>> getBatchProfileSummaries(
    List<String> diveIds, {
    int maxSamples = 120,
  }) => _inner.getBatchProfileSummaries(diveIds, maxSamples: maxSamples);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await setUpTestDatabase();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  late _FavoriteFailsRepository failing;

  Future<(ProviderContainer, Dive)> openList() async {
    final diver = await DiverRepository().createDiver(
      Diver(
        id: '',
        name: 'D',
        isDefault: true,
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      ),
    );
    await prefs.setString(currentDiverIdKey, diver.id);
    final repo = DiveRepository();
    final dive = await repo.createDive(
      Dive(id: '', diverId: diver.id, dateTime: DateTime(2024, 3, 1, 9)),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        diveRepositoryProvider.overrideWithValue(
          failing = _FavoriteFailsRepository(repo),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(paginatedDiveListProvider, (_, _) {});
    addTearDown(sub.close);
    while (container.read(paginatedDiveListProvider).isLoading) {
      await Future<void>.delayed(Duration.zero);
    }
    return (container, dive);
  }

  bool listedFavorite(ProviderContainer container, String id) => container
      .read(paginatedDiveListProvider)
      .value!
      .dives
      .singleWhere((d) => d.id == id)
      .isFavorite;

  // The heart flips the list row at once; a write that fails must put it
  // back, or the list shows a favourite the log does not hold (issue #5298).
  test('a favourite that fails to save puts the list row back', () async {
    final (container, dive) = await openList();

    await expectLater(
      container
          .read(paginatedDiveListProvider.notifier)
          .setFavorite(dive.id, true),
      throwsStateError,
    );

    expect(listedFavorite(container, dive.id), isFalse);
  });

  test('a failed write does not undo a later tap\'s flip', () async {
    final (container, dive) = await openList();
    final notifier = container.read(paginatedDiveListProvider.notifier);
    final gate = Completer<void>();
    failing
      ..failAll = false
      ..gate = gate;

    // Tap 1 is still writing when tap 2 lands and saves the same favourite.
    final first = notifier.setFavorite(dive.id, true);
    await notifier.setFavorite(dive.id, true);
    gate.complete();
    await expectLater(first, throwsStateError);

    expect(listedFavorite(container, dive.id), isTrue);
  });

  test('two failed taps leave the row as stored', () async {
    final (container, dive) = await openList();
    final notifier = container.read(paginatedDiveListProvider.notifier);
    final gate = Completer<void>();
    failing.gate = gate;

    // Tap 1 is still writing when tap 2 lands; both fail.
    final first = notifier.setFavorite(dive.id, true);
    await expectLater(notifier.setFavorite(dive.id, false), throwsStateError);
    gate.complete();
    await expectLater(first, throwsStateError);

    expect(listedFavorite(container, dive.id), isFalse);
  });
}
