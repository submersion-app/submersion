import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A centred line of text for the lake map pages (no data, an error, an
/// unsupported device), with a retry button when [onRetry] is set.
///
/// With [opaque] it fills its area with the surface colour, to stand over a
/// scene that is still mounted underneath.
class LakeMapMessage extends StatelessWidget {
  const LakeMapMessage({
    super.key,
    required this.text,
    this.onRetry,
    this.opaque = false,
  });

  final String text;
  final VoidCallback? onRetry;
  final bool opaque;

  @override
  Widget build(BuildContext context) {
    final message = Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (onRetry != null)
              TextButton(
                onPressed: onRetry,
                child: Text(context.l10n.common_action_retry),
              ),
          ],
        ),
      ),
    );
    if (!opaque) return message;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: message,
    );
  }
}
