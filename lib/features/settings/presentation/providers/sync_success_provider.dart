import 'package:submersion/core/providers/provider.dart';

/// The syncs run on this device in this session (issue #5218): how many
/// started, and how many completed with their pull done, whether or not
/// they found conflicts. Reading the sync state at launch counts neither.
/// A listener that must wait for a pull of the sync the device is on, such
/// as the catalogue catch-ups, notes which sync it was on when a run
/// started and credits the pull to that sync when the run completes.
typedef SyncRuns = ({int started, int completed});

final syncRunsProvider = StateProvider<SyncRuns>(
  (ref) => (started: 0, completed: 0),
);
