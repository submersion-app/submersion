import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/settings/presentation/providers/sync_identity_provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

/// Which sync the device is on, as the catalogue catch-ups read it (issue
/// #5218).
ConnectedAccount _account(String id) => ConnectedAccount(
  id: id,
  kind: AccountKind.s3,
  label: 'bucket $id',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  ProviderContainer container({
    Future<void> Function()? restore,
    bool syncOn = true,
    Future<ConnectedAccount?> Function()? account,
  }) {
    final c = ProviderContainer(
      overrides: [
        restoreLastProviderProvider.overrideWith(
          (ref) => restore?.call() ?? Future.value(),
        ),
        isSyncEnabledProvider.overrideWith((ref) => syncOn),
        selectedCloudProviderTypeProvider.overrideWith(
          (ref) => CloudProviderType.s3,
        ),
        selectedSyncAccountProvider.overrideWith(
          (ref) => account?.call() ?? Future.value(_account('a')),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// The identity once the inputs that answer have answered.
  Future<String?> identity(ProviderContainer c) async {
    c.listen(syncIdentityProvider, (_, _) {});
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return c.read(syncIdentityProvider);
  }

  test('unknown while the last provider is being restored', () async {
    final c = container(restore: () => Completer<void>().future);
    expect(await identity(c), isNull);
  });

  test('empty with sync off', () async {
    expect(await identity(container(syncOn: false)), '');
  });

  test('unknown while the account is being read', () async {
    final c = container(account: () => Completer<ConnectedAccount?>().future);
    expect(await identity(c), isNull);
  });

  test('another account on the same provider is another sync', () async {
    final a = await identity(container());
    final b = await identity(
      container(account: () => Future.value(_account('b'))),
    );
    expect(a, 's3|a');
    expect(b, 's3|b');
  });
}
