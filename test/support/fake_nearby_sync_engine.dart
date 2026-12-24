import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:submersion/core/services/nearby/nearby_hello.dart';
import 'package:submersion/core/services/nearby/nearby_sync_engine.dart';
import 'package:submersion/core/services/nearby/nearby_watermarks.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

/// A scripted library for nearby protocol tests: canned exports, recorded
/// applies, and watermarks that move to [marksAfterApply] once something
/// is applied.
class FakeNearbySyncEngine implements NearbySyncEngine {
  FakeNearbySyncEngine({
    required this.self,
    required this.marks,
    this.marksAfterApply,
    this.delta,
    this.fullContent,
    this.blobBytes = 0,
    this.maxDeltaBlobBytes = 16 * 1024 * 1024,
    required this.tempDir,
  });

  NearbyIdentity self;
  Map<String, String> marks;
  Map<String, String>? marksAfterApply;
  SyncPayload? delta;

  /// What [exportFull] writes; null throws.
  String? fullContent;
  int blobBytes;
  final Directory tempDir;

  @override
  final int maxDeltaBlobBytes;

  final exportDeltaCalls = <String>[];
  int exportFullCalls = 0;
  final appliedPayloads = <SyncPayload>[];

  /// The peer's build passed with each apply, payload or full copy.
  final appliedPeerSchemas = <int?>[];

  /// The content of each full copy applied, unpacked.
  final appliedFiles = <String>[];

  /// The files beside each full copy while it applied.
  final stagedAtApply = <List<String>>[];
  final recordedApplied = <({String peer, String? high, String? low})>[];
  final recordedAcks = <({String peer, String? ack})>[];
  final adoptedEpochs = <String>[];

  @override
  Future<NearbyIdentity> identity() async {
    // A real identity reads the database; a delay lets tests open the race
    // window between two sessions with the same peer.
    if (identityDelay > Duration.zero) {
      await Future<void>.delayed(identityDelay);
    }
    return self;
  }

  Duration identityDelay = Duration.zero;

  @override
  Future<NearbyWatermarks> watermarks() async => NearbyWatermarks(marks);

  @override
  Future<int> deltaBlobBytes(String watermark) async => blobBytes;

  /// The `holdUnplacedMedia` each export was asked for, in order.
  final holdRequests = <bool>[];

  /// How many times held media was released, and how many rows each
  /// release stamps again.
  int heldMediaReleases = 0;
  int heldMediaReleasedRows = 0;

  @override
  Future<int> releaseHeldMedia() async {
    heldMediaReleases++;
    return heldMediaReleasedRows;
  }

  @override
  Future<SyncPayload> exportDelta(
    String watermark, {
    bool holdUnplacedMedia = true,
  }) async {
    holdRequests.add(holdUnplacedMedia);
    exportDeltaCalls.add(watermark);
    return delta!;
  }

  /// What [exportDropped] answers for a peer last synced before [droppedAt].
  SyncPayload? dropped;
  DateTime? droppedAt;

  @override
  Future<SyncPayload?> exportDropped({required DateTime? since}) async {
    final at = droppedAt;
    return since == null || (at != null && at.isAfter(since)) ? dropped : null;
  }

  /// The rows any delta brings back here after they were deleted.
  Map<String, Set<String>> revived = {};

  /// Runs each time a delta is not applied for want of their children.
  void Function()? onChildrenMissing;

  /// What [exportChildrenOf] answers, and what it was asked for.
  SyncPayload? children;
  final childrenRequests = <Map<String, Set<String>>>[];

  /// What [childrenBlobBytes] answers.
  int childBytes = 0;

  @override
  Future<int> childrenBlobBytes(Map<String, Set<String>> parents) async =>
      childBytes;

  @override
  Future<T> atOneMoment<T>(Future<T> Function() read) => read();

  @override
  Future<SyncPayload> exportChildrenOf(
    Map<String, Set<String>> parents, {
    bool holdUnplacedMedia = true,
  }) async {
    holdRequests.add(holdUnplacedMedia);
    childrenRequests.add(parents);
    return children!;
  }

  /// How long [exportFull] takes, for tests of a slow first copy.
  Duration exportDelay = Duration.zero;

