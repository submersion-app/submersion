import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/services/buddy_card_codec.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/passport_link_dispatcher.dart';
import 'package:submersion/features/gear_passports/domain/services/tag_link_codec.dart';
import 'package:submersion/features/safety/presentation/services/no_fly_link_dispatcher.dart';

class _FakeSource implements IncomingLinkSource {
  final controller = StreamController<String>.broadcast(sync: true);
  @override
  Stream<String> get links => controller.stream;
}

void main() {
  late _FakeSource source;
  late NoFlyLinkDispatcher dispatcher;
  late int opened;

  setUp(() {
    source = _FakeSource();
    opened = 0;
    dispatcher = NoFlyLinkDispatcher(source: source, open: () => opened++)
      ..start();
    addTearDown(() async {
      await dispatcher.dispose();
      await source.controller.close();
    });
  });

  test('opens the page for its own link and no other', () {
    dispatcher.setReady(true);
    source.controller
      ..add(kNoFlyLink)
      ..add('submersion://no-fly-zone')
      ..add('submersion://c?v=1')
      ..add('https://submersion.app/b#x');

    expect(opened, 1);
  });

  test('a link that opened the app waits until it can show the page', () {
    source.controller.add(kNoFlyLink);
    expect(opened, 0);

    dispatcher
      ..setReady(true)
      ..setReady(true);
    expect(opened, 1);
  });

  test('is not taken for a tag or a buddy card', () {
    expect(TagLinkCodec.isTagLink(kNoFlyLink), isFalse);
    expect(BuddyCardCodec.isCardLink(kNoFlyLink), isFalse);
  });

  test('keeps listening after a link that could not be read', () {
    dispatcher.setReady(true);
    source.controller
      ..addError(const FormatException('no link'))
      ..add(kNoFlyLink);

    expect(opened, 1);
  });

  test('goes quiet once disposed', () async {
    dispatcher.setReady(true);
    await dispatcher.dispose();
    source.controller.add(kNoFlyLink);

    expect(opened, 0);
  });
}
