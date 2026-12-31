import 'dart:async';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/suggestion_acceptor.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';

import '../data/fake_vision_engine.dart';

/// Records what the viewer asks of the service; touches nothing.
class RecordingIdentificationService extends MediaIdentificationService {
  RecordingIdentificationService()
    : super(
        engine: FakeEngine(),
        loadPack: () async => null,
        identifications: MediaIdentificationRepository(),
        embeddings: IdentificationEmbeddingRepository(),
        crops: IdentificationCropStore(supportPath: () async => '/none'),
        resolveImage: (_) async => null,
        taggedSpecies: (_) async => const [],
        enabled: () => true,
      );

  final requested = <String>[];

  /// What [progressOf] answers, and a stream a test ticks.
  double? progress;
  final activity = StreamController<void>.broadcast();

  @override
  double? progressOf(String mediaId) => progress;

  @override
  Stream<void> watchActivity() => activity.stream;
  final locations = <GeoPoint?>[];
  final cancelled = <String>[];
  final reconciled = <String>[];
  final rejected = <(String, List<String>)>[];

  /// Requests finish at once unless this is set: then each waits in the
  /// queue until it is dropped.
  var requestsWait = false;
  final _waiting = <String>{};

  /// How each request was asked: by hand, and fresh (issue #4825).
  final byHand = <bool>[];
  final fresh = <bool>[];

  /// The version each request named, if any (issue #6158).
  final resolvers = <VideoResolver?>[];

  @override
  Future<void> request(
    MediaItem item, {
    GeoPoint? location,
    bool byHand = false,
    bool fresh = false,
    VideoResolver? resolveVideo,
  }) async {
    requested.add(item.id);
    resolvers.add(resolveVideo);
    locations.add(location);
    this.byHand.add(byHand);
    this.fresh.add(fresh);
    if (requestsWait) _waiting.add(item.id);
  }

  /// Videos whose original this device cannot decode (issue #6158).
  final unreadable = <String>{};

  @override
  bool originalUnreadable(String mediaId) => unreadable.contains(mediaId);

  @override
  bool cancelPending(String mediaId) {
    cancelled.add(mediaId);
    return _waiting.remove(mediaId);
  }

  final claimed = <(String, String, String)>[];

  @override
  Future<void> claim(
    String mediaId,
    String identificationId,
    String speciesId,
  ) async => claimed.add((mediaId, identificationId, speciesId));

  @override
  Future<void> reconcile(String mediaId) async => reconciled.add(mediaId);

  /// Playhead reports, in order (issue #4709).
  final followed = <({String mediaId, int ms, bool seek})>[];

  @override
  void followPlayhead(String mediaId, int positionMs, {required bool seek}) =>
      followed.add((mediaId: mediaId, ms: positionMs, seek: seek));

  /// Videos whose playhead report was forgotten, in order.
  final forgotten = <String>[];

  @override
  void forgetPlayhead(String mediaId) => forgotten.add(mediaId);

  @override
  Future<void> reject(String mediaId, List<String> identificationIds) async =>
      rejected.add((mediaId, identificationIds));
}

/// Resolves every candidate to a species with the candidate's names.
class FakeAcceptor extends SuggestionAcceptor {
  FakeAcceptor() : super(species: SpeciesRepository());

  final resolved = <PackCandidate>[];

  /// How long a lookup takes; a real one reads the database.
  var delay = Duration.zero;

  @override
  Future<Species> resolve(PackCandidate candidate) async {
    resolved.add(candidate);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return Species(
      id: candidate.catalogId ?? 'own-${candidate.gbifKey}',
      commonName: candidate.commonName,
      scientificName: candidate.scientificName,
      category: candidate.category,
      isBuiltIn: candidate.catalogId != null,
    );
  }
}

const parrotfish = PackCandidate(
  gbifKey: 1,
  scientificName: 'Scarus vetula',
  commonName: 'Queen Parrotfish',
  category: SpeciesCategory.fish,
  catalogId: 'sp_queen_parrotfish',
);
const chromis = PackCandidate(
  gbifKey: 2,
  scientificName: 'Chromis multilineata',
  commonName: 'Brown Chromis',
  category: SpeciesCategory.fish,
);

SpeciesSuggestion suggestion(
  PackCandidate candidate, {
  double score = 0.92,
  int count = 1,
  String cropId = 'i1',
  List<String>? ids,
}) => SpeciesSuggestion(
  top: NamedCandidate(candidate: candidate, score: score),
  score: score,
  count: count,
  cropIdentificationId: cropId,
  identificationIds: ids ?? [cropId],
  alternatives: [
    NamedCandidate(candidate: candidate, score: score),
    const NamedCandidate(candidate: chromis, score: 0.05),
  ],
);

/// A repository whose every media item holds [rows], for the views that
/// read a photo's identifications once (issue #5024).
class FixedIdentifications extends MediaIdentificationRepository {
  FixedIdentifications(this.rows);

  final List<MediaIdentification> rows;

  @override
  Future<List<MediaIdentification>> forMedia(String mediaId) async => rows;

  @override
  Future<
    (
      Map<String, MediaIdentificationRun>,
      Map<String, List<MediaIdentification>>,
    )
  >
  forMediaIdsWithRuns(List<String> mediaIds, {bool withPaths = true}) async => (
    const <String, MediaIdentificationRun>{},
    {for (final id in mediaIds) id: rows},
  );
}
