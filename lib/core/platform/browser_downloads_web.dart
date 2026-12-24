import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';
import 'package:web/web.dart' as web;

import 'package:submersion/core/platform/browser_downloads_model.dart';
import 'package:submersion/core/platform/compute/compute_protocol.dart';
import 'package:submersion/core/platform/compute/compute_worker_client.dart';
import 'package:submersion/core/platform/compute/opfs_files.dart';
import 'package:submersion/core/platform/file_saver_web.dart';
import 'package:submersion/core/services/logger_service.dart';

export 'package:submersion/core/platform/browser_downloads_model.dart';

const _log = LoggerService('BrowserDownloads');

BrowserDownloads createBrowserDownloads() => WebBrowserDownloads();

/// How long to wait after following a link. Firefox and Safari treat one as
/// leaving the page until the answer says otherwise, so a second link
/// followed too soon cancels the first (scripts/web/media_download_test.py).
const Duration kLinkSpacing = Duration(seconds: 2);

/// How long to wait after saving a file: browsers drop saves in a burst.
const Duration kSaveSpacing = Duration(milliseconds: 200);

/// How old a staged file must be for [WebBrowserDownloads.sweep]: another
/// tab may still be writing or saving a younger one.
const Duration kStagedFileMaxAge = Duration(days: 1);

/// The names in [folder]. `keys()` is an async iterator that package:web
/// does not bind, so it is driven by hand.
Future<List<String>> fileNamesIn(web.FileSystemDirectoryHandle folder) async {
  final keys = folder.callMethod<JSObject>('keys'.toJS);
  final names = <String>[];
  while (true) {
    final step = await keys.callMethod<JSPromise<JSObject>>('next'.toJS).toDart;
    if (step.getProperty<JSBoolean>('done'.toJS).toDart) return names;
    names.add(step.getProperty<JSString>('value'.toJS).toDart);
  }
}

Future<web.FileSystemDirectoryHandle> _folder() async {
  final root = await web.window.navigator.storage.getDirectory().toDart;
  return root
      .getDirectoryHandle(
        kStagedDownloadDirectory,
        web.FileSystemGetDirectoryOptions(create: true),
      )
      .toDart;
}

class WebBrowserDownloads implements BrowserDownloads {
  WebBrowserDownloads({
    DateTime Function()? now,
    this.keepSaved = const Duration(minutes: 10),
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// How long a saved file stays: the page is never told when the browser
  /// has finished copying it.
  final Duration keepSaved;

  @override
  Future<void> saveBytes(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  }) async {
    await FileSaver.saveBytes(bytes, fileName: fileName, mimeType: mimeType);
    await Future<void>.delayed(kSaveSpacing);
  }

  @override
  Future<void> followLink(Uri url) async {
    // One byte first: followed, an error answer would replace the app.
    try {
      final response = await web.window
          .fetch(
            '$url'.toJS,
            web.RequestInit(
              headers: {'Range': 'bytes=0-0'}.jsify()! as JSObject,
            ),
          )
          .toDart;
      unawaited(response.body?.cancel().toDart);
      if (response.status != 200 && response.status != 206) {
        throw BrowserDownloadException(
          BrowserDownloadProblem.linkRefused,
          'the store answered ${response.status}',
        );
      }
    } on BrowserDownloadException {
      rethrow;
    } catch (e) {
      throw BrowserDownloadException(BrowserDownloadProblem.linkRefused, e);
    }
    FileSaver.click('$url');
    await Future<void>.delayed(kLinkSpacing);
  }

  @override
  Future<StagedDownload> stage({required int sizeBytes}) async {
    try {
      if (await _lacksRoom(sizeBytes)) {
        throw const BrowserDownloadException(BrowserDownloadProblem.noRoom);
      }
      final name = const Uuid().v4();
      final handle = await ComputeWorkerClient.instance.call(
        ComputeJob.downloadCreate,
        {'name': name},
      );
      return _WebStagedDownload(name, (handle! as num).toInt(), keepSaved);
    } on BrowserDownloadException {
      rethrow;
    } catch (e) {
      throw BrowserDownloadException(BrowserDownloadProblem.noStorage, e);
    }
  }

  /// Whether the browser says it has less than [bytes] free. One that cannot
  /// say (Safari before 17) has not said no: a full disk shows as the file is
  /// written.
  Future<bool> _lacksRoom(int bytes) async {
    try {
      final estimate = await web.window.navigator.storage.estimate().toDart;
      return estimate.quota - estimate.usage < bytes;
    } catch (e) {
      _log.info('Free browser storage is unknown: $e');
      return false;
    }
  }

  @override
  Future<void> sweep() async {
    try {
      final folder = await _folder();
      final cutoff = _now().subtract(kStagedFileMaxAge).millisecondsSinceEpoch;
      for (final name in await fileNamesIn(folder)) {
        try {
          final handle = await folder.getFileHandle(name).toDart;
          final file = await handle.getFile().toDart;
          if (file.lastModified > cutoff) continue;
          await folder.removeEntry(name).toDart;
        } catch (_) {
          // Locked by a tab still writing it, or gone since it was listed.
        }
      }
    } catch (e) {
      _log.info('Staged downloads were not swept: $e');
    }
  }
}

class _WebStagedDownload implements StagedDownload {
  _WebStagedDownload(this._name, this._handle, this._keepSaved);

  final String _name;
  final int _handle;
  final Duration _keepSaved;
  int _length = 0;
  bool _closed = false;
  bool _done = false;

  Future<Object?> _call(
    ComputeJob job, [
    Map<String, Object?> args = const {},
  ]) => ComputeWorkerClient.instance.call(job, {'handle': _handle, ...args});

  @override
  Future<void> add(Uint8List bytes) async {
    try {
      await _call(ComputeJob.downloadAppend, {'bytes': bytes});
      _length += bytes.length;
    } catch (e) {
      throw BrowserDownloadException(_problemOf(e), e);
    }
  }

  static BrowserDownloadProblem _problemOf(Object error) =>
      '$error'.contains('QuotaExceeded')
      ? BrowserDownloadProblem.noRoom
      : BrowserDownloadProblem.noStorage;

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    await _call(ComputeJob.downloadClose);
  }

  @override
  Future<void> save({
    required String fileName,
    required String mimeType,
  }) async {
    try {
      await _close();
      final handle = await (await _folder()).getFileHandle(_name).toDart;
      final file = await handle.getFile().toDart;
      // A full disk may cut a write short rather than fail it.
      if (file.size != _length) {
        throw const BrowserDownloadException(BrowserDownloadProblem.noRoom);
      }
      // A slice carries the type the stored file, named by id, lacks; it
      // still reads from disk.
      final url = web.URL.createObjectURL(file.slice(0, file.size, mimeType));
      _done = true;
      FileSaver.download(url, fileName);
      unawaited(
        Future<void>.delayed(_keepSaved, () {
          web.URL.revokeObjectURL(url);
          return _remove();
        }),
      );
    } on BrowserDownloadException {
      rethrow;
    } catch (e) {
      throw BrowserDownloadException(_problemOf(e), e);
    }
    await Future<void>.delayed(kSaveSpacing);
  }

  @override
  Future<void> discard() async {
    if (_done) return;
    _done = true;
    try {
      await _close();
    } catch (e) {
      _log.warning('A staged download did not close: $e');
    }
    await _remove();
  }

  /// Best effort: what stays is swept once it is a day old.
  Future<void> _remove() async {
    try {
      await (await _folder()).removeEntry(_name).toDart;
    } catch (e) {
      _log.warning('A staged download was not removed: $e');
    }
  }
}
