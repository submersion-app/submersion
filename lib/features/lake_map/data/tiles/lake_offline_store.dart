import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/tiles/lake_offline_metadata.dart';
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
///
/// Beside each archive, `<waterId>-<revision>.json` keeps its manifest
/// entry, written before the archive gets its final name, so
/// [offlineManifest] finds every downloaded lake with no connection.
class LakeOfflineStore {
  LakeOfflineStore(
    this.root, {
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client();

  final Directory root;
  final Duration timeout;
  final http.Client _client;
  final Map<String, _Download> _inFlight = {};

  /// The most a download holds in memory before writing it: each write is
  /// awaited, so a fast connection over slow storage waits for the disk
  /// instead of piling the archive up in memory.
  static const _writeChunk = 1 << 20;

  static final _metadataName = RegExp(
    r'^[a-z]{2}-[a-z0-9-]+-[0-9a-f]{12}\.json$',
  );

  String _stem(LakeWater water) =>
      p.join(root.path, '${water.id}-${water.asset.sha256.substring(0, 12)}');

  File _file(LakeWater water) => File('${_stem(water)}.pmtiles');

  File _metadataFile(LakeWater water) => File('${_stem(water)}.json');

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

  /// The lakes downloaded here, with the sources they credit; null when
  /// there are none. Read from the entries kept beside the archives, so it
  /// needs no connection: a cold start offline opens its lakes from this.
  /// Waters of different releases are listed together under the first one's
  /// release name.
  Future<LakePackManifest?> offlineManifest() async {
    if (!await root.exists()) return null;
    final found = <String, (LakePackManifest, DateTime)>{};
    await for (final e in root.list()) {
      if (e is! File || !_metadataName.hasMatch(p.basename(e.path))) continue;
      final LakePackManifest entry;
      final DateTime written;
      try {
        entry = LakePackManifest.parse(await e.readAsString());
        written = await e.lastModified();
      } on LakePackManifestException {
        continue; // Damaged: the lake is downloaded again.
      } on FileSystemException {
        continue;
      }
      if (entry.waters.length != 1) continue;
      final water = entry.waters.single;
      // Only an entry under its own name, for an archive that is there.
      if (_metadataFile(water).path != e.path) continue;
      if (await fileFor(water) == null) continue;
      final kept = found[water.id];
      if (kept == null || written.isAfter(kept.$2)) {
        found[water.id] = (entry, written);
      }
    }
    if (found.isEmpty) return null;
    final entries = [for (final (entry, _) in found.values) entry]
      ..sort((a, b) => a.waters.single.id.compareTo(b.waters.single.id));
    return LakePackManifest(
      schemaVersion: entries.first.schemaVersion,
      release: entries.first.release,
      prototype: entries.any((m) => m.prototype),
      sources: {
        for (final m in entries)
          for (final s in m.sources) s.id: s,
      }.values.toList(),
      waters: [for (final m in entries) m.waters.single],
    );
  }

  /// Downloads [water], a water of [manifest], and returns the verified
  /// file. [onProgress] gets the bytes on disk; [cancelled] is polled
  /// between chunks.
  ///
  /// A second call for the same lake while one runs joins it instead of
  /// writing the same partial file twice: every caller gets the progress,
  /// and the download stops only once every caller has cancelled (a caller
  /// without [cancelled] never does) or the lake is removed.
  Future<File> download(
    LakeWater water, {
    required LakePackManifest manifest,
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) {
    final key = _file(water).path;
    final running = _inFlight[key];
    if (running != null) {
      running.join(onProgress, cancelled);
      return running.future;
    }
    final job = _Download()..join(onProgress, cancelled);
    _inFlight[key] = job;
    job.future = _download(water, manifest, job).whenComplete(() {
      if (identical(_inFlight[key], job)) _inFlight.remove(key);
    });
    return job.future;
  }

  Future<File> _download(
    LakeWater water,
    LakePackManifest manifest,
    _Download job,
  ) async {
    final target = _file(water);
    final part = File('${target.path}.part');
    try {
      final done = await fileFor(water);
      if (done != null) {
        if (!await _metadataFile(water).exists()) {
          await _writeMetadata(water, manifest);
        }
        return done;
      }
      await root.create(recursive: true);
      var have = await part.exists() ? await part.length() : 0;
      if (have > water.asset.size) {
        await part.delete();
        have = 0;
      }
      if (have < water.asset.size) {
        try {
          await _fetch(water, part, have, job);
        } on LakeDownloadException catch (e) {
          // An answer longer than the lake is not its file: nothing of it
          // is worth resuming from.
          if (e.reason == LakeDownloadFailure.checksumMismatch &&
              await part.exists()) {
            await part.delete();
          }
          rethrow;
        }
      }
      final length = await part.length();
      if (length < water.asset.size) {
        // The answer ended early: what arrived is kept for the next try.
        throw LakeDownloadException(
          LakeDownloadFailure.network,
          'incomplete: $length of ${water.asset.size} bytes',
        );
      }
      final ok =
          length == water.asset.size &&
          (await sha256.bind(part.openRead()).first).toString() ==
              water.asset.sha256;
      if (!ok) {
        await part.delete();
        throw const LakeDownloadException(LakeDownloadFailure.checksumMismatch);
      }
      // The entry first: an archive under its final name always has one.
      await _writeMetadata(water, manifest);
      await part.rename(target.path);
    } on FileSystemException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    }
    // Other revisions go, except one still downloading: deleting its
    // partial file would fail it. The archive is in place, so a failed
    // cleanup does not fail the download; a later one finishes it.
    try {
      await _removeMatching(
        water,
        keep: {
          target.path,
          _metadataFile(water).path,
          for (final running in _inFlight.keys)
            if (running != target.path) ..._filesOf(running),
        },
      );
    } on FileSystemException {
      // Left for the next download or removal of the lake.
    }
    return target;
  }

  /// Every file a download to [archivePath] writes on its way.
  static List<String> _filesOf(String archivePath) {
    final stem = archivePath.substring(
      0,
      archivePath.length - '.pmtiles'.length,
    );
    return [archivePath, '$archivePath.part', '$stem.json', '$stem.json.tmp'];
  }

  Future<void> _writeMetadata(
    LakeWater water,
    LakePackManifest manifest,
  ) async {
    final file = _metadataFile(water);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      encodeLakeOfflineMetadata(manifest, water),
      flush: true,
    );
    await tmp.rename(file.path);
  }

  /// Removes [water]'s offline copy (every revision), its kept entry and
  /// any partial download. A running download of the lake is cancelled and
  /// awaited first, so it cannot write on or put the lake back.
  ///
  /// Throws [LakeDownloadException] (storage) when a file could not be
  /// deleted, such as an archive still open on Windows: close its readers
  /// first, as `LakeTileRepository.removeOffline` does.
  Future<void> remove(LakeWater water) async {
    final ours = _ownName(water.id);
    final running = [
      for (final e in _inFlight.entries)
        if (ours.hasMatch(p.basename(e.key))) e.value,
    ];
    for (final job in running) {
      job.removed = true;
      await job.future.then<void>((_) {}, onError: (Object _) {});
    }
    final left = await _removeMatching(water);
    if (left.isNotEmpty) {
      throw LakeDownloadException(
        LakeDownloadFailure.storage,
        'in use: ${left.join(', ')}',
      );
    }
  }

  Future<void> _fetch(
    LakeWater water,
    File part,
    int from,
    _Download job,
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
    // The most this answer may hold: what is still missing, or the whole
    // lake when the server ignored Range. A longer one is not the lake's
    // file and is refused before it fills the disk or the data plan.
    final size = water.asset.size;
    final room = status == 206 ? size - from : size;
    final declared = response.contentLength;
    if (declared != null && declared > room) {
      await _discard(response);
      throw LakeDownloadException(
        LakeDownloadFailure.checksumMismatch,
        '$declared bytes for $room',
      );
    }
    final RandomAccessFile raf;
    try {
      // 200: the server ignored Range and sends everything from the start.
      raf = await part.open(
        mode: status == 206 ? FileMode.append : FileMode.write,
      );
    } on FileSystemException catch (e) {
      await _discard(response);
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    }
    var received = status == 206 ? from : 0;
    final pending = BytesBuilder(copy: false);
    // Each write is awaited, and the network stream waits meanwhile; a full
    // disk fails right here, as a storage error. Progress counts what is on
    // disk.
    Future<void> write() async {
      final bytes = pending.takeBytes();
      await raf.writeFrom(bytes);
      received += bytes.length;
      job.progress(received, water.asset.size);
    }

    FileSystemException? closeFailure;
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        if (job.cancelled) {
          throw const LakeDownloadException(LakeDownloadFailure.cancelled);
        }
        if (received + pending.length + chunk.length > size) {
          throw LakeDownloadException(
            LakeDownloadFailure.checksumMismatch,
            'longer than $size bytes',
          );
        }
        pending.add(chunk);
        if (pending.length >= _writeChunk) await write();
      }
      if (pending.isNotEmpty) await write();
    } on LakeDownloadException {
      rethrow;
    } on TimeoutException {
      throw const LakeDownloadException(LakeDownloadFailure.network, 'timeout');
    } on FileSystemException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    } on Exception catch (e) {
      // http.ClientException, or what the client passes through unwrapped,
      // such as a SocketException when the connection is reset.
      throw LakeDownloadException(LakeDownloadFailure.network, '$e');
    } finally {
      try {
        await raf.close();
      } on FileSystemException catch (e) {
        closeFailure = e;
      }
    }
    // Reached only when the body was read: after an error above, that error
    // is what the caller gets.
    if (closeFailure != null) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$closeFailure');
    }
  }

  static Future<void> _discard(http.StreamedResponse response) async {
    try {
      await response.stream.listen(null).cancel();
    } on Object {
      // Already closed.
    }
  }

  /// Deletes the files of [water] (archives, partial downloads and kept
  /// entries of every revision) except [keep], and returns the names of
  /// those that could not be deleted.
  Future<List<String>> _removeMatching(
    LakeWater water, {
    Set<String> keep = const {},
  }) async {
    final left = <String>[];
    if (!await root.exists()) return left;
    final ours = _ownName(water.id);
    await for (final e in root.list()) {
      if (e is! File || keep.contains(e.path)) continue;
      final name = p.basename(e.path);
      if (!ours.hasMatch(name)) continue;
      try {
        await e.delete();
      } on FileSystemException {
        // In use (an archive open on Windows): reported to the caller, and
        // removed by a later call.
        left.add(name);
      }
    }
    return left;
  }

  /// The files of one lake, by the whole name, not a prefix: ch-see must
  /// not take ch-see-ober.
  static RegExp _ownName(String waterId) => RegExp(
    '^${RegExp.escape(waterId)}-[0-9a-f]{12}'
    '\\.(pmtiles|pmtiles\\.part|json|json\\.tmp)\$',
  );

  void close() => _client.close();
}

/// One running download and the callers waiting on it.
class _Download {
  late final Future<File> future;
  final List<void Function(int, int)> _listeners = [];
  final List<bool Function()?> _cancels = [];

  /// Set when the lake is removed meanwhile: the download stops.
  bool removed = false;

  void join(void Function(int, int)? onProgress, bool Function()? cancelled) {
    if (onProgress != null) _listeners.add(onProgress);
    _cancels.add(cancelled);
  }

  void progress(int received, int total) {
    for (final listener in [..._listeners]) {
      listener(received, total);
    }
  }

  bool get cancelled =>
      removed || _cancels.every((cancel) => cancel?.call() ?? false);
}
