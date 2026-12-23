import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Says that a report is on its way, above a form that takes no input
/// meanwhile.
class ReportSendingBar extends StatelessWidget {
  const ReportSendingBar({super.key});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Semantics(
          liveRegion: true,
          child: Text(
            context.l10n.problemReport_sending,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ],
  );
}
