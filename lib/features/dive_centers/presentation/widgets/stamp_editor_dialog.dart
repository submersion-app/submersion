import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:jovial_svg/jovial_svg.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_vectorizer.dart';
import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_tab_metrics.dart';

/// Traces a stamp photo, as [vectorizeStamp] does.
typedef StampTracer =
    Future<StampVectorOutcome> Function(
      Uint8List photo, {
      double inkAdjust,
      int? inkOverride,
      bool removePaperLines,
    });

/// Shows the stamp editor for a cropped [photo] and returns the stamp's SVG
/// document, or null if the diver cancelled (issue #6013).
///
/// [vectorize] is a test seam replacing the real tracer.
Future<String?> showStampEditorDialog({
  required BuildContext context,
  required Uint8List photo,
  @visibleForTesting StampTracer? vectorize,
}) {
  return showDialog<String?>(
    context: context,
    builder: (_) =>
        StampEditorDialog(photo: photo, vectorize: vectorize ?? vectorizeStamp),
  );
}

/// The inks a diver can choose: the one in the photo, or a stamp pad's.
enum StampInkChoice { photo, black, blue, red, purple }

/// The photo next to its traced stamp, with how much counts as ink and the
/// ink's colour, before the stamp is saved.
///
/// A full-screen dialog, as the crop step before it is: the stamp wants the
/// room, and on a phone the photo and the stamp stack.
class StampEditorDialog extends StatefulWidget {
  const StampEditorDialog({
    super.key,
    required this.photo,
    required this.vectorize,
    this.traceBlocksUi = kIsWeb,
  });

  @visibleForTesting
  static const saveKey = ValueKey('stamp-editor-save');
  @visibleForTesting
  static const inkSliderKey = ValueKey('stamp-editor-ink');
  @visibleForTesting
  static const tracedKey = ValueKey('stamp-editor-traced');
  @visibleForTesting
  static const tracedPaperKey = ValueKey('stamp-editor-traced-paper');
  @visibleForTesting
  static const paperLinesKey = ValueKey('stamp-editor-paper-lines');

  /// How long the ink slider rests before the stamp is traced again, so a
  /// drag traces once rather than at every step.
  static const traceDelay = Duration(milliseconds: 350);

  /// How long a trace that blocks the UI waits after the frame showing it is
  /// busy, so that frame reaches the screen.
  static const paintPause = Duration(milliseconds: 50);

  final Uint8List photo;
  final StampTracer vectorize;

  /// Whether [vectorize] runs on the UI thread, as it does in a browser,
  /// which has no isolates.
  final bool traceBlocksUi;

  @override
  State<StampEditorDialog> createState() => _StampEditorDialogState();
}

class _StampEditorDialogState extends State<StampEditorDialog> {
  /// From this width the photo and the stamp stand side by side.
  static const _sideBySideWidth = 600.0;

  /// The widest the panels grow on a desktop window.
  static const _maxContentWidth = 960.0;

  /// The decode width for the photo preview: the stored crop is 1600 px,
  /// more than any panel draws.
  static const _photoDecodeWidth = 800;

  double _inkAdjust = 0;
  bool _removePaperLines = true;

