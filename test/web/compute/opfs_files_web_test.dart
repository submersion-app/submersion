@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

import 'package:submersion/core/platform/compute/opfs_files_web.dart';

/// Private storage whose one file cannot flush, as on a full disk; [closed]
/// hears when its lock is let go.
web.StorageManager _fullDisk(void Function() closed) {
  JSObject object(Map<String, JSFunction> methods) {
    final result = JSObject();
    methods.forEach((name, method) => result.setProperty(name.toJS, method));
    return result;
  }

  JSFunction resolves(JSObject value) => (() => Future.value(value).toJS).toJS;

  void fail() => throw StateError('QuotaExceededError');

  final access = object({
    'truncate': ((JSAny? _) {}).toJS,
    'flush': fail.toJS,
    'close': (() => closed()).toJS,
  });
  final file = object({'createSyncAccessHandle': resolves(access)});
  final folder = object({'getFileHandle': resolves(file)});
  final root = object({'getDirectoryHandle': resolves(folder)});
  return object({'getDirectory': resolves(root)}) as web.StorageManager;
}

void main() {
  test('a file that cannot flush is let go all the same', () async {
    var closes = 0;
    final files = WebOpfsFiles(storage: _fullDisk(() => closes++));
    final handle = await files.create('clip');
    await expectLater(files.close(handle), throwsA(anything));
    // Left open, it would stay locked: nothing could delete it.
    expect(closes, 1);
  });
}
