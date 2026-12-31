import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/ble_chunker.dart';
import 'package:submersion/core/services/nearby/nearby_frame.dart';
import 'package:submersion/core/services/nearby/nearby_hello.dart';

void main() {
  group('the start of a hello', () {
    Uint8List frame(NearbyMessageType type, String body) =>
        FrameEncoder.encode(type, Uint8List.fromList(utf8.encode(body)));

    test('is the first Bluetooth write of every session, and no later '
        'one', () {
      for (final intent in NearbyIntent.values) {
        final hello = FrameEncoder.encode(
          NearbyMessageType.hello,
          NearbyHello(
            protocolVersion: NearbyHello.versionFor(intent),
            intent: intent,
            commitment: Uint8List(32),
            tags: List.filled(8, Uint8List(8)),
          ).toBytes(),
        );
        for (final mtu in const [23, 247, 517]) {
          final [first, ...rest] = BleChunker.split(hello, mtu);
          expect(NearbyHello.startsIn(first), isTrue, reason: '$intent $mtu');
          expect(rest.where(NearbyHello.startsIn), isEmpty);
        }
      }
    });

    test('is not another frame, nor a write too short to tell', () {
      const body = '{"v":1}';
      expect(NearbyHello.startsIn(frame(NearbyMessageType.hello, body)), true);
      for (final other in [
        frame(NearbyMessageType.identity, body),
        frame(NearbyMessageType.hello, '{"w":1}'),
        frame(NearbyMessageType.hello, '{"v'),
        Uint8List(20),
        Uint8List(0),
      ]) {
        expect(NearbyHello.startsIn(other), isFalse, reason: '$other');
      }
    });
  });
}
