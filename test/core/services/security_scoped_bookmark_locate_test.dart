import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/security_scoped_bookmark_service.dart';

/// Pins the method name and argument the Swift handler answers to.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.submersion/security_scoped_bookmark');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final bookmark = Uint8List.fromList([1, 2, 3]);

  late List<MethodCall> calls;
  late Object? Function() reply;

  setUp(() {
    calls = [];
    reply = () => null;
    SecurityScopedBookmarkService.debugSupportedOverride = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply();
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      SecurityScopedBookmarkService.debugSupportedOverride = null;
    });
  });

  test('locateBookmark returns where the bookmark leads, and starts no '
      'access', () async {
    reply = () => '/moved/folder';
    expect(
      await SecurityScopedBookmarkService.locateBookmark(bookmark),
      '/moved/folder',
    );
    expect(calls.single.method, 'locateBookmark');
    expect(calls.single.arguments, {'bookmarkData': bookmark});
  });

  test('locateBookmark is null when the bookmark leads nowhere or the look-up '
      'fails', () async {
    expect(
      await SecurityScopedBookmarkService.locateBookmark(bookmark),
      isNull,
    );
    reply = () => throw PlatformException(code: 'INVALID_ARGS');
    expect(
      await SecurityScopedBookmarkService.locateBookmark(bookmark),
      isNull,
    );
  });

  test('locateBookmark asks nothing where there are no bookmarks', () async {
    SecurityScopedBookmarkService.debugSupportedOverride = false;
    expect(
      await SecurityScopedBookmarkService.locateBookmark(bookmark),
      isNull,
    );
    expect(calls, isEmpty);
  });
}
