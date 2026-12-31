import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/presentation/editing/species_cover_sitting.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// Records cover writes instead of touching a database.
class _Covers extends SpeciesCoverRepository {
  final calls = <Object>[];

  @override
  Future<void> clearCover({
    required String diverId,
    required String speciesId,
  }) async => calls.add(('clear', diverId, speciesId));
}

/// Records what it was asked to write, and whether it queued an upload.
class _Adopter extends Fake implements SpeciesCoverAdopter {
  final calls = <Object>[];
  Object? failWith;

  @override
  MediaItem previewOf(AssetInfo asset) => testMediaItem(id: 'preview');

  @override
  Future<void> useTile({
    required String diverId,
    required String speciesId,
    required String mediaId,
    String? identificationId,
    bool queueUpload = true,
  }) async {
    if (failWith case final error?) throw error;
    calls.add(('tile', diverId, speciesId, mediaId, identificationId));
    if (queueUpload) calls.add(('queued', mediaId));
  }

  @override
  Future<String> adopt({
    required String diverId,
    required String speciesId,
    required AssetInfo asset,
    bool queueUpload = true,
  }) async {
    calls.add(('adopt', diverId, speciesId, asset.id));
    if (queueUpload) calls.add(('queued', 'new-${asset.id}'));
    return 'new-${asset.id}';
  }

  @override
  Future<void> queueIfNewlyEligible(String mediaId) async =>
      calls.add(('queued', mediaId));
}

AssetInfo _asset(String id) => AssetInfo(
  id: id,
  type: AssetType.image,
  createDateTime: DateTime(2020),
  width: 10,
  height: 10,
);

/// A species cover chosen on its page is held in the sitting until Save
/// (issue #5916).
void main() {
  late EditSession<Species> session;
  late _Covers covers;
  late _Adopter adopter;
  String? diver;

  setUp(() {
    diver = 'd1';
    session = EditSession(
      const Species(
        id: 'manta',
        commonName: 'Manta',
        category: SpeciesCategory.ray,
      ),
    );
    covers = _Covers();
    adopter = _Adopter();
  });
  tearDown(() => session.dispose());

  void hold(HeldSpeciesCover cover, {SpeciesCover? stored}) => holdSpeciesCover(
    session,
    cover,
    stored: stored,
    diverId: () => diver,
    adopter: adopter,
    covers: covers,
  );

  test('a chosen tile is held as a change of the header, unwritten', () {
    hold(const HeldTileCover(mediaId: 'p1', identificationId: 'i1'));

    expect(session.changedCardIds, {'header'});
    expect(
      heldSpeciesCover(session),
      const HeldTileCover(mediaId: 'p1', identificationId: 'i1'),
    );
    expect(adopter.calls, isEmpty);
    expect(covers.calls, isEmpty);
  });

  test('Save sets the tile without queueing, and names it for after the '
      'commit', () async {
    hold(const HeldTileCover(mediaId: 'p1'));

    await session.runHeldWrites();

    expect(adopter.calls, [('tile', 'd1', 'manta', 'p1', null)]);
    expect(speciesCoverWritten(session), 'p1');
  });

  test('the app choosing clears the cover at Save', () async {
    hold(
      const HeldAutomaticCover(),
      stored: const SpeciesCover(speciesId: 'manta', mediaId: 'p1'),
    );

    await session.runHeldWrites();

    expect(covers.calls, [('clear', 'd1', 'manta')]);
    expect(speciesCoverWritten(session), isNull);
  });

  test('a picture from outside is adopted at Save, queued after', () async {
    final asset = _asset('a1');
    hold(HeldOutsideCover(asset: asset, preview: adopter.previewOf(asset)));
    expect(adopter.calls, isEmpty);

    await session.runHeldWrites();

    expect(adopter.calls, [('adopt', 'd1', 'manta', 'a1')]);
    expect(speciesCoverWritten(session), 'new-a1');
  });

  test('the diver is read at Save, not when the cover was chosen', () async {
    hold(const HeldTileCover(mediaId: 'p1'));
    diver = 'd2';

    await session.runHeldWrites();

    expect(adopter.calls, [('tile', 'd2', 'manta', 'p1', null)]);
  });

  test('no diver at Save fails the save and writes nothing', () async {
    hold(const HeldTileCover(mediaId: 'p1'));
    diver = null;

    await expectLater(session.runHeldWrites(), throwsStateError);
    expect(adopter.calls, isEmpty);
  });

  test('a later choice replaces the held one', () async {
    hold(const HeldTileCover(mediaId: 'p1'));
    hold(const HeldTileCover(mediaId: 'p2'));

    await session.runHeldWrites();

    expect(adopter.calls, [('tile', 'd1', 'manta', 'p2', null)]);
  });

  test('choosing the stored cover again holds nothing', () {
    const stored = SpeciesCover(
      speciesId: 'manta',
      mediaId: 'p1',
      identificationId: 'i1',
    );
    hold(const HeldTileCover(mediaId: 'p2'), stored: stored);
    hold(
      const HeldTileCover(mediaId: 'p1', identificationId: 'i1'),
      stored: stored,
    );

    expect(heldSpeciesCover(session), isNull);
    expect(session.isDirty, isFalse);
  });

  test('the app choosing, with no cover stored, holds nothing', () {
    hold(const HeldTileCover(mediaId: 'p2'));
    hold(const HeldAutomaticCover());

    expect(heldSpeciesCover(session), isNull);
    expect(session.isDirty, isFalse);
  });

  test('a failed write fails the save', () async {
    adopter.failWith = StateError('no');
    hold(const HeldTileCover(mediaId: 'p1'));

    await expectLater(session.runHeldWrites(), throwsStateError);
    expect(speciesCoverWritten(session), isNull);
  });

  test('a disposed session holds nothing and reads nothing', () {
    final other = EditSession(
      const Species(id: 'x', commonName: 'X', category: SpeciesCategory.ray),
    )..dispose();
    holdSpeciesCover(
      other,
      const HeldTileCover(mediaId: 'p1'),
      diverId: () => 'd1',
      adopter: adopter,
      covers: covers,
    );
    expect(heldSpeciesCover(other), isNull);
    expect(speciesCoverWritten(other), isNull);
  });
}
