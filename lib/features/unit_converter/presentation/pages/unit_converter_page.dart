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

/// The widest the converter's fields grow. Off the spacing scale on purpose:
/// it is a reading width, not a gap. A number field across a whole desktop
/// detail pane (1,600 px) puts the value and its unit label far apart.
const double kUnitConverterMaxBodyWidth = 560;

/// The Planning hub's unit converter: a row of categories above the fields of
/// the selected one (issue #5863).
class UnitConverterPage extends ConsumerStatefulWidget {
  const UnitConverterPage({super.key, this.embedded = false});

  /// Renders without its own Scaffold and AppBar, for the Planning detail
  /// pane. See [PlanningToolPane].
  final bool embedded;

  @override
  ConsumerState<UnitConverterPage> createState() => _UnitConverterPageState();
}

class _UnitConverterPageState extends ConsumerState<UnitConverterPage> {
  final _selectedChip = GlobalKey();

  @override
  void initState() {
    super.initState();
    // The remembered category can sit past the edge of a phone's chip row
    // (Cylinder, SAC / RMV); bring it into view so the diver sees which one
    // is open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selectedChip.currentContext;
      if (chip != null && chip.mounted) {
        Scrollable.ensureVisible(
          chip,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
                  key: c == category ? _selectedChip : null,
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
        Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: kUnitConverterMaxBodyWidth,
            ),
            // Keyed by category so each one starts with its own empty fields.
            child: KeyedSubtree(
              key: ValueKey(category),
              child: switch (category) {
                ConverterCategory.cylinder => const CylinderConverter(),
                ConverterCategory.sacRmv => const GasRateConverter(),
                _ => UnitPairConverter(category: category),
              },
            ),
          ),
        ),
      ],
    );

    if (widget.embedded) {
      return PlanningToolPane(title: title, child: content);
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: content,
    );
  }
}
