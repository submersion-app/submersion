import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/security_scoped_bookmark_service.dart';

/// Issue #5502: a database folder bookmark that resolves stale (the folder
/// moved, or an OS upgrade aged it) is re-created from the resolved folder
/// and stored, as the backup folder's already is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.submersion/security_scoped_bookmark');
  const storedKey = 'db_security_bookmark';
  final oldBookmark = base64Encode([1, 2, 3]);

  /// Calls the service sent down the channel, as `method:path`.
  late List<String> calls;

  /// Answers a resolve as [stale], and a create with [fresh] (null: fails),
  /// or with something that is not a bookmark at all when [createGarbled].
  Future<DatabaseLocationService> serviceWith({
    required bool stale,
    Uint8List? fresh,
    bool createGarbled = false,
  }) async {
    SecurityScopedBookmarkService.debugSupportedOverride = true;
    addTearDown(
      () => SecurityScopedBookmarkService.debugSupportedOverride = null,
    );
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments;
          final path = args is Map ? args['path'] : null;
          calls.add('${call.method}:${path ?? ''}');
          switch (call.method) {
            case 'resolveBookmark':
              return <Object?, Object?>{
                'path': '/Users/diver/Moved/Submersion',
                'isStale': stale,
              };
            case 'createBookmark':
              if (createGarbled) return 'not a bookmark';
              if (fresh == null) {
                throw PlatformException(code: 'BOOKMARK_FAILED');
              }
              return fresh;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    SharedPreferences.setMockInitialValues({storedKey: oldBookmark});
    return DatabaseLocationService(await SharedPreferences.getInstance());
  }

  Future<String?> stored() async =>
      (await SharedPreferences.getInstance()).getString(storedKey);

  test('a stale bookmark is re-created from the folder it found', () async {
    final service = await serviceWith(
      stale: true,
      fresh: Uint8List.fromList([7, 8, 9]),
    );
    expect(
      await service.resolveStoredBookmark(),
      '/Users/diver/Moved/Submersion',
    );
    expect(calls, contains('createBookmark:/Users/diver/Moved/Submersion'));
    expect(await stored(), base64Encode([7, 8, 9]));
  });

  test('a bookmark that is not stale is left as it is', () async {
    final service = await serviceWith(stale: false);
    await service.resolveStoredBookmark();
    expect(calls.where((c) => c.startsWith('createBookmark')), isEmpty);
    expect(await stored(), oldBookmark);
  });

  test('a refresh that throws keeps the working bookmark and folder', () async {
    // An answer that is not a bookmark fails the cast, which is no
    // PlatformException, so it reaches the caller as a throw.
    final service = await serviceWith(stale: true, createGarbled: true);
    expect(
      await service.resolveStoredBookmark(),
      '/Users/diver/Moved/Submersion',
    );
    expect(await stored(), oldBookmark);
  });

  test('a refresh that fails keeps the working bookmark and folder', () async {
    final service = await serviceWith(stale: true);
    expect(
      await service.resolveStoredBookmark(),
      '/Users/diver/Moved/Submersion',
    );
    expect(await stored(), oldBookmark);
  });
}
