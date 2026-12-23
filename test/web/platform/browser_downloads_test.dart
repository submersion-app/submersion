@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

import 'package:submersion/core/platform/browser_downloads_web.dart';
import 'package:submersion/core/platform/compute/compute_worker_client.dart';
import 'package:submersion/core/platform/compute/opfs_files.dart';
import 'package:submersion/core/platform/file_saver_web.dart';

import '../web_test_assets.dart';

/// Staging a download on the browser's disk (issue #4169), through the real
/// compute worker and origin private file system.
void main() {
  final previousAssetBase = ComputeWorkerClient.assetBase;
  setUpAll(() => ComputeWorkerClient.assetBase = kWebTestAssetBase);
  tearDownAll(() => ComputeWorkerClient.assetBase = previousAssetBase);

  final saved = <(String, String)>[];
  setUp(() {
    saved.clear();
    FileSaver.debugDownload = (url, name) => saved.add((url, name));
  });
  tearDown(() => FileSaver.debugDownload = null);

  Future<int> stagedFiles() async {
    final root = await web.window.navigator.storage.getDirectory().toDart;
    final folder = await root
        .getDirectoryHandle(
          kStagedDownloadDirectory,
          web.FileSystemGetDirectoryOptions(create: true),
        )
        .toDart;
    return (await fileNamesIn(folder)).length;
  }

  Uint8List bytes(int value, int length) =>
      Uint8List(length)..fillRange(0, length, value);

  test('a staged file saves whole, under its name and type', () async {
    final downloads = WebBrowserDownloads();
    final staged = await downloads.stage(sizeBytes: 5);
    await staged.add(bytes(1, 3));
    await staged.add(bytes(2, 2));
    await staged.save(fileName: 'GOPR 0012.MP4', mimeType: 'video/mp4');
    final (url, name) = saved.single;
    expect(name, 'GOPR 0012.MP4');
    final response = await web.window.fetch(url.toJS).toDart;
    expect(response.headers.get('content-type'), 'video/mp4');
    final body = await response.arrayBuffer().toDart;
    expect(body.toDart.asUint8List(), [1, 1, 1, 2, 2]);
  });

  test('a saved file goes once it has been kept long enough', () async {
    final downloads = WebBrowserDownloads(
      // Longer than the pause save itself ends with.
      keepSaved: const Duration(seconds: 1),
    );
    final before = await stagedFiles();
    final staged = await downloads.stage(sizeBytes: 1);
    await staged.add(bytes(1, 1));
    await staged.save(fileName: 'a.mp4', mimeType: 'video/mp4');
    expect(await stagedFiles(), before + 1);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(await stagedFiles(), before);
  });

  test('discard leaves nothing behind and saves nothing', () async {
    final downloads = WebBrowserDownloads();
    final before = await stagedFiles();
    final staged = await downloads.stage(sizeBytes: 3);
    await staged.add(bytes(1, 3));
    await staged.discard();
    expect(await stagedFiles(), before);
    expect(saved, isEmpty);
  });

  test('a file larger than the free storage is refused up front', () async {
    await expectLater(
      WebBrowserDownloads().stage(sizeBytes: 1000000000000000),
      throwsA(
        isA<BrowserDownloadException>().having(
          (e) => e.problem,
          'problem',
          BrowserDownloadProblem.noRoom,
        ),
      ),
    );
  });

  test('a browser that cannot say how much is free still stages', () async {
    // Safari before 17 has private storage and no estimate().
    final storage = web.window.navigator.storage;
    storage.setProperty('estimate'.toJS, null);
    addTearDown(() => storage.delete('estimate'.toJS));
    final staged = await WebBrowserDownloads().stage(sizeBytes: 1);
    await staged.add(bytes(1, 1));
    await staged.discard();
  });

  test('sweep keeps a file from today and removes a day-old one', () async {
    final staged = await WebBrowserDownloads().stage(sizeBytes: 1);
    await staged.add(bytes(1, 1));
    // Saved, so it is closed; kept, as another tab's would be.
    await staged.save(fileName: 'a.mp4', mimeType: 'video/mp4');
    await WebBrowserDownloads().sweep();
    expect(await stagedFiles(), greaterThan(0));
    await WebBrowserDownloads(
      now: () => DateTime.now().add(const Duration(hours: 25)),
    ).sweep();
    expect(await stagedFiles(), 0);
  });

  test('a link the server refuses is never followed', () async {
    await expectLater(
      WebBrowserDownloads().followLink(
        Uri.base.resolve('/no-such-file-4169.mp4'),
      ),
      throwsA(
        isA<BrowserDownloadException>().having(
          (e) => e.problem,
          'problem',
          BrowserDownloadProblem.linkRefused,
        ),
      ),
    );
  });
}
