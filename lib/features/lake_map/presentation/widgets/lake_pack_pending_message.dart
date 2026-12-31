import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Stands in for [child] while the lake pack is still on its way (issue
/// #6036): a progress bar and a note while it loads, so "no data" is not
/// claimed for a lake the pack is about to bring.
///
/// When loading failed, [child] stays (with no pack known, nothing says
/// whether the place is in a lake at all), and with [offerRetry] a note
/// with a retry goes below it. Once the pack is known, or nothing is
/// loading, [child] alone shows.
class LakePackPendingMessage extends ConsumerWidget {
  const LakePackPendingMessage({
    super.key,
    required this.child,
    this.offerRetry = true,
  });

  final Widget child;

  /// Whether a failed load adds its note and retry below [child]; off where
  /// the screen reports that failure itself.
  final bool offerRetry;

  /// Widest the progress bar gets on a wide screen.
  static const double _maxBarWidth = 240;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return switch (ref.watch(lakePackPendingProvider)) {
      LakePackCheck.idle => child,
      LakePackCheck.failed when !offerRetry => child,
      LakePackCheck.failed => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          child,
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s24,
              Spacing.s12,
              Spacing.s24,
              0,
            ),
            child: Text(
              l10n.lakeMap_pack_loadFailed,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          TextButton(
            onPressed: () => retryLakePackManifest(ref),
            child: Text(l10n.common_action_retry),
          ),
        ],
      ),
      LakePackCheck.running => Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxBarWidth),
                child: const LinearProgressIndicator(),
              ),
              const SizedBox(height: Spacing.s12),
              Text(l10n.lakeMap_pack_loading, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    };
  }
}
