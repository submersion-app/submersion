import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/providers/unit_converter_providers.dart';
import 'package:submersion/features/unit_converter/presentation/unit_converter_labels.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/cylinder_converter.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/gas_rate_converter.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/unit_pair_converter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Planning hub's unit converter: a row of categories above the fields of
/// the selected one (issue #5863).
class UnitConverterPage extends ConsumerWidget {
  const UnitConverterPage({super.key, this.embedded = false});

  /// Renders without its own Scaffold and AppBar, for the Planning detail
  /// pane. See [PlanningToolPane].
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(unitConverterCategoryProvider);
    final title = context.l10n.planning_card_unitConverter_title;

    final content = ListView(
      padding: const EdgeInsets.all(Spacing.s16),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: Spacing.s8,
            children: [
              for (final c in ConverterCategory.values)
                ChoiceChip(
                  label: Text(converterCategoryLabel(context, c)),
                  selected: c == category,
                  onSelected: (_) => ref
                      .read(unitConverterCategoryProvider.notifier)
                      .select(c),
                ),
            ],
          ),
        ),
        const SizedBox(height: Spacing.s24),
        // Keyed by category so each one starts with its own empty fields.
        KeyedSubtree(
          key: ValueKey(category),
          child: switch (category) {
            ConverterCategory.cylinder => const CylinderConverter(),
            ConverterCategory.sacRmv => const GasRateConverter(),
            _ => UnitPairConverter(category: category),
          },
        ),
      ],
    );

    if (embedded) {
      return PlanningToolPane(title: title, child: content);
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: content,
    );
  }
}
