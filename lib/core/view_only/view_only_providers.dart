import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';

/// Whether this browser may only show the logbook, for widgets that follow
/// the answer while a browser is being connected.
final viewOnlyProvider = NotifierProvider<ViewOnlyNotifier, bool>(
  ViewOnlyNotifier.new,
);

class ViewOnlyNotifier extends Notifier<bool> {
  @override
  bool build() {
    final mode = ViewOnlyMode.instance;
    void follow() => state = mode.isActive;
    mode.addListener(follow);
    ref.onDispose(() => mode.removeListener(follow));
    return mode.isActive;
  }
}
