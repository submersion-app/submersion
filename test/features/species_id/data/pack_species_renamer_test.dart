import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/species_id/data/services/pack_species_renamer.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';

import '../presentation/species_id_fakes.dart';

/// A logbook's species; records each rename.
class _Species extends SpeciesRepository {
  _Species(List<Species> rows) : rows = [...rows];

  final List<Species> rows;
  final updated = <Species>[];

  /// A species whose rename fails, as a write the disk refuses.
  String? failOn;

  /// What a read by id finds instead of [rows]: an edit that landed
  /// after the list was read.
  final current = <String, Species>{};

  @override
  Future<List<Species>> getAllSpecies({List<String>? ids}) async => [...rows];

  /// As the repository's conditional rename: only while the row as it is
  /// now still holds [from] and [scientificName], and only its name.
  @override
  Future<bool> renameIfStill(
    String id, {
    required String from,
    required String scientificName,
    required String to,
  }) async {
    if (id == failOn) throw StateError('disk');
    final index = rows.indexWhere((s) => s.id == id);
    final now = current[id] ?? rows[index];
    if (now.commonName != from || now.scientificName != scientificName) {
      return false;
    }
    final renamed = now.copyWith(commonName: to);
    updated.add(renamed);
    rows[index] = renamed;
    current.remove(id);
    // As the repository does after each rename.
    SyncEventBus.notifyLocalChange();
    return true;
  }
}

Species _own(String id, String name, {String sci = 'Chromis multilineata'}) =>
    Species(
      id: id,
      commonName: name,
      scientificName: sci,
      category: SpeciesCategory.fish,
    );

const _names = PackNames({
  2: {'de': 'Brauner Chromis'},
});

/// Existing pack species still named in English (issue #5448).
void main() {
  Future<int> rename(
    _Species repo, {
    String language = 'de',
    PackNames names = _names,
    List<PackCandidate> candidates = const [parrotfish, chromis],
  }) => PackSpeciesRenamer(
    species: repo,
  ).rename(candidates: candidates, names: names, languageCode: language);

  test('a pack species still named in English takes the name', () async {
    final repo = _Species([_own('a', 'Brown Chromis')]);
    expect(await rename(repo), 1);
    expect(repo.rows.single.commonName, 'Brauner Chromis');
    expect(repo.rows.single.scientificName, 'Chromis multilineata');
  });

  test('the scientific name matches ignoring case and spaces', () async {
    final repo = _Species([
      _own('a', 'Brown Chromis', sci: ' chromis MULTILINEATA '),
    ]);
    expect(await rename(repo), 1);
  });

  test('a species the diver renamed keeps its name', () async {
    final repo = _Species([
      _own('a', 'My chromis'),
      _own('b', 'brown chromis'),
    ]);
    expect(await rename(repo), 0);
    expect(repo.updated, isEmpty);
  });

  test('of two with one scientific name only the unrenamed one '
      'changes', () async {
    final repo = _Species([
      _own('a', 'My chromis'),
      _own('b', 'Brown Chromis'),
    ]);
    expect(await rename(repo), 1);
    expect(repo.updated.single.id, 'b');
    expect(repo.rows.first.commonName, 'My chromis');
  });

  test('a built-in species is never renamed', () async {
    final repo = _Species([
      const Species(
        id: 'sp_x',
        commonName: 'Brown Chromis',
        scientificName: 'Chromis multilineata',
        category: SpeciesCategory.fish,
        isBuiltIn: true,
      ),
    ]);
    expect(await rename(repo), 0);
  });

  test('a catalogue candidate is never the source of a name', () async {
    final repo = _Species([
      _own('a', 'Queen Parrotfish', sci: 'Scarus vetula'),
    ]);
    const named = PackNames({
      1: {'de': 'Anders'},
    });
    expect(await rename(repo, names: named), 0);
  });

  test('nothing changes in a language without a name, or in '
      'English', () async {
    final repo = _Species([_own('a', 'Brown Chromis')]);
    expect(await rename(repo, language: 'fr'), 0);
    expect(await rename(repo, language: 'en'), 0);
    expect(repo.updated, isEmpty);
  });

  // Review of #5448: one sync notice for the pass, not one per species.
  group('sync notices', () {
    late List<void> notices;
    late StreamSubscription<void> listening;

    setUp(() {
      notices = [];
      listening = SyncEventBus.changes.listen(notices.add);
    });
    tearDown(() => listening.cancel());

    test('are one for the whole pass', () async {
      final repo = _Species([
        _own('a', 'Brown Chromis'),
        _own('b', 'Brown Chromis'),
      ]);
      expect(await rename(repo), 2);
      await pumpEventQueue();
      expect(notices, hasLength(1));
    });

    test('are sent when the pass fails after renaming some', () async {
      final repo = _Species([
        _own('a', 'Brown Chromis'),
        _own('b', 'Brown Chromis'),
      ])..failOn = 'b';
      await expectLater(rename(repo), throwsStateError);
      await pumpEventQueue();
      expect(repo.updated, hasLength(1));
      expect(notices, hasLength(1));
    });
  });

  test('a second run renames nothing', () async {
    final repo = _Species([_own('a', 'Brown Chromis')]);
    await rename(repo);
    expect(await rename(repo), 0);
    expect(repo.updated, hasLength(1));
  });

  // Review of #5448: a sync or the diver may change the row meanwhile.
  test('an edit made after the list was read is kept', () async {
    final repo = _Species([_own('a', 'Brown Chromis')]);
    repo.current['a'] = _own(
      'a',
      'Synced name',
    ).copyWith(description: 'from another device');
    expect(await rename(repo), 0);
    expect(repo.updated, isEmpty);
  });

  // Review of #5448: a row given another scientific name meanwhile is no
  // longer the candidate's species.
  test('a scientific name changed after the list was read is kept', () async {
    final repo = _Species([_own('a', 'Brown Chromis')]);
    repo.current['a'] = _own('a', 'Brown Chromis', sci: 'Chromis cyanea');
    expect(await rename(repo), 0);
    expect(repo.updated, isEmpty);
  });

  test('the rename keeps what the row holds now', () async {
    final repo = _Species([_own('a', 'Brown Chromis')]);
    repo.current['a'] = _own(
      'a',
      'Brown Chromis',
    ).copyWith(description: 'from another device');
    expect(await rename(repo), 1);
    expect(repo.updated.single.description, 'from another device');
    expect(repo.updated.single.commonName, 'Brauner Chromis');
  });

  test('a species without a scientific name is left', () async {
    final repo = _Species([
      const Species(
        id: 'a',
        commonName: 'Brown Chromis',
        category: SpeciesCategory.fish,
      ),
    ]);
    expect(await rename(repo), 0);
  });
}
