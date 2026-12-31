import 'package:submersion/features/media/data/repositories/connector_link_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';

/// A connector asset matched to dives by its capture time.
typedef MatchedAsset = (ConnectorAsset, TimestampMatch);

/// Whether the scanned server still holds an asset of its account.
typedef ConnectorAssetCheck = Future<bool> Function(String remoteAssetId);

/// What [ConnectorRelinkFinder.split] made of a scan's matches.
typedef SplitMatches = ({
  /// Not on their dives yet.
  List<MatchedAsset> fresh,

  /// On their dives already, from another source or from a server that no
  /// longer has them.
  List<ConnectorRelink> relinks,

  /// How many are another copy of a photo that stays where it is: one a
  /// connector already holds, or one only the media store has whole
  /// ([storedWithoutThumb]).
  int copies,
});

/// Tells the assets of a connector scan that are new from those the diver
/// attached already, from the gallery, a file or the media store (issue
/// #6293). A scan knows its own rows by their asset id; those carry none.
///
/// A connector's row whose photo is gone from there is one of them: its
/// account was removed, or the library was uploaded anew, which gives every
/// photo another id.
class ConnectorRelinkFinder {
  ConnectorRelinkFinder({
    ConnectorLinkRepository? repository,
    Future<String?> Function(MediaItem item)? galleryNameOf,
  }) : _repository = repository ?? ConnectorLinkRepository(),
       _galleryNameOf = galleryNameOf;

  final ConnectorLinkRepository _repository;

  /// The file name the photo library has for a gallery row that kept none,
  /// as every row from an Apple gallery.
  final Future<String?> Function(MediaItem item)? _galleryNameOf;

  /// Splits what a scan of the account [accountId] [matched]. [stillThere]
  /// asks its server about a photo a row links to; a photo of another
  /// account is taken to be there as long as that account is in the library.
  ///
  /// [held] are photos a sitting adds to the dives and has not saved, and
  /// [unlinked] the ids of those it takes off: a photo the diver has just
  /// removed must not keep its replacement out.
  Future<SplitMatches> split(
    List<MatchedAsset> matched, {
    required String accountId,
    required ConnectorAssetCheck stillThere,
    Iterable<MediaItem> held = const [],
    Set<String> unlinked = const {},
  }) async {
    final stored = await _repository.attachedByDive({
      for (final (_, match) in matched) ..._divesOf(match),
    });
    final attached = <String, List<(MediaItem, Capture)>>{};
    void attach(String diveId, MediaItem item) {
      if (unlinked.contains(item.id)) return;
      (attached[diveId] ??= []).add((item, captureOf(item)));
    }

    for (final MapEntry(key: diveId, value: items) in stored.entries) {
      for (final item in items) {
        attach(diveId, item);
      }
    }
    for (final item in held) {
      if (item.diveId case final diveId?) attach(diveId, item);
    }

    late final accounts = _repository.accountIds();
    Future<bool> isGone(MediaItem item) async {
      final account = item.connectorAccountId;
      final asset = item.remoteAssetId;
      if (account == null || asset == null) return false;
      if (account == accountId) return !await stillThere(asset);
      return !(await accounts).contains(account);
    }

    final named = <String, Future<Capture>>{};
    final fresh = <MatchedAsset>[];
    final pairs = <_Pair>[];
    var copies = 0;
    for (final (asset, match) in matched) {
      final capture = _captureOfAsset(asset);
      final found = <String, _Pair>{};
      var isCopy = false;
      for (final diveId in _divesOf(match)) {
        for (final (item, itemCapture)
            in attached[diveId] ?? const <(MediaItem, Capture)>[]) {
          // Not only where the two could be one without it: the row may be
          // dated on another time zone's clock, or cropped, and then the
          // name alone says so.
          final likeness = matchCaptures(
            capture,
            capture.name != null &&
                    itemCapture.name == null &&
                    sameMoment(capture, itemCapture)
                ? await (named[item.id] ??= _withGalleryName(item, itemCapture))
                : itemCapture,
          );
          if (likeness == CaptureMatch.none) continue;
          final onConnector =
              item.sourceType == MediaSourceType.serviceConnector;
          if (!onConnector && !kRelinkableSources.contains(item.sourceType)) {
            continue;
          }
          if (storedWithoutThumb(item) ||
              (onConnector && !await isGone(item))) {
            // A connector's own row: the same photo from a partner, or
            // uploaded twice. Or one that stays in the media store. Neither
            // is up for review, so only a sure copy is left out.
            isCopy = isCopy || likeness == CaptureMatch.same;
          } else {
            found.putIfAbsent(
              item.id,
              () => (item: item, asset: asset, diveId: diveId, match: likeness),
            );
          }
        }
      }
      if (isCopy) {
        copies++;
      } else if (found.isEmpty) {
        fresh.add((asset, match));
      } else {
        pairs.addAll(found.values);
      }
    }
    return (fresh: fresh, relinks: _relinks(pairs), copies: copies);
  }

  Future<Capture> _withGalleryName(MediaItem item, Capture capture) async {
    if (item.sourceType != MediaSourceType.platformGallery) return capture;
    final name = await _galleryNameOf?.call(item);
    return name == null
        ? capture
        : captureOf(item.copyWith(originalFilename: name));
  }

  static List<ConnectorRelink> _relinks(List<_Pair> pairs) {
    final perItem = <String, int>{};
    final perAsset = <String, int>{};
    for (final pair in pairs) {
      perItem.update(pair.item.id, (n) => n + 1, ifAbsent: () => 1);
      perAsset.update(pair.asset.id, (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      for (final pair in pairs)
        ConnectorRelink(
          item: pair.item,
          asset: pair.asset,
          diveId: pair.diveId,
          match: pair.match,
          several: perItem[pair.item.id]! > 1 || perAsset[pair.asset.id]! > 1,
        ),
    ];
  }

  static Iterable<String> _divesOf(TimestampMatch match) =>
      switch (match.kind) {
        TimestampMatchKind.none => const [],
        TimestampMatchKind.confident => [match.diveId!],
        TimestampMatchKind.ambiguous => match.candidateDiveIds,
      };

  static Capture _captureOfAsset(ConnectorAsset asset) => Capture(
    isVideo: asset.isVideo,
    // Every matched asset has one: the match is by time.
    takenAt: asset.takenAt!,
    fileName: asset.fileName,
    width: asset.width,
    height: asset.height,
  );
}

typedef _Pair = ({
  MediaItem item,
  ConnectorAsset asset,
  String diveId,
  CaptureMatch match,
});
