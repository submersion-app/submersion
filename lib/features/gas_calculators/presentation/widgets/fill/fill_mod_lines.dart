import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The MOD of a finished mix at the diver's working and deco ppO2 limits, for
/// the end of a `FillResultCard`.
class FillModLines extends ConsumerWidget {
  const FillModLines({super.key, required this.mix});

  final GasMix mix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Without oxygen there is no depth to name; the notices say why.
    if (mix.o2 <= 0) return const SizedBox.shrink();
    final units = ref.watch(unitFormatterProvider);
    final (working, deco) = ref.watch(
      settingsProvider.select((s) => (s.ppO2MaxWorking, s.ppO2MaxDeco)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: Spacing.s24),
        for (final ppO2 in {working, deco})
          Text(
            context.l10n.gasBlender_mod(
              formatFixedForDisplay(ppO2, 2),
              units.formatDepthFloor(mix.mod(ppO2: ppO2)),
            ),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
      ],
    );
  }
}
