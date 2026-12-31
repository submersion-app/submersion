import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_ink_image.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_sheet_saving.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens [builder]'s signature sheet.
Future<void> showSignatureSheet({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Drawing on the signature canvas uses a pan gesture; the sheet's
    // drag-to-dismiss would otherwise win the gesture arena and move the
    // whole sheet instead of drawing. A Cancel button provides dismissal.
    enableDrag: false,
    builder: builder,
  );
}

/// The shell a signature sheet is drawn in: rounded top, handle bar, and
/// room for the keyboard and the system's edges.
class SignatureSheetShell extends StatelessWidget {
  const SignatureSheetShell({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.r20),
        ),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            ExcludeSemantics(
              child: Container(
                margin: const EdgeInsets.only(top: Spacing.s12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(Radii.r2),
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// The step of a signature sheet where [signerName] draws: Done hands the
/// drawing to [onSave] and closes the sheet once it is held, Cancel only
/// closes it.
///
/// Give it a [Flexible] in [SignatureSheetShell]'s column: the pad gives up
/// height on a phone held sideways, so that the buttons stay on the screen.
class SignHereStep extends StatelessWidget {
  const SignHereStep({super.key, required this.signerName, this.onSave});

  final String signerName;

  final SignatureDrawn? onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Title
        Padding(
          padding: const EdgeInsets.all(Spacing.s16),
          child: Text(
            context.l10n.signatures_signHere(signerName),
            style: Theme.of(context).textTheme.titleLarge,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),

        const Divider(height: 1),

        Flexible(child: _SignaturePad(onSave: onSave)),

        const SizedBox(height: Spacing.s16),
      ],
    );
  }
}

/// The drawing pad with its Clear, Cancel and Done, for a signer already
/// named (no name field needed).
class _SignaturePad extends StatefulWidget {
  final SignatureDrawn? onSave;

  const _SignaturePad({this.onSave});

  @override
  State<_SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<_SignaturePad>
    with SignatureSheetSaving {
  /// Its height where the screen has the room.
  static const double _canvasHeight = 200;

  final List<List<Offset>> _strokes = [];
  List<Offset> _currentStroke = [];

  /// Laid-out size of the drawing surface, recorded by the [LayoutBuilder]
  /// that wraps it. The canvas stretches to the sheet width, so it is only
  /// known after layout -- and the strokes mean nothing without it.
  ///
  /// The placeholder is never read: a stroke requires a laid-out canvas, so
  /// the builder has always run by the time a save can happen.
  Size _canvasSize = Size.zero;

  /// Whether anything drawable has been captured. Mirrors what the painter
  /// and the PNG encoder accept, so an enabled button always means there is
  /// a signature to save.
  bool get _hasDrawing => _strokes.isNotEmpty || _currentStroke.length >= 2;

  void _clear() {
    setState(() {
      _strokes.clear();
      _currentStroke = [];
    });
  }

  void _handleSave() {
    if (_strokes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.signatures_error_drawSignature)),
      );
      return;
    }

    saveThenClose(() => widget.onSave?.call(_strokes, _canvasSize));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return holdOpenWhileSaving(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Signature canvas
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
              child: _buildCanvas(context, colorScheme),
            ),
          ),

          const SizedBox(height: Spacing.s8),

          // Helper text
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            child: saveHint(context, context.l10n.signatures_drawSignatureHint),
          ),

          const SizedBox(height: Spacing.s16),

          // Action buttons
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            child: _buildActions(context),
          ),
        ],
      ),
    );
  }

  /// Clear at the start and the others at the end; where one line is too
  /// narrow for the language's words, on two lines at the end.
  Widget _buildActions(BuildContext context) {
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: Spacing.s8,
      overflowSpacing: Spacing.s8,
      children: [
        OutlinedButton.icon(
          onPressed: isSaving || !_hasDrawing ? null : _clear,
          icon: const Icon(Icons.clear),
          label: Text(context.l10n.signatures_action_clear),
        ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(context).pop(),
              child: Text(context.l10n.common_action_cancel),
            ),
            FilledButton.icon(
              onPressed: isSaving || !_hasDrawing ? null : _handleSave,
              icon: const Icon(Icons.check),
              label: Text(context.l10n.signatures_action_done),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCanvas(BuildContext context, ColorScheme colorScheme) {
    return Container(
      height: _canvasHeight,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r12),
        border: Border.all(color: colorScheme.outline.withValues(alpha: 0.5)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Recorded, not applied, and measured HERE rather than around
            // the Container: the border insets this surface by 1px a side,
            // and `details.localPosition` is relative to it. Measuring the
            // outer box would report a canvas 2px larger than the space the
            // strokes actually live in.
            _canvasSize = constraints.biggest;
            return AbsorbPointer(
              absorbing: isSaving,
              child: _buildGestureSurface(context),
            );
          },
        ),
      ),
    );
  }

  Widget _buildGestureSurface(BuildContext context) {
    return Semantics(
      label: context.l10n.signatures_drawSignatureSemantics,
      child: GestureDetector(
        onPanStart: (details) {
          setState(() {
            _currentStroke = [details.localPosition];
          });
        },
        onPanUpdate: (details) {
          setState(() {
            _currentStroke.add(details.localPosition);
          });
        },
        onPanEnd: (details) {
          setState(() {
            // Only strokes with a segment to draw. A plain tap wins the
            // gesture arena uncontested and lands here with a single point,
            // which the painter and the PNG encoder both skip -- so storing
            // it would light up Done and save a blank signature.
            if (_currentStroke.length >= 2) {
              _strokes.add(List.from(_currentStroke));
            }
            _currentStroke = [];
          });
        },
        child: CustomPaint(
          painter: _SignaturePainter(
            strokes: _strokes,
            currentStroke: _currentStroke,
            // The theme's ink, not the stored PNG's black, so the signer
            // can see it on a dark pad (issue #5656).
            strokeColor: signatureInkColor(context),
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

/// Custom painter for signature strokes
class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final List<Offset> currentStroke;

  final Color strokeColor;

  _SignaturePainter({
    required this.strokes,
    required this.currentStroke,
    required this.strokeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = strokeColor
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      _drawStroke(canvas, stroke, paint);
    }

    if (currentStroke.isNotEmpty) {
      _drawStroke(canvas, currentStroke, paint);
    }
  }

  void _drawStroke(Canvas canvas, List<Offset> stroke, Paint paint) {
    if (stroke.length < 2) return;

    final path = Path();
    path.moveTo(stroke.first.dx, stroke.first.dy);

    for (int i = 1; i < stroke.length; i++) {
      path.lineTo(stroke[i].dx, stroke[i].dy);
    }

    canvas.drawPath(path, paint);
  }

  // Always: the stroke lists are the state's own, grown in place as the
  // finger moves, so an identity comparison sees no change mid-stroke. A
  // painter is only built when setState rebuilds the pad.
  @override
  bool shouldRepaint(_SignaturePainter oldDelegate) => true;
}