  /// Whether any trace of this photo found paper lines.
  bool _hasPaperLines = false;
  StampInkChoice _ink = StampInkChoice.photo;
  StampVectorOutcome? _outcome;
  ScalableImage? _drawing;
  bool _busy = true;
  int _generation = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _trace();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _trace() async {
    final generation = ++_generation;
    // Busy from the start, so the first trace needs no setState in initState.
    if (!_busy) setState(() => _busy = true);
    if (widget.traceBlocksUi) {
      // The page stands still for the length of the trace, so show that it is
      // busy first. A newer change makes this trace moot before it starts.
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(StampEditorDialog.paintPause);
      if (!mounted || generation != _generation) return;
    }
    StampVectorOutcome outcome;
    try {
      outcome = await widget.vectorize(
        widget.photo,
        inkAdjust: _inkAdjust,
        removePaperLines: _removePaperLines,
      );
    } on Object {
      outcome = const StampUnreadable();
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _outcome = outcome;
      _hasPaperLines = _hasPaperLines || outcome.paperLines > 0;
      _busy = false;
      _redraw();
    });
  }

  void _onInkAdjust(double value) {
    _debounce?.cancel();
    // Busy from the first move, not only once the trace starts: Save would
    // otherwise return the stamp as it was before. A trace still running
    // belongs to the old setting, so it may not end the wait.
    _generation++;
    setState(() {
      _inkAdjust = value;
      _busy = true;
    });
    _debounce = Timer(StampEditorDialog.traceDelay, _trace);
  }

  void _onRemovePaperLines(bool value) {
    _debounce?.cancel();
    setState(() => _removePaperLines = value);
    _trace();
  }

  void _onInkChoice(StampInkChoice choice) {
    setState(() {
      _ink = choice;
      _redraw();
    });
  }

  /// The traced stamp in the chosen ink, or null when there is none.
  StampSvg? get _stamp {
    final outcome = _outcome;
    if (outcome is! StampVectorized) return null;
    final ink = _inkColour(_ink, outcome.detectedInk);
    return ink == outcome.stamp.inkColor
        ? outcome.stamp
        : outcome.stamp.withInk(ink);
  }

  void _redraw() {
    final stamp = _stamp;
    _drawing = stamp == null ? null : ScalableImage.fromSvgString(stamp.source);
  }

  static int _inkColour(StampInkChoice choice, int detected) =>
      switch (choice) {
        StampInkChoice.photo => detected,
        StampInkChoice.black => AppColors.stampInkBlack.toARGB32(),
        StampInkChoice.blue => AppColors.stampInkBlue.toARGB32(),
        StampInkChoice.red => AppColors.stampInkRed.toARGB32(),
        StampInkChoice.purple => AppColors.stampInkPurple.toARGB32(),
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stamp = _busy ? null : _stamp;

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.diveCenters_stamp_editorTitle),
          leading: TextButton(
            style: AppBarTabColors.of(Theme.of(context)).textButtonStyle,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.common_action_cancel),
          ),
          leadingWidth: 96,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.s16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final photo = _Panel(
                    label: l10n.diveCenters_stamp_photo,
                    child: StampPaper(
                      child: Image.memory(
                        widget.photo,
                        fit: BoxFit.contain,
                        cacheWidth: _photoDecodeWidth,
                      ),
                    ),
                  );
                  final traced = _Panel(
                    label: l10n.diveCenters_stamp_traced,
                    child: _tracedView(context),
                  );
                  final controls = [
                    _inkSlider(context),
                    ..._paperLinesSwitch(context),
                    const SizedBox(height: Spacing.s16),
                    _inkChoices(context),
                  ];
                  if (constraints.maxWidth >= _sideBySideWidth) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: photo),
                            const SizedBox(width: Spacing.s16),
                            Expanded(child: traced),
                          ],
                        ),
                        const SizedBox(height: Spacing.s24),
                        ...controls,
                      ],
                    );
                  }
                  // On a phone the stamp and its controls come first, so the
                  // diver sees the stamp change while moving the slider; the
                  // photo follows to compare against.
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      traced,
                      const SizedBox(height: Spacing.s16),
                      ...controls,
                      const SizedBox(height: Spacing.s24),
                      photo,
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s8,
              Spacing.s16,
              Spacing.s16,
            ),
            child: FilledButton(
              key: StampEditorDialog.saveKey,
              onPressed: stamp == null
                  ? null
                  : () => Navigator.of(context).pop(stamp.source),
              child: Text(l10n.common_action_save),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tracedView(BuildContext context) {
    final outcome = _outcome;
    final drawing = _drawing;
    if (!_busy && outcome != null && outcome is! StampVectorized) {
      return _Failure(message: _failureMessage(context, outcome));
    }
    return StampPaper(
      key: StampEditorDialog.tracedPaperKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (drawing != null)
            ScalableImageWidget(
              key: StampEditorDialog.tracedKey,
              si: drawing,
              fit: BoxFit.contain,
            ),
          if (_busy)
            Center(
              child: Semantics(
                label: context.l10n.diveCenters_stamp_tracing,
                child: const CircularProgressIndicator(),
              ),
            ),
        ],
      ),
    );
  }

  String _failureMessage(BuildContext context, StampVectorOutcome outcome) {
    final l10n = context.l10n;
    return switch (outcome) {
      StampNoInk() => l10n.diveCenters_stamp_error_noInk,
      StampTooComplex() => l10n.diveCenters_stamp_error_tooComplex,
      _ => l10n.diveCenters_stamp_error_unreadable,
    };
  }

  Widget _inkSlider(BuildContext context) {
    final l10n = context.l10n;
    final percent = NumberFormat.percentPattern(
      Localizations.localeOf(context).toString(),
    );
    final textTheme = Theme.of(context).textTheme;
    final slider = Slider(
      key: StampEditorDialog.inkSliderKey,
      value: _inkAdjust,
      min: -1,
      max: 1,
      divisions: 8,
      semanticFormatterCallback: (value) {
        if (value == 0) return l10n.diveCenters_stamp_ink;
        final amount = percent.format(value.abs());
        return value < 0
            ? '${l10n.diveCenters_stamp_inkLighter} $amount'
            : '${l10n.diveCenters_stamp_inkBolder} $amount';
      },
      onChanged: _onInkAdjust,
    );
    final lighter = Text(
      l10n.diveCenters_stamp_inkLighter,
      style: textTheme.bodySmall,
    );
    final bolder = Text(
      l10n.diveCenters_stamp_inkBolder,
      style: textTheme.bodySmall,
      textAlign: TextAlign.end,
    );
    // Beside the slider, labels this large would leave it no room.
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.diveCenters_stamp_ink, style: textTheme.titleSmall),
        if (isLargeText) ...[
          SizedBox(width: double.infinity, child: slider),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: lighter),
              Expanded(child: bolder),
            ],
          ),
        ] else
          Row(
            children: [
              lighter,
              Expanded(child: slider),
              bolder,
            ],
          ),
      ],
    );
  }

  /// The paper lines switch, shown only for a photo with lines on its paper.
  /// Once shown it stays, whatever a later trace comes to: turning it off can
  /// leave more detail than fits, and the diver must be able to turn it back
  /// on.
  List<Widget> _paperLinesSwitch(BuildContext context) {
    if (!_hasPaperLines) return const [];
    final l10n = context.l10n;
    return [
      const SizedBox(height: Spacing.s8),
      SwitchListTile(
        key: StampEditorDialog.paperLinesKey,
        contentPadding: EdgeInsets.zero,
        title: Text(l10n.diveCenters_stamp_paperLines),
        subtitle: Text(l10n.diveCenters_stamp_paperLinesHint),
        value: _removePaperLines,
        onChanged: _busy ? null : _onRemovePaperLines,
      ),
    ];
  }

  Widget _inkChoices(BuildContext context) {
    final l10n = context.l10n;
    final detected = switch (_outcome) {
      StampVectorized(:final detectedInk) => detectedInk,
      _ => null,
    };
    String label(StampInkChoice choice) => switch (choice) {
      StampInkChoice.photo => l10n.diveCenters_stamp_color_photo,
      StampInkChoice.black => l10n.diveCenters_stamp_color_black,
      StampInkChoice.blue => l10n.diveCenters_stamp_color_blue,
      StampInkChoice.red => l10n.diveCenters_stamp_color_red,
      StampInkChoice.purple => l10n.diveCenters_stamp_color_purple,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.diveCenters_stamp_color,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: Spacing.s8),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            for (final choice in StampInkChoice.values)
              ChoiceChip(
                avatar: (choice == StampInkChoice.photo && detected == null)
                    ? null
                    : _InkDot(color: Color(_inkColour(choice, detected ?? 0))),
                label: Text(label(choice)),
                selected: _ink == choice,
                onSelected: (_) => _onInkChoice(choice),
              ),
          ],
        ),
      ],
    );
  }
}

/// A labelled square panel.
class _Panel extends StatelessWidget {
  const _Panel({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: Spacing.s8),
        AspectRatio(aspectRatio: 1, child: child),
      ],
    );
  }
}

/// Why there is no stamp to save: an icon and the reason, on the theme's
/// error container.
class _Failure extends StatelessWidget {
  const _Failure({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Center(
        // Scrolls when large text makes the reason longer than its panel.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Spacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: colors.onErrorContainer),
              const SizedBox(height: Spacing.s8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A swatch of an ink, ringed so a light ink still shows on the chip.
class _InkDot extends StatelessWidget {
  const _InkDot({required this.color});

  /// The swatch's diameter, the size of a chip avatar's icon.
  static const _size = 18.0;

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
    );
  }
}
