import 'package:flutter/material.dart';

import 'package:submersion/features/gas_calculators/presentation/gas_calculator_tools.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_blender_detail_page.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_calculators_list_content.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/gas_calculators_summary_widget.dart';
import 'package:submersion/features/planning/presentation/planning_tools.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// Gas blender hub: everything about filling and mixing (issue #6157).
///
/// Built like `GasCalculatorsPage` beside it on the Planning hub, whose notes
/// on the split view and on entering with `go` apply here too.
class GasBlenderPage extends StatelessWidget {
  const GasBlenderPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      return MasterDetailScaffold(
        sectionId: kGasBlenderToolId,
        queryParamKey: 'calc',
        masterBuilder: (context, onItemSelected, selectedId) =>
            GasBlenderListContent(
              onToolSelected: onItemSelected,
              selectedId: selectedId,
              showAppBar: false,
            ),
        detailBuilder: (context, toolId) =>
            GasBlenderDetailPage(toolId: toolId, embedded: true),
        summaryBuilder: (context) => GasCalculatorsSummaryWidget(
          title: context.l10n.planning_card_gasBlender_title,
        ),
        mobileDetailRoute: (id) => '$kGasBlenderRoutePrefix/$id',
      );
    }

    return const GasBlenderListContent();
  }
}
