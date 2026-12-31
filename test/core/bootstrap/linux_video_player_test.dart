import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/bootstrap/linux_video_player.dart';

void main() {
  test('registers the media_kit player on Linux', () {
    var calls = 0;
    registerLinuxVideoPlayer(linux: true, register: () => calls++);
    expect(calls, 1);
  });

  test('leaves every other platform on its own player', () {
    var calls = 0;
    registerLinuxVideoPlayer(linux: false, register: () => calls++);
    expect(calls, 0);
  });
}
