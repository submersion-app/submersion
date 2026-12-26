import 'package:flutter/widgets.dart';

import 'package:submersion/core/services/screen_awake.dart';

/// Keeps the screen on for as long as [child] is in view: for work the diver
/// watches and that a phone locking itself would cut short, such as a long
/// download. Not while another page covers it.
class KeepsScreenOn extends StatefulWidget {
  const KeepsScreenOn({super.key, required this.child});

  final Widget child;

  @override
  State<KeepsScreenOn> createState() => _KeepsScreenOnState();
}

class _KeepsScreenOnState extends State<KeepsScreenOn> {
  ScreenAwakeHold? _hold;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off for a page under another one.
    if (TickerMode.valuesOf(context).enabled) {
      _hold ??= ScreenAwake.acquire();
    } else {
      _letGo();
    }
  }

  void _letGo() {
    _hold?.release();
    _hold = null;
  }

  @override
  void dispose() {
    _letGo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
