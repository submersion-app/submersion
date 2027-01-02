import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/cancellable_transfer.dart';
import 'package:submersion/features/media/data/services/motion_photo.dart';
import 'package:submersion/features/media/data/services/send_within.dart';

/// Downloads network videos into a directory so the player can open them as
/// files.
///
/// A video player opens a URL without the headers a source may need (a
/// shared album's session cookie is one), so a video from such a source is
/// fetched here with them and played from disk. A file already here is
/// reused; one download per URL runs at a time; the directory is kept under
/// [maxBytes] by deleting the least recently used files, never the one
/// about to play.
class NetworkVideoCache {
  NetworkVideoCache({
    required http.Client client,
    required Future<Directory> Function() directory,
    required Future<Map<String, String>?> Function(Uri uri) headersFor,
    this.maxBytes = 2 * 1024 * 1024 * 1024,
    this.stallTimeout = const Duration(seconds: 60),
    @visibleForTesting
    Future<bool> Function(File photo, File clip) cutMotionClip =
        extractMotionVideoFile,
  }) : _cutClip = cutMotionClip,
       _client = client,
       _directory = directory,
       _headersFor = headersFor;

  final http.Client _client;

  /// Writes the clip of the motion photo in its first file to its second;
  /// [extractMotionVideoFile] outside tests.
  final Future<bool> Function(File photo, File clip) _cutClip;
  final Future<Directory> Function() _directory;
  final Future<Map<String, String>?> Function(Uri uri) _headersFor;

  /// Upper bound of the directory's size after a download, apart from the
  /// file just fetched: it is about to play, so it stays even when it alone
  /// is larger, and goes on the next download like any other file.
  /// Refusing it instead would leave a long video unplayable.
  final int maxBytes;

  /// How long a request may wait for its answer, or a download for its next
  /// bytes, before it counts as failed. A server that stops sending would
  /// otherwise hold the viewer's loading state forever, and every later
  /// open of the same video would join that stuck download.
  final Duration stallTimeout;

  Future<http.StreamedResponse> _send(http.Request request) =>
      sendWithin(_client, request, stallTimeout);

  /// [response]'s body, failing once no bytes arrive for [stallTimeout].
  Stream<List<int>> _body(http.StreamedResponse response) =>
      response.stream.timeout(stallTimeout);

  final _log = LoggerService.forClass(NetworkVideoCache);
  final Map<String, Future<String?>> _downloads = {};

  /// The video downloads under way, by key.
  final _transfers = <String, CancellableTransfer>{};
  final _changes = StreamController<void>.broadcast();

  /// How many readers hold each video, by its file's name ([hold]).
  final _holds = <String, int>{};

  /// Fires when a video's download starts, reaches another whole percent, or
  /// ends.
  Stream<void> get changes => _changes.stream;

  /// How far the download of the video at [url] has got, 0 to 1. Null when
  /// none is under way, or the server did not say how long it is.
  double? progressOf(Uri url) => _transfers[_keyOf(url)]?.progress;

  /// Whether the video at [url] is being downloaded now.
  bool isDownloading(Uri url) => _transfers.containsKey(_keyOf(url));

  /// Completes once no download of the video at [url] is under way, however
  /// it ended. Starts none, unlike [fileFor].
  Future<void> finished(Uri url) async => await _downloads[_keyOf(url)];

  /// Ends the download of the video at [url] at once, if one is under way:
  /// everyone waiting on it gets null, and its partial file goes.
  void cancel(Uri url) => _transfers[_keyOf(url)]?.cancel();

  /// Keeps the video at [url] here until the answer is called, for a reader
  /// that comes back to its file: the cleanup passes it over.
  void Function() hold(Uri url) {
    final name = fileNameOf(url);
    _holds.update(name, (n) => n + 1, ifAbsent: () => 1);
    var held = true;
    return () {
      if (!held) return;
      held = false;
      final left = _holds[name]! - 1;
      if (left > 0) {
        _holds[name] = left;
      } else {
        _holds.remove(name);
      }
    };
  }

  /// Where [fileFor] keeps the video at [url], whether or not it is there:
  /// downloads nothing. A Find species run that downloads only to look
  /// notes it first and removes the file once done (issue #5127).
  Future<File> cachedFileOf(Uri url) async =>
      File(p.join((await _directory()).path, fileNameOf(url)));

  /// The file holding the video at [url] when it is here; null otherwise,
  /// one that could not be looked for included, and nothing is downloaded.
  Future<String?> pathIfHere(Uri url) async {
    try {
      final file = await cachedFileOf(url);
      return await file.exists() && await file.length() > 0 ? file.path : null;
    } on Object catch (e) {
      // Cleaned up between the two checks, or the cache is out of reach.
      _log.debug('Could not look for a cached video', error: e);
      return null;
    }
  }

  /// The name the video at [url] is kept under, so a path can be told for
  /// one version of a video or another.
  static String fileNameOf(Uri url) => '${_keyOf(url)}.mp4';

  static String _keyOf(Uri url) =>
      sha1.convert(utf8.encode(url.toString())).toString();

