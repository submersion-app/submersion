import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Rebuilds a fill calculator's form from its state when the state changed
/// other than by typing: a reset, a chosen cylinder, or another unit. The form
/// takes the key it is given, which recreates its text controllers.
class FillCalculatorFrame extends ConsumerWidget {
  const FillCalculatorFrame({super.key, required this.builder});

  final Widget Function(Key key) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The gas model and the temperatures are saved with the Trimix blender's
    // settings, which only this loads.
    ref.watch(blenderPreferencesLoaderProvider);
    final epoch = ref.watch(fillCalculatorsEpochProvider);
    final units = ref.watch(
      settingsProvider.select((s) => (s.pressureUnit, s.volumeUnit)),
    );
    return builder(ValueKey((epoch, units)));
  }
}

/// The scrolling column every fill calculator lays its cards out in.
class FillCalculatorLayout extends StatelessWidget {
  const FillCalculatorLayout({super.key, required this.children});

  /// As wide as the Trimix blender's own form.
  static const double _maxWidth = 700;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(Spacing.s16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0) const SizedBox(height: Spacing.s16),
              child,
            ],
          ],
        ),
      ),
    ),
  );
}
