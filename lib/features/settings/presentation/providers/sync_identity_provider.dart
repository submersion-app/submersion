import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

/// Which sync this device is on, for work that must wait for a pull of
/// that sync before it writes (issue #5218): the catalogue catch-ups.
///
/// Null while it is not known yet: the last provider is still being
/// restored at launch, or the sync account is being read. Empty with sync
/// off. Otherwise the provider and the account, so another account on the
/// same provider is another sync.
final syncIdentityProvider = Provider<String?>((ref) {
  if (ref.watch(restoreLastProviderProvider).isLoading) return null;
  if (!ref.watch(isSyncEnabledProvider)) return '';
  final account = ref.watch(selectedSyncAccountProvider);
  if (account.isLoading) return null;
  final type = ref.watch(selectedCloudProviderTypeProvider);
  return '${type?.name}|${account.value?.id ?? ''}';
});
