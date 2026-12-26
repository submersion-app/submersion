import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/data/tiles/lake_offline_metadata.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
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

  /// Removals in progress, by water id; they never fail. A download of the
  /// lake asked for meanwhile starts once the removal is done, so the files
  /// it deletes are never the new download's.
  final Map<String, Future<void>> _removals = {};

  /// Corrections of a kept entry in progress, by water id; they never fail.
  /// A removal of the lake waits for them, so none writes the entry back
  /// after it was deleted.
  final Map<String, Future<void>> _refreshes = {};

  /// How often a running download asks its callers whether they cancelled:
  /// a stalled connection brings no chunk to ask on.
  static const _cancelPoll = Duration(milliseconds: 250);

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
  ///
  /// Its SHA-256 is checked once per session (an archive can run to
  /// hundreds of MB): a copy damaged or cut short since its download is
  /// deleted, so the lake is read over the network and can be downloaded
  /// again. The checksum alone decides: a release that lists a wrong size
  /// for the archive must not cost the diver a good copy.
  Future<File?> fileFor(LakeWater water) async {
    final file = _file(water);
    try {
      final length = await file.length();
      if (_verified[file.path] == length) return file;
      // Off the UI isolate: the offline section checks every lake at once,
      // and an archive can be hundreds of megabytes.
      if (await _sha256Of(file.path) == water.asset.sha256) {
        _verified[file.path] = length;
        return file;
      }
      _verified.remove(file.path);
      await file.delete();
    } on FileSystemException {
      // Not there, removed meanwhile, or in use: not to be read either way.
    }
    return null;
  }

  /// The length of each copy whose SHA-256 matched in this session, by path:
  /// one of another length has changed since and is checked again.
  final Map<String, int> _verified = {};

  /// [water] in the revision whose verified copy answers for it here: its own
  /// if that is there, else the older one of [copyOf], which still serves the
  /// lake offline until the diver updates it. Null without either.
  Future<LakeWater?> copyFor(LakeWater water) async =>
      await fileFor(water) != null ? water : await copyOf(water.id);

  /// Whether a finished archive of [water] is here, in any revision and
  /// whether or not it can still be read: the settings offer its removal.
  Future<bool> hasArchive(LakeWater water) async {
    if (!await root.exists()) return false;
    await for (final e in root.list()) {
      if (e is! File) continue;
      final name = _anyArchive.firstMatch(p.basename(e.path));
      if (name != null && name[1] == water.id && name[3] == null) return true;
    }
    return false;
  }

  /// The ids of the lakes with an archive here, finished or partial. The
  /// folder is listed once, so a screen with every lake of the pack asks the
  /// store about these few only, not about two thousand one by one.
  Future<Set<String>> lakesHere() async {
    if (!await root.exists()) return const {};
    return {
      await for (final e in root.list())
        if (e is File) ?_anyArchive.firstMatch(p.basename(e.path))?[1],
    };
  }

  /// Bytes of [water]'s unfinished download of its current revision, kept
  /// so a new download resumes; 0 without one.
  Future<int> partialBytes(LakeWater water) async {
    final part = File('${_file(water).path}.part');
    return await part.exists() ? await part.length() : 0;
  }

  /// Removes what no row of the settings stands for, given the lakes
  /// [published] now: the archives, finished or partial, of a lake a newer
  /// release dropped or renamed, and the stopped download of a revision that
  /// was replaced, which no download resumes. A finished archive of an older
  /// revision stays, as it still serves its lake, and so does what a running
  /// download writes.
  Future<void> removeUnknown(List<LakeWater> published) async {
    if (!await root.exists()) return;
    final current = {for (final w in published) w.id: w.asset.revision};
    final running = {for (final key in _inFlight.keys) ..._filesOf(key)};
    await for (final e in root.list()) {
      if (e is! File || running.contains(e.path)) continue;
      final name = _anyArchive.firstMatch(p.basename(e.path));
      if (name == null) continue;
      final revision = current[name[1]];
      final stopped = name[3] != null;
      if (revision != null && (!stopped || name[2] == revision)) continue;
      try {
        await e.delete();
      } on FileSystemException {
        // In use: removed on a later call.
      }
    }
  }

  /// The name of any lake's archive in this store: the lake id, the revision
  /// and, for an unfinished one, the suffix. Always the whole name: ch-see
  /// must not take ch-see-ober.
  static final _anyArchive = RegExp(
    r'^([a-z]{2}-[a-z0-9-]+)-([0-9a-f]{12})\.pmtiles(\.part)?$',
  );

  /// Bytes used by every offline lake, finished or partial.
  Future<int> sizeBytes() async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final e in root.list()) {
      if (e is! File) continue;
      try {
        total += await e.length();
      } on FileSystemException {
        // Renamed or removed since it was listed.
      }
    }
    return total;
  }

  /// The lakes downloaded here, with the sources they credit; null when
  /// there are none. Read from the entries kept beside the archives, so it
  /// needs no connection: a cold start offline opens its lakes from this.
  /// Waters of different releases are listed together under the first one's
  /// release name.
  Future<LakePackManifest?> offlineManifest() async {
    final entries = (await _entries(_metadataName)).values.toList()
      ..sort((a, b) => a.waters.single.id.compareTo(b.waters.single.id));
    if (entries.isEmpty) return null;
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

  /// Lake [waterId] as downloaded here, or null without a copy of it. Only
  /// that lake's archive is checked (see [fileFor]): opening one lake must
  /// not wait until every other downloaded lake has been read through.
  Future<LakeWater?> copyOf(String waterId) async =>
      (await copyEntryOf(waterId))?.waters.single;

  /// The manifest entry kept with the copy [copyOf] names: that one water
  /// with the sources its data credits.
  Future<LakePackManifest?> copyEntryOf(String waterId) async {
    final own = RegExp('^${RegExp.escape(waterId)}-[0-9a-f]{12}\\.json\$');
    return (await _entries(own))[waterId];
  }

  /// The newest kept entry of each lake whose file name matches [names] and
  /// whose archive is there, by lake id.
  Future<Map<String, LakePackManifest>> _entries(RegExp names) async {
    if (!await root.exists()) return const {};
    final found = <String, (LakePackManifest, DateTime)>{};
    await for (final e in root.list()) {
      if (e is! File || !names.hasMatch(p.basename(e.path))) continue;
      final LakePackManifest entry;
      final DateTime written;
      try {
        // As LakePackClient took it: a debug build's loopback test pack
        // too.
        entry = LakePackManifest.parse(
          await e.readAsString(),
          allowLoopbackHttp: kDebugMode,
        );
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
    return {for (final e in found.entries) e.key: e.value.$1};
  }

  /// Downloads [water], a water of [manifest], and returns the verified
  /// file. [onProgress] gets the bytes on disk; [cancelled] is polled
  /// between chunks.
  ///
  /// A second call for the same lake while one runs joins it instead of
  /// writing the same partial file twice: every caller gets the progress,
  /// and the download stops only once every caller has cancelled (a caller
  /// without [cancelled] never does) or the lake is removed. A call while
  /// the lake is being removed, or while a download of it is stopping,
  /// starts afresh once that is over.
  Future<File> download(
    LakeWater water, {
    required LakePackManifest manifest,
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) {
    Future<File> again() => download(
      water,
      manifest: manifest,
      onProgress: onProgress,
      cancelled: cancelled,
    );
    final removal = _removals[water.id];
    if (removal != null) return removal.then((_) => again());
    final key = _file(water).path;
    final running = _inFlight[key];
    if (running != null) {
      if (!running.stopped) {
        running.join(onProgress, cancelled);
        return running.future;
      }
      // It ends as cancelled, which this caller did not ask for.
      return running.future
          .then<void>((_) {}, onError: (Object _) {})
          .then((_) => again());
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
      // A cancel or a removal after the last chunk (a caller may cancel on
      // the final progress) keeps the lake from being published.
      if (job.checkCancelled()) {
        throw const LakeDownloadException(LakeDownloadFailure.cancelled);
      }
      final ok =
          length == water.asset.size &&
          await _sha256Of(part.path) == water.asset.sha256;
      if (!ok) {
        await part.delete();
        throw const LakeDownloadException(LakeDownloadFailure.checksumMismatch);
      }
      // Hashing a large archive takes seconds, with Stop still offered: a
      // cancel meanwhile keeps the lake unpublished too. The complete
      // partial file stays, so a new download only has to verify it.
      if (job.checkCancelled()) {
        throw const LakeDownloadException(LakeDownloadFailure.cancelled);
      }
      // The entry first: an archive under its final name always has one.
      await _writeMetadata(water, manifest);
      await part.rename(target.path);
      _verified[target.path] = length;
    } on FileSystemException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    }
    await removeStale(water);
    return target;
  }

  /// Removes the files of [water]'s other revisions, except those of a
  /// download still running: deleting its partial file would fail it. Never
  /// throws; what is left (an archive still open on Windows) goes with a
  /// later call, such as `LakeTileRepository.downloadOffline` makes once it
  /// has closed the readers, or one under `LakeTileRepository.whileClosed`.
  Future<void> removeStale(LakeWater water) async {
    try {
      await _removeMatching(
        water,
        keep: {
          ..._filesOf(_file(water).path),
          for (final running in _inFlight.keys) ..._filesOf(running),
        },
      );
    } on FileSystemException {
      // Left for the next download or removal of the lake.
    }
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

  /// Brings the entry kept beside the copy of [water] in line with [water],
  /// as [manifest] publishes it: a release can correct a lake's water level
  /// and leave its archive unchanged, and once a later release replaces the
  /// archive, only this entry still has the level of the copy (issue #6127).
  /// Does nothing without a copy of that archive. Never throws: an entry
  /// that cannot be written now is brought in line on a later call.
  Future<void> refreshEntry(
    LakeWater water, {
    required LakePackManifest manifest,
  }) {
    final id = water.id;
    // One at a time: two would write the same temporary file.
    final run = (_refreshes[id] ?? Future<void>.value()).then(
      (_) => _refreshEntry(water, manifest),
    );
    _refreshes[id] = run;
    return run.whenComplete(() {
      if (identical(_refreshes[id], run)) _refreshes.remove(id);
    });
  }

  Future<void> _refreshEntry(LakeWater water, LakePackManifest manifest) async {
    if (await fileFor(water) == null) return;
    try {
      final file = _metadataFile(water);
      final current = encodeLakeOfflineMetadata(manifest, water);
      if (await file.exists() && await file.readAsString() == current) return;
      // A removal that began meanwhile waits for this call: leave it nothing
      // more to delete.
      if (_removals.containsKey(water.id)) return;
      await _writeMetadata(water, manifest);
    } on Exception {
      // In use, no space, or not readable as text: the old entry stays.
    }
  }

  /// Removes [water]'s offline copy (every revision), its kept entry and
  /// any partial download. A running download of the lake is cancelled and
  /// awaited first, so it cannot write on or put the lake back.
  ///
  /// Throws [LakeDownloadException] (storage) when a file could not be
  /// deleted, such as an archive still open on Windows: close its readers
  /// first, as `LakeTileRepository.removeOffline` does.
  Future<void> remove(LakeWater water) {
    final id = water.id;
    final run = (_removals[id] ?? Future<void>.value()).then(
      (_) => _remove(water),
    );
    final settled = run.then<void>((_) {}, onError: (Object _) {});
    _removals[id] = settled;
    unawaited(
      settled.whenComplete(() {
        if (identical(_removals[id], settled)) _removals.remove(id);
      }),
    );
    return run;
  }

  Future<void> _remove(LakeWater water) async {
    final ours = _ownName(water.id);
    final running = [
      for (final e in _inFlight.entries)
        if (ours.hasMatch(p.basename(e.key))) e.value,
    ];
    for (final job in running) {
      job.stop();
      await job.future.then<void>((_) {}, onError: (Object _) {});
    }
    await _refreshes[water.id];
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
    // Stopping the job (a removal, or every caller cancelled) or a timeout
    // aborts the request, so a stalled connection is not waited out.
    final abort = Completer<void>();
    void abortRequest() {
      if (!abort.isCompleted) abort.complete();
    }

    unawaited(job.stopTrigger.then((_) => abortRequest()));
    final poll = Timer.periodic(_cancelPoll, (_) => job.checkCancelled());
    try {
      await _fetchFrom(water, part, from, job, abort.future, abortRequest);
    } finally {
      poll.cancel();
    }
  }

  Future<void> _fetchFrom(
    LakeWater water,
    File part,
    int from,
    _Download job,
    Future<void> abort,
    void Function() abortRequest,
  ) async {
    var url = water.asset.url;
    http.StreamedResponse response;
    for (var hop = 0; ; hop++) {
      final request = http.AbortableRequest('GET', url, abortTrigger: abort)
        ..followRedirects = false
        ..headers['Range'] = 'bytes=$from-';
      try {
        response = await _send(request, job, abortRequest);
      } on TimeoutException {
        throw const LakeDownloadException(
          LakeDownloadFailure.network,
          'timeout',
        );
      } on _Stopped {
        throw const LakeDownloadException(LakeDownloadFailure.cancelled);
      } on Exception catch (e) {
        throw _failure(job, e);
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
    final size = water.asset.size;
    if (status == 416 && from > 0) {
      // Nothing past what is kept: the file there is shorter than the
      // lake's, so what is kept is not of the lake's file either.
      await _discard(response);
      throw LakeDownloadException(
        LakeDownloadFailure.checksumMismatch,
        'nothing past byte $from',
      );
    }
    if (status != 206 && status != 200) {
      await _discard(response);
      throw LakeDownloadException(
        LakeDownloadFailure.httpStatus,
        'HTTP $status',
      );
    }
    // An answer that is not the rest of the lake's file is refused before
    // it fills the disk or the data plan: one longer than what is missing,
    // a range from elsewhere or of a file of another size (the pack
    // replaces release assets in place), or a whole file of another size
    // when the server ignored Range.
    final declared = response.contentLength;
    final header = response.headers['content-range'];
    final range = parseContentRange(header);
    final refused = switch (status) {
      200 when declared != null && declared != size =>
        '$declared bytes for $size',
      206 when range != null && range.start != from =>
        '$header for bytes=$from-',
      206 when range?.total != null && range!.total != size =>
        '$header for $size bytes',
      206 when declared != null && declared > size - from =>
        '$declared bytes for ${size - from}',
      _ => null,
    };
    if (refused != null) {
      await _discard(response);
      throw LakeDownloadException(
        LakeDownloadFailure.checksumMismatch,
        refused,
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
      job.progress(received, size);
    }

    FileSystemException? closeFailure;
    try {
      final body = _stoppable(response.stream, job.stopTrigger);
      await for (final chunk in body.timeout(timeout)) {
        if (job.checkCancelled()) {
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
    } on _Stopped {
      throw const LakeDownloadException(LakeDownloadFailure.cancelled);
    } on TimeoutException {
      throw const LakeDownloadException(LakeDownloadFailure.network, 'timeout');
    } on FileSystemException catch (e) {
      throw LakeDownloadException(LakeDownloadFailure.storage, '$e');
    } on Exception catch (e) {
      // http.ClientException, or what the client passes through unwrapped,
      // such as a SocketException when the connection is reset.
      throw _failure(job, e);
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

  /// Sends [request], giving up when the job stops ([_Stopped]) or the
  /// timeout passes; either way the request is aborted, and an answer that
  /// still comes is dropped unread.
  Future<http.StreamedResponse> _send(
    http.BaseRequest request,
    _Download job,
    void Function() abortRequest,
  ) async {
    final sending = _client.send(request);
    try {
      return await Future.any([
        sending,
        job.stopTrigger.then<http.StreamedResponse>(
          (_) => throw const _Stopped(),
        ),
      ]).timeout(timeout);
    } on Object {
      abortRequest();
      unawaited(sending.then(_discard, onError: (Object _) {}));
      rethrow;
    }
  }

  /// An abort the client reported: cancelled when the job was stopped.
  static LakeDownloadException _failure(_Download job, Object e) => job.stopped
      ? const LakeDownloadException(LakeDownloadFailure.cancelled)
      : LakeDownloadException(LakeDownloadFailure.network, '$e');

  /// [body], ended with a [_Stopped] error the moment [stop] completes,
  /// whether or not the client ends the stream on its abort.
  static Stream<List<int>> _stoppable(
    Stream<List<int>> body,
    Future<void> stop,
  ) {
    final out = StreamController<List<int>>();
    StreamSubscription<List<int>>? sub;
    out
      ..onListen = () {
        sub = body.listen(
          out.add,
          onError: out.addError,
          onDone: () {
            if (!out.isClosed) unawaited(out.close());
          },
        );
        unawaited(
          stop.then((_) {
            if (out.isClosed) return;
            unawaited(sub?.cancel());
            out.addError(const _Stopped());
            unawaited(out.close());
          }),
        );
      }
      ..onPause = () {
        sub?.pause();
      }
      ..onResume = () {
        sub?.resume();
      }
      ..onCancel = () => sub?.cancel();
    return out.stream;
  }

  /// SHA-256 of the file at [path], hex, hashed on a background isolate:
  /// an archive can be hundreds of megabytes, and hashing it on the UI
  /// isolate would stall the settings page for seconds. A file that cannot
  /// be read throws [FileSystemException], as reading it here would.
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
  final Completer<void> _stop = Completer<void>();

  /// Completes when the download is to stop; its request is aborted.
  Future<void> get stopTrigger => _stop.future;

  /// Whether it was told to stop (the lake removed, or every caller
  /// cancelled): it ends as cancelled, and a new call does not join it.
  bool get stopped => _stop.isCompleted;

  void stop() {
    if (!_stop.isCompleted) _stop.complete();
  }

  void join(void Function(int, int)? onProgress, bool Function()? cancelled) {
    if (onProgress != null) _listeners.add(onProgress);
    _cancels.add(cancelled);
  }

  void progress(int received, int total) {
    for (final listener in [..._listeners]) {
      listener(received, total);
    }
  }

  /// Stops the download once every caller has cancelled (a caller without
  /// a cancel check never does), and tells whether it is stopped.
  bool checkCancelled() {
    if (!stopped && _cancels.every((cancel) => cancel?.call() ?? false)) {
      stop();
    }
    return stopped;
  }
}

/// The job stopped: what a stopped send or body ends with.
class _Stopped {
  const _Stopped();
}
