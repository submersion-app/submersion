import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';

/// Which version of a video from a photo server Analyse reads (issue
/// #6158). Hidden on a device that has no such videos.
class ScanQualitySection extends ConsumerWidget {
  const ScanQualitySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(serverVideosHereProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return ListTile(
      title: LabelWithControl(
        label: Text(l10n.settings_scanQuality_title),
        // Its natural width where that fits, else the width there is.
        control: IntrinsicWidth(
          child: DropdownButton<bool>(
            key: const ValueKey('species_id_scan_quality'),
            value: ref.watch(scanAtOriginalProvider),
            isExpanded: true,
            underline: const SizedBox(),
            onChanged: (original) {
              if (original == null) return;
              ref.read(scanAtOriginalProvider.notifier).set(original);
            },
            items: [
              for (final original in const [false, true])
                DropdownMenuItem(
                  value: original,
                  child: Text(
                    original
                        ? l10n.settings_scanQuality_original
                        : l10n.settings_scanQuality_smaller,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
      subtitle: Text(l10n.settings_scanQuality_description),
    );
  }
}
