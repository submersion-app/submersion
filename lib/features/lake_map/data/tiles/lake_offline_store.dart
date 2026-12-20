import 'dart:async';
import 'dart:io';
import 'dart:isolate';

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

  File _file(LakeWater water) =>
      File(p.join(root.path, '${water.id}-${water.asset.revision}.pmtiles'));

  /// The verified offline copy of [water]'s current revision, or null.
  Future<File?> fileFor(LakeWater water) async {
    final file = _file(water);
    if (await file.exists() && await file.length() == water.asset.size) {
      return file;
    }
    return null;
  }

  /// A verified offline copy of [water] in any revision: the current one if
  /// it is there, else an older one, which still serves the lake offline
  /// until the diver updates it. Only verified archives carry the final
  /// name, so any of them is complete.
  Future<File?> anyFileFor(LakeWater water) async {
    final current = await fileFor(water);
    if (current != null) return current;
    if (!await root.exists()) return null;
    await for (final e in root.list()) {
      if (e is File &&
          _ours(water, finishedOnly: true).hasMatch(p.basename(e.path))) {
        return e;
      }
    }
    return null;
  }

  /// File names of [water]'s archives, any revision; with [finishedOnly] only
  /// finished ones. The whole name, not a prefix: ch-see must not take
  /// ch-see-ober.
  static RegExp _ours(LakeWater water, {bool finishedOnly = false}) => RegExp(
    '^${RegExp.escape(water.id)}-([0-9a-f]{12})\\.pmtiles${finishedOnly ? '' : '(\\.part)?'}\$',
  );

  /// The revision ([LakePackAsset.revision]) of [file], a finished archive
  /// of [water] in this store; null for a file the store did not name.
  static String? revisionOf(LakeWater water, File file) =>
      _ours(water, finishedOnly: true).firstMatch(p.basename(file.path))?[1];

  /// Bytes of [water]'s unfinished download of its current revision, kept
  /// so a new download resumes; 0 without one.
  Future<int> partialBytes(LakeWater water) async {
    final part = File('${_file(water).path}.part');
    return await part.exists() ? await part.length() : 0;
  }

  /// Removes the archives, finished or partial, of lakes not in
  /// [waterIds]: a lake a newer release dropped or renamed would otherwise
  /// keep its copy on the device with no row to remove it from.
  Future<void> removeUnknown(Set<String> waterIds) async {
    if (!await root.exists()) return;
    await for (final e in root.list()) {
      if (e is! File) continue;
      final id = _anyArchive.firstMatch(p.basename(e.path))?[1];
      if (id == null || waterIds.contains(id)) continue;
      try {
        await e.delete();
      } on FileSystemException {
        // In use: removed on a later call.
      }
    }
  }

  /// The name of any lake's archive in this store, the lake id first.
  static final _anyArchive = RegExp(
    r'^([a-z]{2}-[a-z0-9-]+)-[0-9a-f]{12}\.pmtiles(\.part)?$',
  );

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
  /// partial file twice.
  Future<File> download(
    LakeWater water, {
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) {
    final key = _file(water).path;
    final running = _inFlight[key];
    if (running != null) return running;
    final started = _download(water, onProgress, cancelled);
    _inFlight[key] = started;
    return started.whenComplete(() => _inFlight.remove(key));
  }

  final Map<String, Future<File>> _inFlight = {};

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
      final ok =
          await part.length() == water.asset.size &&
          await _sha256Of(part.path) == water.asset.sha256;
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
  Future<void> remove(LakeWater water) => _removeOtherRevisions(water);

  /// Removes every file of [water] but the verified copy of its current
  /// revision: older revisions a finished download could not delete while
  /// they were in use.
  Future<void> prune(LakeWater water) async =>
      _removeOtherRevisions(water, keep: await fileFor(water));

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

  /// SHA-256 of the file at [path], hex, hashed on a background isolate:
  /// an archive can be hundreds of megabytes, and hashing it on the UI
  /// isolate would stall the settings page for seconds.
  static Future<String> _sha256Of(String path) => Isolate.run(
    () async => (await sha256.bind(File(path).openRead()).first).toString(),
  );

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
      if (_ours(water).hasMatch(p.basename(e.path))) {
        try {
          await e.delete();
        } on FileSystemException {
          // In use: removed on a later call.
        }
      }
    }
  }

  void close() => _client.close();
}
