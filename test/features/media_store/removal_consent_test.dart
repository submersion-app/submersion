import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';

/// The agreement every removal of a full copy needs (issue #5815).
void main() {
  late RemovalConsent consent;
  final at = DateTime(2026, 7, 1, 10);
  final switchedAt = DateTime(2026, 7, 1, 9);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    consent = RemovalConsent();
  });

  test('holds for the store it was given for', () async {
    expect(await consent.grantedAt('s1', switchedAt: switchedAt), isNull);
    await consent.grant('s1', at, switchedAt: switchedAt);
    expect(await consent.grantedAt('s1', switchedAt: switchedAt), at);
    expect(await consent.grantedAt('s2', switchedAt: switchedAt), isNull);
  });

  test('a later one replaces it, and it can be taken back', () async {
    await consent.grant('s1', at, switchedAt: switchedAt);
    await consent.grant('s2', at, switchedAt: switchedAt);
    expect(await consent.grantedAt('s1', switchedAt: switchedAt), isNull);
    await consent.revoke();
    expect(await consent.grantedAt('s2', switchedAt: switchedAt), isNull);
  });

  // The device that changed the switch since may have a slow clock.
  test('ends with any other change of the switch, earlier or later', () async {
    await consent.grant('s1', at, switchedAt: switchedAt);
    for (final change in [
      switchedAt.add(const Duration(days: 1)),
      switchedAt.subtract(const Duration(days: 1)),
      null,
    ]) {
      expect(await consent.grantedAt('s1', switchedAt: change), isNull);
    }
  });

  test('one that names no change of the switch is none', () async {
    SharedPreferences.setMockInitialValues({
      RemovalConsent.storeIdKey: 's1',
      RemovalConsent.grantedAtKey: at.millisecondsSinceEpoch,
    });
    expect(
      await RemovalConsent().grantedAt('s1', switchedAt: switchedAt),
      isNull,
    );
    expect(await RemovalConsent().grantedAt('s1', switchedAt: null), isNull);
  });
}
