import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/domain/entities/box_limit.dart';
import 'package:submersion/features/species_id/presentation/providers/box_limit_provider.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';

/// The most animals one photo or video frame yields: the installed model's
/// own by default, or a limit the diver picks. Hidden with no model
/// installed, as the default it names is the model's (issue #5179).
class BoxLimitSection extends ConsumerWidget {
  const BoxLimitSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manifest = ref.watch(installedSpeciesPackProvider).value?.manifest;
    if (manifest == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final packLimit = manifest.boxes.maxBoxes;
    final chosen = ref.watch(boxLimitNotifierProvider);

    return ListTile(
      title: LabelWithControl(
        label: Text(l10n.settings_speciesId_boxLimit),
        // Its natural width where that fits, else the width there is, with
        // the default's longer label cut short: a dropdown that is not
        // expanded never narrows below its widest item.
        control: IntrinsicWidth(
          child: DropdownButton<int?>(
            key: const ValueKey('species_id_box_limit'),
            value: chosen,
            isExpanded: true,
            underline: const SizedBox(),
            onChanged: (limit) =>
                ref.read(boxLimitNotifierProvider.notifier).setLimit(limit),
            items: [
              DropdownMenuItem<int?>(
                child: Text(
                  l10n.settings_speciesId_boxLimitDefault(packLimit),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final limit in offeredBoxLimits(
                packLimit: packLimit,
                chosen: chosen,
              ))
                DropdownMenuItem<int?>(value: limit, child: Text('$limit')),
            ],
          ),
        ),
      ),
      subtitle: Text(l10n.settings_speciesId_boxLimitDescription),
    );
  }
}