  /// A local file holding the video at [url], downloading it when it is not
  /// here yet; null when it could not be fetched (logged, never thrown: the
  /// viewer shows its own "not found" then).
  Future<String?> fileFor(Uri url) {
    final key = _keyOf(url);
    final running = _downloads[key];
    if (running != null && (_transfers[key]?.cancelled ?? false)) {
      // Cancelled and still tidying up: its partial file has to be gone
      // before a new download writes one under the same name.
      return running.then((_) => fileFor(url));
    }
    // The callback must return nothing: whenComplete waits for a Future it
    // returns, and Map.remove would return this very future, which then
    // waits on itself forever.
    return _downloads[key] ??=
        _guarded(() => _fetch(url, key), 'Video download', url).whenComplete(
          () {
            _downloads.remove(key);
          },
        );
  }

  /// [body], with any failure (the cache directory unavailable, a file the
  /// OS refuses) logged and answered as null, as [fileFor] and
  /// [motionClipFor] promise: their callers resolve media and must fall
  /// through to "not found", not fail.
  Future<String?> _guarded(
    Future<String?> Function() body,
    String what,
    Uri url,
  ) async {
    try {
      return await body();
    } catch (e, st) {
      _log.warning(
        '$what failed for ${url.scheme}://${url.host}: $e',
        stackTrace: st,
      );
      return null;
    }
  }

  /// Whether the photo at [url] is a motion photo, from its first
  /// [kMotionPhotoProbeBytes] (a Range request; a server that ignores Range
  /// is read only that far). Null when it could not be read. Remembered per
  /// URL for the session: a viewer pages back and forth.
  Future<bool?> isMotionPhoto(Uri url) {
    final key = url.toString();
    final known = _motionProbes[key];
    if (known != null) return known;
    final probe = _probeMotion(url);
    _motionProbes[key] = probe;
    // A failed read is asked again next time.
    unawaited(
      probe.then((v) {
        if (v == null) _motionProbes.remove(key);
      }),
    );
    return probe;
  }

  final Map<String, Future<bool?>> _motionProbes = {};

