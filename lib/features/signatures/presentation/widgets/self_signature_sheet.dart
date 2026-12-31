import 'package:flutter/material.dart';

import 'package:submersion/features/signatures/presentation/widgets/signature_pad.dart';
import 'package:submersion/features/signatures/presentation/widgets/signature_sheet_saving.dart';

/// Lets the diver sign their own dive (issue #6303): the drawing pad at
/// once, with no one to hand the device to.
Future<void> showSelfSignatureSheet({
  required BuildContext context,
  required String signerName,
  required SignatureDrawn onSave,
}) {
  return showSignatureSheet(
    context: context,
    builder: (context) => SignatureSheetShell(
      children: [
        Flexible(
          child: SignHereStep(signerName: signerName, onSave: onSave),
        ),
      ],
    ),
  );
}