  @override
  Future<StreamedBase> exportFull({bool holdUnplacedMedia = true}) async {
    holdRequests.add(holdUnplacedMedia);
    exportFullCalls++;
    if (exportDelay > Duration.zero) await Future<void>.delayed(exportDelay);
    final file = File(
      p.join(
        tempDir.path,
        'fake-full-${DateTime.now().microsecondsSinceEpoch}.json.gz',
      ),
    );
    // Gzipped, as the real export streams it.
    await file.writeAsBytes(gzip.encode(utf8.encode(fullContent!)));
    return (
      path: file.path,
      byteLength: await file.length(),
      exportedAt: 0,
      toHlc: null,
      rowCount: 1,
    );
  }

  void _moveMarks() {
    final after = marksAfterApply;
    if (after != null) marks = after;
  }

  /// Thrown by every apply while set, as a locked or failing database
  /// would.
  Object? applyError;

  /// Rows every apply reports it could not merge, as a constraint error
  /// on some of them would.
  int recordsFailed = 0;

  @override
  Future<NearbyApplyResult> applyPayload(
    SyncPayload payload, {
    required String peerDeviceId,
    int? peerSchemaVersion,
    Map<String, Set<String>>? childrenOf,
  }) async {
    final error = applyError;
    if (error != null) throw error;
    if (childrenOf != null) {
      final missing = {
        for (final MapEntry(key: type, value: ids) in revived.entries)
          type: ids.difference(childrenOf[type] ?? const {}),
      }..removeWhere((_, ids) => ids.isEmpty);
      if (missing.isNotEmpty) {
        onChildrenMissing?.call();
        return (
          recordsApplied: 0,
          conflictsFound: 0,
          recordsFailed: 0,
          childrenMissingOf: missing,
        );
      }
    }
    appliedPayloads.add(payload);
    appliedPeerSchemas.add(peerSchemaVersion);
    _moveMarks();
    return _applied();
  }

  NearbyApplyResult _applied() => (
    recordsApplied: 1,
    conflictsFound: 0,
    recordsFailed: recordsFailed,
    childrenMissingOf: const {},
  );

  @override
  Future<NearbyApplyResult> applyBaseFile(
    String path, {
    required String peerDeviceId,
    int? peerSchemaVersion,
    void Function(double fraction)? onProgress,
  }) async {
    final error = applyError;
    if (error != null) throw error;
    appliedPeerSchemas.add(peerSchemaVersion);
    final file = File(path);
    stagedAtApply.add([
      for (final e in file.parent.listSync()) p.basename(e.path),
    ]);
    appliedFiles.add(utf8.decode(gzip.decode(await file.readAsBytes())));
    _moveMarks();
    return _applied();
  }

  @override
  Future<void> recordApplied({
    required String peerDeviceId,
    required String? appliedHlcHigh,
    required String? lowestAppliedHlc,
  }) async => recordedApplied.add((
    peer: peerDeviceId,
    high: appliedHlcHigh,
    low: lowestAppliedHlc,
  ));

  @override
  Future<void> recordPeerAck({
    required String peerDeviceId,
    required String? peerAppliedHlcHigh,
  }) async => recordedAcks.add((peer: peerDeviceId, ack: peerAppliedHlcHigh));

  /// What [lowestClockOf] answers, per writer.
  Map<String, String> lowestByWriter = {};

  @override
  Future<String?> lowestClockOf(String writer) async => lowestByWriter[writer];

  @override
  Future<void> adoptEpoch(String epochId) async {
    adoptedEpochs.add(epochId);
    self = self.copyWith(epochId: epochId);
  }
}

/// A delta payload whose rows are tags with the given clocks.
SyncPayload fakeTagsPayload(List<(String id, String hlc)> tags) {
  final data = SyncData.fromJson({
    'tags': [
      for (final (id, clock) in tags) {'id': id, 'hlc': clock},
    ],
  });
  return SyncPayload(
    version: syncFormatVersion,
    exportedAt: 0,
    deviceId: 'fake',
    checksum: SyncDataSerializer.checksumOf(data),
    data: data,
    deletions: const {},
  );
}

String fakeHlc(int ms, String node) =>
    '${ms.toString().padLeft(15, '0')}:000000:$node';

/// JSON-safe content that gzip cannot shrink much, so a test controls how
/// many parts a full copy needs.
String incompressibleJson(int approxBytes) {
  final random = Random(approxBytes);
  final bytes = List<int>.generate(
    (approxBytes * 3) ~/ 4,
    (_) => random.nextInt(256),
  );
  return jsonEncode({'blob': base64Encode(bytes)});
}
