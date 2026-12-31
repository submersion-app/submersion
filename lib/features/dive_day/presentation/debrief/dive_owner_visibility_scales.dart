import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The visibility scales of the diver who owns a dive, when that is not the
/// diver the app is showing (issue #6052): a dive left open by one diver can
/// be surfaced, and so debriefed, after switching to another. Its bands
/// stand for its owner's metres, not the active diver's.
///
/// A diver with no settings stored reads on the defaults, as they would
/// when active.
// no-tick: lives for one debrief question; a diver's scales change only in
// their own settings, which cannot be open over the debrief.
final diveOwnerVisibilityScalesProvider = FutureProvider.autoDispose
    .family<VisibilityScales, String>((ref, diverId) async {
      final stored = await ref
          .watch(diverSettingsRepositoryProvider)
          .getSettingsForDiver(diverId);
      return (stored ?? const AppSettings()).visibilityScales;
    });
