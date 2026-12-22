import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Stands in for [child] while the lake pack is still on its way (issue
/// #6036): a progress bar and a note while it loads, a notice with a retry
/// when loading failed. Once the pack is known, or nothing is loading,
/// [child] shows: the "no data" it usually is then holds.
class LakePackPendingMessage extends ConsumerWidget {
  const LakePackPendingMessage({super.key, required this.child});

  final Widget child;

  /// Widest the progress bar gets on a wide screen.
  static const double _maxBarWidth = 240;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return switch (ref.watch(lakePackPendingProvider)) {
      LakePackCheck.idle => child,
      LakePackCheck.failed => LakeMapMessage(
        text: l10n.lakeMap_pack_loadFailed,
        onRetry: () => retryLakePackManifest(ref),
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
