import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A species description folded to about its first three lines, with Show
/// more when it is longer (issue #5905).
///
/// Whether it folds is decided by [child] as drawn, not by [text]: Markdown
/// draws headings, paragraph gaps and links at sizes the raw text does not
/// have. The folded edge fades out, so a line the fold passes through never
/// reads as cut.
class SpeciesDescriptionFold extends StatefulWidget {
  const SpeciesDescriptionFold({
    super.key,
    required this.text,
    required this.child,
  });

  /// The description [child] draws. Empty draws nothing to fold.
  final String text;
  final Widget child;

  /// The lines of body text shown while folded.
  static const foldedLines = 3;

  @override
  State<SpeciesDescriptionFold> createState() => _SpeciesDescriptionFoldState();
}

class _SpeciesDescriptionFoldState extends State<SpeciesDescriptionFold> {
  bool _open = false;

  /// The child's height as drawn, once it has been laid out.
  double? _childHeight;

  /// How far up the folded box the fade starts, as a fraction of its height.
  static const _fadeStart = 0.6;

  /// The height of [SpeciesDescriptionFold.foldedLines] lines of body text.
  double _foldedHeight(BuildContext context) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.bodyMedium);
    final painter = TextPainter(
      text: TextSpan(
        text: List.filled(SpeciesDescriptionFold.foldedLines, 'A').join('\n'),
        style: style,
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  void _onChildHeight(double height) {
    if (!mounted || height == _childHeight) return;
    setState(() => _childHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) return widget.child;
    final l10n = context.l10n;
    final folded = _foldedHeight(context);
    final childHeight = _childHeight;
    final folds = childHeight != null && childHeight > folded + 1;
    final measured = _ReportHeight(
      onHeight: _onChildHeight,
      child: widget.child,
    );
    if (_open) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [measured, _toggle(l10n)],
      );
    }
    // Laid out at its full height inside a box no taller than the fold, so
    // its own height is known while only the fold shows. Not a scroll view:
    // on a desktop that would bring a scrollbar for a box that never
    // scrolls.
    final clipped = ConstrainedBox(
      constraints: BoxConstraints(maxHeight: folded),
      child: UnconstrainedBox(
        constrainedAxis: Axis.horizontal,
        alignment: AlignmentDirectional.topStart,
        clipBehavior: Clip.hardEdge,
        child: measured,
      ),
    );
    if (!folds) return clipped;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [_fadeStart, 1],
            colors: [Colors.black, Colors.transparent],
          ).createShader(bounds),
          child: clipped,
        ),
        _toggle(l10n),
      ],
    );
  }

  Widget _toggle(AppLocalizations l10n) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: TextButton(
      key: const ValueKey('species_description_toggle'),
      onPressed: () => setState(() => _open = !_open),
      child: Text(
        _open
            ? l10n.marineLife_speciesDetail_descriptionLess
            : l10n.marineLife_speciesDetail_descriptionMore,
      ),
    ),
  );
}

/// Reports its child's laid-out height after each layout that changes it.
class _ReportHeight extends SingleChildRenderObjectWidget {
  const _ReportHeight({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReportHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReportHeight renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _reported) return;
    _reported = height;
    // Not during layout: the state it reaches rebuilds.
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(height));
  }
}
