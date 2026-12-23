import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/web/web_secure_storage_core.dart';

/// Browser storage that can start refusing writes, as a full or blocked one
/// does.
class _RefusingStorage extends MapBase<String, String> {
  final Map<String, String> _values = {};
  bool refuse = false;

  /// Refuses only this key, as storage with a little room left does.
  String? refuseKey;

  @override
  String? operator [](Object? key) => _values[key];

  @override
  void operator []=(String key, String value) {
    if (refuse || key == refuseKey) throw StateError('storage is full');
    _values[key] = value;
  }

  @override
  void clear() => _values.clear();

  @override
  Iterable<String> get keys => _values.keys;

  @override
  String? remove(Object? key) => _values.remove(key);
}

/// The browser's secure storage (issue #4121): a session map by default,
/// browser local storage once the user asks to be remembered, and the
/// switch moves every entry between the two.
void main() {
  late Map<String, String> local;
  late WebSecureStorageCore core;

  setUp(() {
    local = {'theme': 'dark'};
    core = WebSecureStorageCore(localStorage: local);
  });

  test('starts forgetting: nothing is remembered until asked', () {
    expect(core.remember, isFalse);
  });

  test('with remember off a write lands in the session only', () async {
    await core.write('s3.secret', 'hunter2');
    expect(await core.read('s3.secret'), 'hunter2');
    expect(local.keys, ['theme']);
    expect(core.keys, {'s3.secret'});
  });

  test('a reload with remember off forgets everything', () async {
    await core.write('s3.secret', 'hunter2');
    final reloaded = WebSecureStorageCore(localStorage: local);
    expect(await reloaded.read('s3.secret'), isNull);
    expect(reloaded.keys, isEmpty);
  });

  test('setRemember(true) moves the entries into local storage', () async {
    await core.write('s3.secret', 'hunter2');
    await core.write('passphrase', 'correct horse');
    await core.setRemember(true);
    expect(core.remember, isTrue);
    expect(local[WebSecureStorageCore.rememberKey], 'true');
    expect(
      local.keys.where((k) => k.startsWith('submersion.secure.')).toSet(),
      {'submersion.secure.s3.secret', 'submersion.secure.passphrase'},
    );
    // Lightly obscured: not the plain text at a glance in the dev tools.
    expect(local.values, isNot(contains('hunter2')));
    expect(await core.read('s3.secret'), 'hunter2');
    expect(await core.read('passphrase'), 'correct horse');
    // A reload with remember on keeps them.
    final reloaded = WebSecureStorageCore(localStorage: local);
    expect(reloaded.remember, isTrue);
    expect(await reloaded.read('passphrase'), 'correct horse');
    expect(reloaded.keys, {'s3.secret', 'passphrase'});
  });

  test('writes while remembered go straight to local storage', () async {
    await core.setRemember(true);
    await core.write('token', 'abc');
    expect(local.containsKey('submersion.secure.token'), isTrue);
    expect(await core.read('token'), 'abc');
    await core.delete('token');
    expect(local.containsKey('submersion.secure.token'), isFalse);
    expect(await core.read('token'), isNull);
  });

  test('setRemember(false) moves them back and local storage keeps only '
      'unprefixed keys', () async {
    await core.write('s3.secret', 'hunter2');
    await core.setRemember(true);
    await core.setRemember(false);
    expect(core.remember, isFalse);
    expect(local.keys, ['theme']);
    expect(await core.read('s3.secret'), 'hunter2');
    final reloaded = WebSecureStorageCore(localStorage: local);
    expect(await reloaded.read('s3.secret'), isNull);
  });

  test('delete removes the entry from whichever store holds it', () async {
    await core.write('a', '1');
    await core.delete('a');
    expect(await core.read('a'), isNull);
    expect(core.keys, isEmpty);
  });

  test('clearAll empties both stores and the flag', () async {
    await core.write('session-only', 'x');
    await core.setRemember(true);
    await core.write('remembered', 'y');
    await core.clearAll();
    expect(core.remember, isFalse);
    expect(core.keys, isEmpty);
    expect(local.keys, ['theme']);
    expect(await core.read('session-only'), isNull);
    expect(await core.read('remembered'), isNull);
  });

  test('a different prefix keeps its own entries apart', () async {
    final other = WebSecureStorageCore(localStorage: local, prefix: 'x.');
    await other.setRemember(true);
    await other.write('k', 'v');
    expect(local['x.k'], isNotNull);
    expect(core.keys, isEmpty);
  });

  test('turning the switch on leaves nothing stored when the browser refuses '
      'part of it', () async {
    final full = _RefusingStorage();
    final tab = WebSecureStorageCore(localStorage: full);
    await tab.write('secret', 'abc');
    await tab.write('passphrase', 'def');
    for (final refused in [
      'submersion.secure.passphrase',
      WebSecureStorageCore.rememberKey,
    ]) {
      full.refuseKey = refused;
      await expectLater(tab.setRemember(true), throwsStateError);
      expect(full, isEmpty, reason: refused);
      expect(tab.remember, isFalse);
      expect(await tab.read('secret'), 'abc');
      expect(await tab.read('passphrase'), 'def');
    }
  });

  group('the Google client id is public, so it is always kept (#4167)', () {
    const id = 'google_web_client_id';
    const stored = 'submersion.secure.$id';
    const value = '433819313354-abc.apps.googleusercontent.com';

    test('a reload with remember off still has it', () async {
      await core.write(id, value);
      expect(core.remember, isFalse);
      final reloaded = WebSecureStorageCore(localStorage: local);
      expect(await reloaded.read(id), value);
      expect(reloaded.keys, {id});
    });

    test('the switch leaves it in place', () async {
      await core.write(id, value);
      final kept = local[stored];
      expect(kept, isNotNull);
      await core.setRemember(true);
      expect(local[stored], kept);
      await core.setRemember(false);
      expect(local[stored], kept);
      expect(await core.read(id), value);
    });

    test('an id remembered with the sign-in details outlives them', () async {
      await core.setRemember(true);
      await core.write('token', 'abc');
      await core.write(id, value);
      await core.setRemember(false);
      final reloaded = WebSecureStorageCore(localStorage: local);
      expect(await reloaded.read(id), value);
      expect(await reloaded.read('token'), isNull);
    });

    test('Forget this device removes it', () async {
      await core.write(id, value);
      await core.clearAll();
      expect(await core.read(id), isNull);
      expect(local.keys, ['theme']);
    });

    test('a refused write keeps the new id for the tab, not the old one '
        'beside it', () async {
      const other = '433819313354-xyz.apps.googleusercontent.com';
      final full = _RefusingStorage();
      final tab = WebSecureStorageCore(localStorage: full);
      await tab.write(id, value);
      full.refuse = true;
      await tab.write(id, other);
      expect(await tab.read(id), other);
      // A reload must not bring the old id back: the app asks for it again.
      final reloaded = WebSecureStorageCore(localStorage: full);
      expect(await reloaded.read(id), isNull);
      // Once the browser takes writes again, the stored id is current.
      full.refuse = false;
      await tab.write(id, value);
      expect(await tab.read(id), value);
    });
  });
}
