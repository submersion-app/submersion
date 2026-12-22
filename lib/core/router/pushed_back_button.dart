import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/pushed_route.dart';

/// The `AppBar.leading` for a page that can be pushed into a section with a
/// shell of its own, such as a Planning tool opened from a dive.
///
/// go_router builds that shell around the pushed page alone, so the page is
/// the first route in the shell's Navigator and AppBar finds nothing under it
/// to go back to, though the page the diver came from is right there in the
/// router's stack. This arrow goes back as the system Back does: the page's
/// own `PopScope` is asked first, and only then is the shell left.
///
/// Null whenever AppBar's own arrow already does the job (a page with a page
/// under it in its own Navigator) or there is nothing to go back to (a page
/// opened by URL or as a nav shortcut), so AppBar decides as it always does.
Widget? pushedBackButton(BuildContext context) {
  if (isPushedRoute(context) || !isImperativelyPushed(context)) return null;
  return BackButton(
    onPressed: () => GoRouter.of(context).routerDelegate.popRoute(),
  );
}

/// Whether the page holding [context] has a page to go back to: one under it
/// in its own Navigator, or the page it was pushed from in another.
bool canGoBack(BuildContext context) =>
    isPushedRoute(context) || isImperativelyPushed(context);

/// Leaves the page holding [context] for the page under it, without asking
/// its `PopScope` again: for a page whose guard has just asked the diver.
/// Only when [canGoBack].
void goBack(BuildContext context) {
  if (isPushedRoute(context)) {
    Navigator.of(context).pop();
  } else {
    GoRouter.of(context).pop();
  }
}
