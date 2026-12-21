import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// The line under a surface supply hose on the Cylinders card (issue
/// #5753): why it has no gas used figure.
class CylinderHoseNote extends StatelessWidget {
  const CylinderHoseNote({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      context.l10n.diveLog_cylinders_surfaceSupplyNote,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
