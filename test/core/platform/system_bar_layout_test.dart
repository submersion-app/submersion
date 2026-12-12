import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/system_bar_layout.dart';
import 'package:submersion/core/providers/provider.dart';

const _channel = MethodChannel('app.submersion/system_bar_layout');

void main() {
  testWidgets(
    'uses the responsive fallback without opening a channel on Android',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      var listened = false;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        listened = true;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final container = ProviderContainer.test();
      final stream = container.listen(systemBarLayoutProvider, (_, _) {});
      await tester.pump();

      expect(stream.read().requireValue, isNull);
      expect(listened, isFalse);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'reads UIKit bar changes and clears the layout on a channel error',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final container = ProviderContainer.test();
      final stream = container.listen(systemBarLayoutProvider, (_, _) {});
      await tester.pump();
      expect(calls, ['listen']);

      Future<void> emit(Object? value) async {
        await messenger.handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeSuccessEnvelope(value),
          null,
        );
        await tester.pump();
      }

      await emit({'edge': 'right', 'top': 136, 'bottom': 34.5, 'width': 72});
      final layout = stream.read().requireValue!;
      expect(layout.edge, 'right');
      expect(layout.top, 136.0);
      expect(layout.bottom, 34.5);
      expect(layout.width, 72.0);
      expect(layout.isVertical, isTrue);

      await emit(null);
      expect(stream.read().requireValue, isNull);

      await emit({
        'edge': 'horizontal',
        'top': 47.0,
        'bottom': 34,
        'width': 44,
      });
      expect(stream.read().requireValue!.isVertical, isFalse);

      await messenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeErrorEnvelope(code: 'layout_unavailable'),
        null,
      );
      await tester.pump();
      expect(stream.read().requireValue, isNull);
      expect(calls, ['listen', 'cancel']);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );
}
