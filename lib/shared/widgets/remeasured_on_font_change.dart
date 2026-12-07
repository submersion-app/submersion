import 'package:flutter/widgets.dart';

/// Rebuilds [child] from fresh render objects whenever a font finishes
/// loading (issue #5473).
///
/// Wrap a chip's multi-line label in it. A chip caps its label at a height
/// it measures with a dry layout, and a [Text] answers that from a
/// measurement it keeps until its text changes: a font that arrives later,
/// such as the fallback a web build fetches for the subscript in
/// "O₂ Supply", re-lays the text out but leaves that measurement stale. A
/// line that now mixes two fonts is taller than it was, and a [Column]
/// label overflows the old cap. A new key replaces the child's render
/// objects, so the chip measures the text as it is now drawn.
class RemeasuredOnFontChange extends StatefulWidget {
  final Widget child;

  const RemeasuredOnFontChange({super.key, required this.child});

  @override
  State<RemeasuredOnFontChange> createState() => _RemeasuredOnFontChangeState();
}

class _RemeasuredOnFontChangeState extends State<RemeasuredOnFontChange> {
  int _fontGeneration = 0;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  void _fontsChanged() => setState(() => _fontGeneration++);

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(_fontGeneration), child: widget.child);
}
