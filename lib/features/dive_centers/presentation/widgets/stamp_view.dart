import 'package:flutter/material.dart';
import 'package:jovial_svg/jovial_svg.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('StampView');

/// The stamps already checked, by document: a page rebuilds often and a
/// stamp is up to 64 KB of XML. Invalid documents are remembered too, so
/// one is logged once.
final _checked = <String, StampSvg?>{};
const _checkedCapacity = 16;

/// [source] as a stamp the app may draw, or null when there is none or it
/// is not a document the stamp vectorizer could have written (issue
/// #6013). A stamp can arrive by sync or restore, so this is the only way
/// from a stored stamp to the screen.
StampSvg? drawableStamp(String? source) {
  if (source == null) return null;
  if (_checked.containsKey(source)) {
    final stamp = _checked.remove(source);
    _checked[source] = stamp;
    return stamp;
  }
  final stamp = StampSvg.parse(source);
  if (stamp == null) {
    _log.warning('A stored dive center stamp is not a valid stamp; not drawn');
  }
  _checked[source] = stamp;
  if (_checked.length > _checkedCapacity) _checked.remove(_checked.keys.first);
  return stamp;
}

/// The light page a stamp is shown on, in every theme: ink pressed onto a
/// logbook page, which on a dark card would lose its contrast.
class StampPaper extends StatelessWidget {
  const StampPaper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.stampPaper,
        borderRadius: BorderRadius.circular(Radii.r12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.r12),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s12),
          child: child,
        ),
      ),
    );
  }
}

/// A dive center's stamp on its paper, at most [maxSize] across.
class StampView extends StatelessWidget {
  const StampView({super.key, required this.stamp, this.maxSize = 240});

  final StampSvg stamp;

  /// The largest the stamp's square is drawn; it shrinks on a narrow pane.
  final double maxSize;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: context.l10n.diveCenters_field_stamp,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxSize, maxHeight: maxSize),
        child: AspectRatio(
          aspectRatio: 1,
          child: StampPaper(
            child: ExcludeSemantics(
              child: ScalableImageWidget(
                si: _drawingOf(stamp),
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final _drawings = <String, ScalableImage>{};

ScalableImage _drawingOf(StampSvg stamp) {
  final cached = _drawings.remove(stamp.source);
  final drawing = cached ?? ScalableImage.fromSvgString(stamp.source);
  _drawings[stamp.source] = drawing;
  if (_drawings.length > _checkedCapacity) {
    _drawings.remove(_drawings.keys.first);
  }
  return drawing;
}
