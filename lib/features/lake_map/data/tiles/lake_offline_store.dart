import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Why a lake could not be downloaded for offline use.
enum LakeDownloadFailure {
  network,
  httpStatus,
  checksumMismatch,
  storage,
  cancelled,
}

class LakeDownloadException implements Exception {
  const LakeDownloadException(this.reason, [this.detail]);

  final LakeDownloadFailure reason;
  final String? detail;

  @override
  String toString() =>
      'LakeDownloadException(${reason.name}${detail == null ? '' : ': $detail'})';
}

/// Whole lake archives on this device, for lakes the diver wants offline.
///
/// A download goes to `<waterId>-<revision>.pmtiles.part` and resumes from
/// what is there with a range request; only a file whose size and SHA-256
/// match the manifest is renamed to its final name, and other revisions of
/// the same lake are removed then. Redirects are followed by hand so the
/// Range header survives them (GitHub sends every asset through one).
class LakeOfflineStore {
  LakeOfflineStore(
    this.root, {
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client();

  final Directory root;
  final Duration timeout;
  final http.Client _client;

  File _file(LakeWater water) => File(
    p.join(
      root.path,
      '${water.id}-${water.asset.sha256.substring(0, 12)}.pmtiles',
    ),
  );

  /// The verified offline copy of [water]'s current revision, or null.
  Future<File?> fileFor(LakeWater water) async {
    final file = _file(water);
    if (await file.exists() && await file.length() == water.asset.size) {
      return file;
    }
    return null;
  }

  /// Bytes used by every offline lake, finished or partial.
  Future<int> sizeBytes() async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final e in root.list()) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  /// Downloads [water] and returns the verified file. [onProgress] gets the
  /// bytes on disk; [cancelled] is polled between chunks. A second call for
  /// the same lake while one runs joins it instead of writing the same
  /// partial file twice: every joined caller gets its own progress, a caller
  /// that cancels leaves alone, and the download stops only when every
  /// joined caller has cancelled. A caller that joins while the last others
  /// cancel gets a fresh run (resuming from the partial file), not their
  /// cancellation. A call made while the lake is being removed starts once
  /// the removal is done, rather than joining the download it stops.
  Future<File> download(
    LakeWater water, {
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) {
    final removal = _removals[water.id];
    if (removal != null) {
      return removal.then(
        (_) => download(water, onProgress: onProgress, cancelled: cancelled),
      );
    }
    final key = _file(water).path;
    final seat = _Seat(onProgress, cancelled);
    final running = _inFlight[key];
    if (running != null) {
      running.seats.add(seat);
      return seat.result.future;
    }
    final job = _Job()..seats.add(seat);
    _inFlight[key] = job;
    _run(key, water, job);
    return seat.result.future;
  }

  final Map<String, _Job> _inFlight = {};

  /// Removals running, by water id.
  final Map<String, Future<void>> _removals = {};

  void _run(String key, LakeWater water, _Job job) {
    final seats = job.seats;
    _download(
      water,
      (received, total) {
        for (final s in List.of(seats)) {
          s.onProgress?.call(received, total);
        }
      },
      () {
        if (job.removed) return true;
        for (final s in List.of(seats)) {
          if (s.cancelled?.call() ?? false) {
            seats.remove(s);
            s.result.completeError(
              const LakeDownloadException(LakeDownloadFailure.cancelled),
            );
          }
        }
        return seats.isEmpty;
      },
    ).then(
      (file) {
        _inFlight.remove(key);
        for (final s in seats) {
          // Removed after its last chunk (removal is seen between chunks):
          // the file is about to go, so it is not handed out.
          if (job.removed) {
            s.result.completeError(
              const LakeDownloadException(LakeDownloadFailure.cancelled),
            );
          } else {
            s.result.complete(file);
          }
        }
        job.finished.complete();
      },
      onError: (Object e, StackTrace st) {
        final cancelled =
            e is LakeDownloadException &&
            e.reason == LakeDownloadFailure.cancelled;
        if (cancelled && !job.removed && seats.isNotEmpty) {
          // Joined after the abort was decided: run again for them.
          _run(key, water, job);
          return;
        }
        _inFlight.remove(key);
        for (final s in seats) {
          s.result.completeError(e, st);
        }
        job.finished.complete();
      },
    );
  }

  Future<File> _download(
    LakeWater water,
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  ) async {
    final done = await fileFor(water);
    if (done != null) return done;
    final target = _file(water);
    final part = File('${target.path}.part');
    try {
      await root.create(recursive: true);
      var have = await part.exists() ? await part.length() : 0;
      if (have > water.asset.size) {
        await part.delete();
        have = 0;
      }
      if (have < water.asset.size) {
        await _fetch(water, part, have, onProgress, cancelled);
      }
      final got = await part.length();
      if (got < water.asset.size) {
        // The answer ended early without an error (a connection closed
        // cleanly): keep what arrived, so the next try resumes from there.
        throw LakeDownloadException(
          LakeDownloadFailure.network,
          'ended at $got of ${water.asset.size} bytes',
        );
      }
      final ok =
          got == water.asset.size &&
          (await sha256.bind(part.openRead()).first).toString() ==
              water.asset.sha256;
      if (!ok) {
        await part.delete();
        throw const LakeDownloadException(LakeDownloadFailure.checksumMismatch);
      }
      await part.rename(target.path);
    } on FileSystemException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    }
    await _removeOtherRevisions(water, keep: target);
    return target;
  }

  /// Removes [water]'s offline copy (every revision) and partial download.
  /// A running download of the lake is stopped first (its callers get
  /// "cancelled"), at its next chunk: deleting the partial file under it
  /// lost its bytes and failed it with a storage error.
  Future<void> remove(LakeWater water) {
    final running = _removals[water.id];
    if (running != null) return running;
    // A block, not an arrow: whenComplete waits for a future its callback
    // returns, and Map.remove returns this very removal.
    final removal = _remove(water).whenComplete(() {
      _removals.remove(water.id);
    });
    _removals[water.id] = removal;
    return removal;
  }

  Future<void> _remove(LakeWater water) async {
    final ours = _namePattern(water);
    final running = [
      for (final e in _inFlight.entries)
        if (ours.hasMatch(p.basename(e.key))) e.value,
    ];
    for (final job in running) {
      job.removed = true;
    }
    for (final job in running) {
      await job.finished.future;
    }
    await _removeOtherRevisions(water);
  }

  Future<void> _fetch(
    LakeWater water,
    File part,
    int from,
    void Function(int, int)? onProgress,
    bool Function()? cancelled,
  ) async {
    var url = water.asset.url;
    http.StreamedResponse response;
    for (var hop = 0; ; hop++) {
      final request = http.Request('GET', url)
        ..followRedirects = false
        ..headers['Range'] = 'bytes=$from-';
      try {
        response = await _client.send(request).timeout(timeout);
      } on TimeoutException {
        throw const LakeDownloadException(
          LakeDownloadFailure.network,
          'timeout',
        );
      } on Exception catch (e) {
        throw LakeDownloadException(LakeDownloadFailure.network, '$e');
      }
      final location = response.headers['location'];
      if (response.statusCode >= 300 &&
          response.statusCode < 400 &&
          location != null) {
        if (hop >= 5) {
          throw const LakeDownloadException(
            LakeDownloadFailure.httpStatus,
            'redirect loop',
          );
        }
        await _discard(response);
        url = url.resolve(location);
        continue;
      }
      break;
    }
    final status = response.statusCode;
    if (status != 206 && status != 200) {
      await _discard(response);
      throw LakeDownloadException(
        LakeDownloadFailure.httpStatus,
        'HTTP $status',
      );
    }
    // 200: the server ignored Range and sends everything from the start.
    final sink = part.openWrite(
      mode: status == 206 ? FileMode.append : FileMode.write,
    );
    var received = status == 206 ? from : 0;
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        if (cancelled?.call() ?? false) {
          throw const LakeDownloadException(LakeDownloadFailure.cancelled);
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, water.asset.size);
      }
    } on TimeoutException {
      throw const LakeDownloadException(LakeDownloadFailure.network, 'timeout');
    } on FileSystemException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    } on http.ClientException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.network, '$e');
    } finally {
      try {
        await sink.close();
      } on FileSystemException {
        // The write error above (or a full disk) is what is reported.
      }
    }
  }

  static Future<void> _discard(http.StreamedResponse response) async {
    try {
      await response.stream.listen(null).cancel();
    } on Object {
      // Already closed.
    }
  }

  Future<void> _removeOtherRevisions(LakeWater water, {File? keep}) async {
    if (!await root.exists()) return;
    await for (final e in root.list()) {
      if (e is! File || e.path == keep?.path) continue;
      if (_namePattern(water).hasMatch(p.basename(e.path))) {
        try {
          await e.delete();
        } on FileSystemException {
          // In use: removed on a later call.
        }
      }
    }
  }

  /// The file names of [water]'s archives and partial downloads, whole
  /// names, not a prefix: ch-see must not take ch-see-ober.
  static RegExp _namePattern(LakeWater water) =>
      RegExp('^${RegExp.escape(water.id)}-[0-9a-f]{12}\\.pmtiles(\\.part)?\$');

  void close() => _client.close();
}

/// One download, shared by every caller that joined it.
class _Job {
  final List<_Seat> seats = [];

  /// The lake is being removed: stop at the next chunk, run no more.
  bool removed = false;

  /// Completes when the job is over, whichever way.
  final Completer<void> finished = Completer<void>();
}

/// One caller of a (possibly shared) download.
class _Seat {
  _Seat(this.onProgress, this.cancelled);

  final void Function(int received, int total)? onProgress;
  final bool Function()? cancelled;
  final Completer<File> result = Completer<File>();
}
