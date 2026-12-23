import 'package:go_router/go_router.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Shows the dive [lastDive] finds, or the dive list when there is none.
///
/// Pushed, so back returns to what the diver was doing, with anything half
/// typed still there. Asking again for the dive in front does nothing.
Future<void> openLastDive({
  required GoRouter router,
  required Future<Dive?> Function() lastDive,
}) async {
  final dive = await lastDive();
  if (dive == null) {
    router.go('/dives');
    return;
  }
  final location = '/dives/${dive.id}';
  final onScreen = router.routerDelegate.currentConfiguration;
  if (onScreen.isNotEmpty && onScreen.last.matchedLocation == location) return;
  // Not awaited: the push completes when the diver leaves the page.
  router.push(location).ignore();
}
