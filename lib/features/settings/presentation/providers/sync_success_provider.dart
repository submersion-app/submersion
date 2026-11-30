import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

/// Whether the last sync on this device completed (issue #5218). Turns true
/// each time a sync, manual or automatic, finishes with its pull done; a
/// listener that waits for a completed pull in this session watches it turn
/// true.
final syncSucceededProvider = Provider<bool>(
  (ref) => ref.watch(
    syncStateProvider.select((state) => state.status == SyncStatus.success),
  ),
);
