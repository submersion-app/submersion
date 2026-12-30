import 'package:flutter/material.dart';

/// [child] in the room it is given, scrolling when it is taller than that
/// room: a note with a button under it, say, in a window too short for
/// both.
///
/// With room to spare the child gets all of it, so one that centres itself
/// stays centred.
class ScrollWhenShort extends StatelessWidget {
  const ScrollWhenShort({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Nothing to fit into: a parent that scrolls already.
      if (!constraints.hasBoundedHeight) return child;
      return SingleChildScrollView(
        // Never the page's primary scrollable: a list beside it may be.
        primary: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: child,
        ),
      );
    },
  );
}
