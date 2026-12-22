import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';

void main() {
  Future<OfflineCopiesPolicies> fresh([
    Map<String, Object> values = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(values);
    return OfflineCopiesPolicies(prefs: await SharedPreferences.getInstance());
  }

  test('everything is off until the diver turns it on', () async {
    final policies = await fresh();

    expect(await policies.keepVideos(), isFalse);
    expect(await policies.keepPhotos(), isFalse);
    expect(await policies.useCellular(), isFalse);
  });

  test('setters round-trip under the documented keys', () async {
    final policies = await fresh();

    await policies.setKeepVideos(true);
    await policies.setKeepPhotos(true);
    await policies.setUseCellular(true);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('media_keep_videos'), isTrue);
    expect(prefs.getBool('media_keep_photos'), isTrue);
    expect(prefs.getBool('media_keep_on_cellular'), isTrue);
    expect(await policies.keepVideos(), isTrue);
    expect(await policies.keepPhotos(), isTrue);
    expect(await policies.useCellular(), isTrue);
  });
}
