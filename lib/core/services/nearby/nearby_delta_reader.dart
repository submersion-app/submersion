import 'package:submersion/core/services/nearby/nearby_export_planner.dart';
import 'package:submersion/core/services/nearby/nearby_sync_engine.dart';
import 'package:submersion/core/services/nearby/nearby_watermarks.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

/// What one sync direction is to send, with the payload when that is a
/// delta.
typedef NearbyExport = ({NearbyExportKind kind, SyncPayload? payload});

/// Reads the delta for a peer with the marks [theirs], last synced at
/// [lastSyncedAt], together with what it lost with the rows in [childrenOf]
/// (ids by type). A full copy is the answer when that is too much for one
/// payload.
///
/// The children go out whatever their clocks. One changed since the peer's
/// marks were read would move the mark past any other change made by then,
/// so both are read at one moment.
Future<NearbyExport> readNearbyDelta(
  NearbySyncEngine engine, {
  required NearbyWatermarks theirs,
  required DateTime? lastSyncedAt,
  Map<String, Set<String>> childrenOf = const {},
  bool holdUnplacedMedia = true,
}) {
  Future<NearbyExport> read() async {
    final mine = await engine.watermarks();
    final kind = NearbyExportPlanner.decide(mine: mine, peers: theirs);
    if (kind != NearbyExportKind.delta) return (kind: kind, payload: null);
    final from = NearbyExportPlanner.deltaWatermark(mine: mine, peers: theirs);
    final bytes =
        (from == null ? 0 : await engine.deltaBlobBytes(from)) +
        (childrenOf.isEmpty ? 0 : await engine.childrenBlobBytes(childrenOf));
    if (bytes > engine.maxDeltaBlobBytes) {
      return (kind: NearbyExportKind.full, payload: null);
    }
    var payload = from == null
        ? null
        : await NearbyExportPlanner.filterByWriter(
            await engine.exportDelta(
              from,
              holdUnplacedMedia: holdUnplacedMedia,
            ),
            theirs,
          );
    final dropped = await engine.exportDropped(since: lastSyncedAt);
    if (dropped != null) {
      payload = await NearbyExportPlanner.joined(payload, dropped);
    }
    if (childrenOf.isNotEmpty) {
      payload = await NearbyExportPlanner.joined(
        payload,
        await engine.exportChildrenOf(
          childrenOf,
          holdUnplacedMedia: holdUnplacedMedia,
        ),
      );
    }
    return payload == null || _isEmpty(payload)
        ? (kind: NearbyExportKind.nothing, payload: null)
        : (kind: kind, payload: payload);
  }

  return childrenOf.isEmpty ? read() : engine.atOneMoment(read);
}

bool _isEmpty(SyncPayload payload) {
  for (final value in payload.data.toJson().values) {
    if (value is List && value.isNotEmpty) return false;
  }
  for (final list in payload.deletions.values) {
    if (list.isNotEmpty) return false;
  }
  return true;
}
