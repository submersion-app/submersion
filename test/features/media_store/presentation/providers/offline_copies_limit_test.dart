import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';

const _gib = 1024 * 1024 * 1024;

/// Records what the limit asks of the keeper.
class _FakeKeeper implements OfflineCopiesKeeper {
  final calls = <String>[];

  @override
  Future<void> reconcile() async => calls.add('reconcile');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The storage limit on offline copies (issue #5443, the diver's follow-up).
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('OfflineCopiesPolicies', () {
    test('there is no limit until one is set', () async {
      expect(await OfflineCopiesPolicies(prefs: prefs).limitBytes(), isNull);
    });

    test('a limit is saved, and clearing it removes it', () async {
      final policies = OfflineCopiesPolicies(prefs: prefs);

      await policies.setLimitBytes(10 * _gib);
      expect(await policies.limitBytes(), 10 * _gib);
      expect(prefs.getInt('media_keep_limit_bytes'), 10 * _gib);

      await policies.setLimitBytes(null);
      expect(await policies.limitBytes(), isNull);
      expect(prefs.containsKey('media_keep_limit_bytes'), isFalse);
    });

    test('a stored limit that is not positive reads as none', () async {
      await prefs.setInt('media_keep_limit_bytes', 0);

      expect(await OfflineCopiesPolicies(prefs: prefs).limitBytes(), isNull);
    });
  });

  group('offlineCopiesLimitProvider', () {
    late _FakeKeeper keeper;

    ProviderContainer container() {
      keeper = _FakeKeeper();
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('loads the saved limit', () async {
      await prefs.setInt('media_keep_limit_bytes', 25 * _gib);

      final c = container();

      expect(await c.read(offlineCopiesLimitProvider.future), 25 * _gib);
    });

    test('setting a limit saves it and reconciles', () async {
      final c = container();
      await c.read(offlineCopiesLimitProvider.future);

      await c.read(offlineCopiesLimitProvider.notifier).set(5 * _gib);

      expect(prefs.getInt('media_keep_limit_bytes'), 5 * _gib);
      expect(c.read(offlineCopiesLimitProvider).value, 5 * _gib);
      expect(keeper.calls, ['reconcile']);
    });

    test('removing the limit saves no limit', () async {
      await prefs.setInt('media_keep_limit_bytes', 25 * _gib);
      final c = container();
      await c.read(offlineCopiesLimitProvider.future);

      await c.read(offlineCopiesLimitProvider.notifier).set(null);

      expect(prefs.containsKey('media_keep_limit_bytes'), isFalse);
      expect(c.read(offlineCopiesLimitProvider).value, isNull);
    });
  });
}