  Future<bool?> _probeMotion(Uri url) async {
    try {
      final headers = await _headersFor(url) ?? const <String, String>{};
      final response = await _send(
        http.Request('GET', url)
          ..headers.addAll(headers)
          ..headers['Range'] = 'bytes=0-${kMotionPhotoProbeBytes - 1}',
      );
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          type.contains('json') ||
          type.contains('html')) {
        await _body(response).drain<void>();
        return null;
      }
      final head = BytesBuilder(copy: false);
      await for (final chunk in _body(response)) {
        head.add(chunk);
        if (head.length >= kMotionPhotoProbeBytes) break;
      }
      return looksLikeMotionPhoto(head.takeBytes());
    } catch (e) {
      _log.warning(
        'Motion photo probe failed for ${url.scheme}://${url.host}: $e',
      );
      return null;
    }
  }

  /// A local MP4 file with the video appended to the motion photo at
  /// [url]: the photo is downloaded once, the clip cut out and kept beside
  /// the downloaded videos. Null when there is none or it could not be read.
  Future<String?> motionClipFor(Uri url) {
    final key = 'motion-${sha1.convert(utf8.encode(url.toString()))}';
    return _downloads[key] ??=
        _guarded(
          () => _cutMotionClip(url, key),
          'Motion photo download',
          url,
        ).whenComplete(() {
          _downloads.remove(key);
        });
  }

  Future<String?> _cutMotionClip(Uri url, String key) async {
    final dir = await _directory();
    final target = File(p.join(dir.path, '$key.mp4'));
    if (await target.exists() && await target.length() > 0) {
      return target.path;
    }
    final part = File('${target.path}.part');
    // The photo itself, streamed to disk: a motion photo can carry a long
    // clip, and holding the whole file in memory to cut it out could run a
    // phone out of memory.
    final source = File('${target.path}.photo.part');
    try {
      final headers = await _headersFor(url) ?? const <String, String>{};
      final response = await _send(
        http.Request('GET', url)..headers.addAll(headers),
      );
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          type.contains('json') ||
          type.contains('html')) {
        await _body(response).drain<void>();
        _log.warning(
          'Motion photo download refused for ${url.scheme}://${url.host}: '
          'HTTP ${response.statusCode}, $type',
        );
        return null;
      }
      await dir.create(recursive: true);
      await _clearLeftovers(dir);
      final sink = source.openWrite();
      try {
        await _body(response).pipe(sink);
      } finally {
        await sink.close();
      }
      // Cut beside its name and moved in, like a downloaded video: a write
      // cut short must not leave a truncated clip that the check above
      // would serve from then on.
      if (!await _cutClip(source, part)) {
        _log.info(
          'No motion video in the photo from ${url.scheme}://${url.host}',
        );
        return null;
      }
      await part.rename(target.path);
      await _evict(dir, keep: target.path);
      return target.path;
    } catch (e, st) {
      _log.warning(
        'Motion photo download failed for ${url.scheme}://${url.host}: $e',
        stackTrace: st,
      );
      return null;
    } finally {
      for (final leftover in [source, part]) {
        try {
          if (await leftover.exists()) await leftover.delete();
        } catch (_) {}
      }
    }
  }

  Future<String?> _fetch(Uri url, String key) async {
    final dir = await _directory();
    final target = File(p.join(dir.path, '$key.mp4'));
    if (await target.exists() && await target.length() > 0) {
      // Touched so eviction keeps what is watched. A file the player still
      // holds may refuse it; the video plays all the same.
      try {
        await target.setLastModified(DateTime.now());
      } catch (_) {}
      _log.debug('Video served from cache: $key');
      return target.path;
    }
    _log.info(
      'Downloading video from ${url.scheme}://${url.host} into the cache: $key',
    );
    await dir.create(recursive: true);
    final part = File('${target.path}.part');
    final transfer = _transfers[key] = CancellableTransfer(onProgress: _tell);
    _tell();
    try {
      await transfer.race(_clearLeftovers(dir));
      final headers =
          await transfer.race(_headersFor(url)) ?? const <String, String>{};
      final response = await transfer.race(
        _send(http.Request('GET', url)..headers.addAll(headers)).then((r) {
          // Answered after a cancel: nobody reads it, so the connection is
          // let go here.
          if (transfer.cancelled) letGoUnread(r);
          return r;
        }),
      );
      final type = response.headers['content-type'] ?? '';
      // A source that answers an error as a page or JSON (a share's lost
      // session, a refused password) is not a video, whatever its status.
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          type.contains('json') ||
          type.contains('html')) {
        // Not read to its end: that could take as long as the server likes,
        // with nobody able to cancel it.
        letGoUnread(response);
        _log.warning(
          'Video download refused for ${url.scheme}://${url.host}: '
          'HTTP ${response.statusCode}, $type',
        );
        return null;
      }
      final sink = part.openWrite();
      try {
        await sink.addStream(
          transfer.follow(_body(response), length: response.contentLength),
        );
      } finally {
        await sink.close();
      }
      await part.rename(target.path);
      await _evict(dir, keep: target.path);
      return target.path;
    } catch (e, st) {
      if (e is TransferCancelled) {
        _log.info(
          'Video download from ${url.scheme}://${url.host} cancelled: $key',
        );
      } else {
        _log.warning(
          'Video download failed for ${url.scheme}://${url.host}: $e',
          stackTrace: st,
        );
      }
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      return null;
    } finally {
      _transfers.remove(key);
      _tell();
    }
  }

  void _tell() => _changes.add(null);

  /// How long after its last write a partial file is taken for one an
  /// earlier run left behind.
  static const _leftoverAge = Duration(days: 1);

  /// Deletes the partial files of downloads cut off by the app closing,
  /// which can be several GB each. One a download here is writing stays, and
  /// so does one written to lately: another copy of the app may have it.
  /// Never throws.
  Future<void> _clearLeftovers(Directory dir) async {
    try {
      final before = DateTime.now().subtract(_leftoverAge);
      for (final e in await dir.list().toList()) {
        if (e is! File || !e.path.endsWith('.part')) continue;
        if (_downloads.containsKey(p.basename(e.path).split('.').first)) {
          continue;
        }
        try {
          if ((await e.stat()).modified.isBefore(before)) await e.delete();
        } on FileSystemException catch (e) {
          _log.debug('Video cache kept a partial file: ${e.message}');
        }
      }
    } on Object catch (e) {
      _log.warning('Clearing partial videos failed: $e');
    }
  }

  /// The cleanup running now; the next one waits for it.
  Future<void> _evicting = Future<void>.value();

  /// Deletes the least recently used files until the directory fits
  /// [maxBytes], never [keep] (the file about to play) nor one held. One
  /// cleanup at a time: two downloads finishing together would otherwise
  /// each count from the same listing, and the second, finding files already
  /// gone, would delete far more than needed.
  Future<void> _evict(Directory dir, {required String keep}) =>
      _evicting = _evicting.then((_) => _evictNow(dir, keep: keep));

  Future<void> _evictNow(Directory dir, {required String keep}) async {
    try {
      final files = [
        for (final e in await dir.list().toList())
          if (e is File && !e.path.endsWith('.part')) e,
      ];
      final stats = {for (final f in files) f: await f.stat()};
      var total = stats.values.fold<int>(0, (sum, s) => sum + s.size);
      final oldestFirst = [...files]
        ..sort((a, b) => stats[a]!.modified.compareTo(stats[b]!.modified));
      for (final f in oldestFirst) {
        if (total <= maxBytes) break;
        if (f.path == keep || _holds.containsKey(p.basename(f.path))) continue;
        // A file still open (a player on Windows) refuses; the next one
        // may not, so one refusal does not end the cleanup.
        try {
          await f.delete();
          total -= stats[f]!.size;
        } on FileSystemException catch (e) {
          _log.debug('Video cache kept a file in use: ${e.message}');
        }
      }
      if (total > maxBytes) {
        _log.warning(
          'Video cache still holds $total bytes, over its $maxBytes: '
          'files in use or the one about to play',
        );
      }
    } catch (e) {
      _log.warning('Video cache cleanup failed: $e');
    }
  }
}
