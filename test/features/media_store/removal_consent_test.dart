import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';

/// The agreement a storage check needs before it removes a copy on its own
/// (issue #5815).
void main() {
  late RemovalConsent consent;
  final at = DateTime(2026, 7, 1, 10);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    consent = RemovalConsent();
  });

  test('holds for the store it was given for', () async {
    expect(await consent.grantedAt('s1'), isNull);
    await consent.grant('s1', at);
    expect(await consent.grantedAt('s1'), at);
    expect(await consent.grantedAt('s2'), isNull);
  });

  test('a later one replaces it, and it can be taken back', () async {
    await consent.grant('s1', at);
    await consent.grant('s2', at);
    expect(await consent.grantedAt('s1'), isNull);
    await consent.revoke();
    expect(await consent.grantedAt('s2'), isNull);
  });
}
