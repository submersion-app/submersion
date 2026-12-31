import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:submersion/shared/services/file_share_handler.dart';

/// A share plugin holding one launch share, whose [reset] can be made to
/// fail the way a platform channel call can.
class _LaunchSharePlugin extends ReceiveSharingIntent {
  _LaunchSharePlugin(this._initial, {this.resetFails = false});

  final List<SharedMediaFile> _initial;
  final bool resetFails;
  int resets = 0;
  final events = StreamController<List<SharedMediaFile>>.broadcast(sync: true);
  Completer<void>? launchGate;

  @override
  Future<List<SharedMediaFile>> getInitialMedia() async {
    await launchGate?.future;
    return _initial;
  }

  @override
  Stream<List<SharedMediaFile>> getMediaStream() => events.stream;

  @override
  Future<dynamic> reset() async {
    resets++;
    if (resetFails) throw StateError('channel gone');
  }
}

void main() {
  late Directory dir;
  late SharedMediaFile launchShare;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final original = ReceiveSharingIntent.instance;
    addTearDown(() {
      ReceiveSharingIntent.instance = original;
      debugDefaultTargetPlatformOverride = null;
    });
    dir = Directory.systemTemp.createTempSync('launch_share_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'dive.uddf'))
      ..writeAsStringSync('<uddf/>');
    launchShare = SharedMediaFile(path: file.path, type: SharedMediaType.file);
  });

  /// Initializes a handler against [plugin] and returns the names of the
  /// files it was handed once the launch share has been processed.
  Future<List<String>> receiveLaunchShare(_LaunchSharePlugin plugin) async {
    ReceiveSharingIntent.instance = plugin;
    final received = Completer<List<String>>();
    final handler = FileShareHandler(
      onFileReceived: (Uint8List bytes, String name) async =>
          received.complete([name]),
      onError: received.completeError,
    );
    addTearDown(handler.dispose);
    handler.initialize();
    return received.future.timeout(const Duration(seconds: 5));
  }

  test(
    'iOS launch echo is coalesced, a new share at the same path still opens',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final file = File(p.join(dir.path, 'trip.subplan'))
        ..writeAsStringSync('{}');
      SharedMediaFile event() =>
          SharedMediaFile(path: file.path, type: SharedMediaType.file);
      final plugin = _LaunchSharePlugin([event()])
        ..launchGate = Completer<void>();
      ReceiveSharingIntent.instance = plugin;
      final delivered = <String>[];
      final first = Completer<void>();
      final second = Completer<void>();
      final handler = FileShareHandler(
        onFileReceived: (bytes, name) async {
          delivered.add(name);
          (delivered.length == 1 ? first : second).complete();
        },
      );
      addTearDown(handler.dispose);
      handler.initialize();
      plugin.events.add([event()]);
      await first.future.timeout(const Duration(seconds: 5));
      plugin.launchGate!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(plugin.resets, 1);
      plugin.events.add([event()]);
      await second.future.timeout(const Duration(seconds: 5));
      await plugin.events.close();
      expect(delivered, ['trip.subplan', 'trip.subplan']);
    },
  );

  test(
    'a share stream error is reported without losing the next document',
    () async {
      final plugin = _LaunchSharePlugin([]);
      ReceiveSharingIntent.instance = plugin;
      final errors = <Object>[];
      final received = Completer<String>();
      final handler = FileShareHandler(
        onError: errors.add,
        onFileReceived: (bytes, name) async => received.complete(name),
      );
      addTearDown(handler.dispose);
      handler.initialize();
      final error = StateError('stream interrupted');
      plugin.events.addError(error);
      plugin.events.add([launchShare]);
      expect(
        await received.future.timeout(const Duration(seconds: 5)),
        'dive.uddf',
      );
      expect(errors, [error]);
      await plugin.events.close();
    },
  );

  test('takes the launch share once, so a later app root is not handed it '
      'again', () async {
    final plugin = _LaunchSharePlugin([launchShare]);

    expect(await receiveLaunchShare(plugin), ['dive.uddf']);
    expect(plugin.resets, 1);
  });

  test('still opens the launch share when the plugin cannot reset', () async {
    final plugin = _LaunchSharePlugin([launchShare], resetFails: true);

    expect(await receiveLaunchShare(plugin), ['dive.uddf']);
    expect(plugin.resets, 1);
  });

  test(
    'leaves the plugin alone when the app was not launched by a share',
    () async {
      final plugin = _LaunchSharePlugin(const []);
      ReceiveSharingIntent.instance = plugin;
      final handler = FileShareHandler(onFileReceived: (_, _) async {});
      addTearDown(handler.dispose);

      handler.initialize();
      await pumpEventQueue();

      expect(plugin.resets, 0);
    },
  );
}
