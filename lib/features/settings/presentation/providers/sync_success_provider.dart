import 'package:submersion/core/providers/provider.dart';

/// How many syncs have completed on this device in this session, their
/// pull done, whether or not they found conflicts (issue #5218). Reading
/// the sync state at launch does not count. A listener that must wait for
/// a completed pull, such as the catalogue catch-ups, watches it go up.
final syncPullsCompletedProvider = StateProvider<int>((ref) => 0);
