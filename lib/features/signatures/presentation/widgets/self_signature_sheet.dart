import 'package:flutter/material.dart';

import 'package:submersion/features/signatures/presentation/widgets/signature_pad.dart';

/// Lets the diver sign their own dive (issue #6303): the drawing pad at
/// once, with no one to hand the device to.
Future<void> showSelfSignatureSheet({
  required BuildContext context,
  required String signerName,
  required void Function(List<List<Offset>> strokes, Size canvasSize) onSave,
}) {
  return showSignatureSheet(
    context: context,
    builder: (context) => SignatureSheetShell(
      children: [SignHereStep(signerName: signerName, onSave: onSave)],
    ),
  );
}
