import 'package:flutter/foundation.dart';

import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

/// What one completed resolution produced.
///
/// [storeFallbackUsed] is the fact no resolver can report on its own: it
/// belongs to the layer that tried the row's native source first, saw it
/// fail, and asked the media store to cover. It is what turns "the cloud
/// served this" into "the photo library lookup failed and the cloud served
/// this", which is the difference between a status readout and a diagnosis.
@immutable
class ServingObservation {
  const ServingObservation({
    required this.servedFrom,
    required this.servedTier,
    required this.failure,
    required this.storeFallbackUsed,
    required this.observedAt,
  });

  final ServedFrom? servedFrom;
  final ServedTier servedTier;

  /// Set when the resolution produced no bytes at all.
  final UnavailableKind? failure;

  /// Whether the row's own source failed and the media store was asked.
  /// Records that the fallback RAN, not that it succeeded.
  final bool storeFallbackUsed;

  final DateTime observedAt;

  /// Whether [other] says the same thing about where the bytes came from,
  /// whenever it was observed.
  bool sameAnswerAs(ServingObservation other) =>
      other.servedFrom == servedFrom &&
      other.servedTier == servedTier &&
      other.failure == failure &&
      other.storeFallbackUsed == storeFallbackUsed;
}

/// Remembers how each media item was most recently resolved, so the media
/// info panel can report what actually painted the pixels rather than
/// re-resolving and reporting what would happen if it tried again.
///
/// Deliberately NOT a StateNotifier or a Riverpod-managed state object.
/// Every visible tile writes here as it finishes resolving, and routing
/// that through provider state would rebuild the grid on every scroll.
/// Listeners are notified so an open info panel can refresh; when nothing
/// is listening, notification is free.
///
/// Every grid tile's provenance badge listens too, so a notification costs
/// one call per built tile. It goes out only when an item's answer changed:
/// a tile scrolled back into view resolves again to what it had, and
/// telling every badge about that on each re-entry was a share of the
/// library's scroll stutter (issue #5332).
class MediaServingRecorder extends ChangeNotifier {
  MediaServingRecorder({DateTime Function()? now, this.maxEntries = 2000})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// Bound on retained observations. A library scroll would otherwise grow
  /// this map without limit for the lifetime of the process.
  ///
  /// Above the roughly 800 tiles a desktop pane keeps built at the smallest
  /// thumbnail size, so a badge on screen does not lose its observation and
  /// fall back to a guess. An entry is a few small fields.
  final int maxEntries;

  /// Insertion-ordered, so the first key is the least recently recorded.
  /// A re-record removes and re-inserts to move the entry to the end.
  final Map<String, ServingObservation> _entries =
      <String, ServingObservation>{};

  @visibleForTesting
  int get entryCount => _entries.length;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// A thumbnail and an original are separate observations of the same row:
  /// a grid tile resolves the first while the viewer resolves the second,
  /// and they can legitimately come from different places.
  String _key(String mediaId, bool thumbnail) =>
      '$mediaId#${thumbnail ? 't' : 'o'}';

  void record(
    String mediaId, {
    required bool thumbnail,
    ServedFrom? servedFrom,
    ServedTier servedTier = ServedTier.original,
    UnavailableKind? failure,
    bool storeFallbackUsed = false,
  }) {
    // A resolution can outlive the container that owns this recorder: a
    // FutureProvider still in flight when a ProviderContainer is disposed
    // runs its continuation afterwards. notifyListeners asserts once the
    // notifier is disposed, so a late write is dropped rather than attempted.
    if (_disposed) return;
    final key = _key(mediaId, thumbnail);
    final previous = _entries.remove(key);
    final observation = ServingObservation(
      servedFrom: servedFrom,
      servedTier: servedTier,
      failure: failure,
      storeFallbackUsed: storeFallbackUsed,
      observedAt: _now(),
    );
    _entries[key] = observation;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    if (previous != null && previous.sameAnswerAs(observation)) return;
    notifyListeners();
  }

  ServingObservation? lastFor(String mediaId, {required bool thumbnail}) =>
      _entries[_key(mediaId, thumbnail)];
}
