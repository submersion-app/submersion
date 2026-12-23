import 'dart:async';

import 'package:flutter/widgets.dart';

/// How long touches are ignored after what is on screen changes under the
/// diver's finger (issue #6052). A wet or gloved finger often registers
/// twice, a fraction of a second apart; a deliberate next tap comes later
/// than this.
const Duration kDiveDayTapGuard = Duration(milliseconds: 600);

/// Ignores touches on [child] for [kDiveDayTapGuard] after [token] changes.
///
/// Dive day draws each step's big button in the same place, and each
/// debrief question's tiles, Back and Skip in the same places, so that the
/// next tap needs no aiming. That also means the second half of a double
/// tap would land on the control that has just appeared: Surfaced, a moment
/// after Entered water. Nothing is guarded when the child first appears,
/// only when [token] moves on.
class DiveDayTapGuard extends StatefulWidget {
  const DiveDayTapGuard({super.key, required this.token, required this.child});

  /// What is showing: the page's step, the debrief's question.
  final Object? token;
  final Widget child;

  @override
  State<DiveDayTapGuard> createState() => _DiveDayTapGuardState();
}

class _DiveDayTapGuardState extends State<DiveDayTapGuard> {
  Timer? _settling;

  @override
  void didUpdateWidget(DiveDayTapGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token == oldWidget.token) return;
    _settling?.cancel();
    _settling = Timer(kDiveDayTapGuard, () {
      if (mounted) setState(() => _settling = null);
    });
  }

  @override
  void dispose() {
    _settling?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(ignoring: _settling != null, child: widget.child);
}
