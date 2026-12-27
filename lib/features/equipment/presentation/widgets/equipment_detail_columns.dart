import 'package:flutter/material.dart';

import 'package:submersion/core/constants/equipment_detail_section_columns.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/theme/spacing.dart';

/// One section of the gear item page: its id and its widgets, top gap
/// first.
typedef EquipmentDetailSectionWidgets = ({
  EquipmentDetailSectionId id,
  List<Widget> widgets,
});

/// The gear item page's sections under its header (issue #6209): one
/// column on a narrow page, a main column and a trailing side rail on a
/// wide one.
///
/// [sections] come in the diver's order and keep it, in the single column
/// and inside each of the two. Which column a section takes is fixed by
/// its kind (`EquipmentDetailSectionColumn`), so nothing moves when a card
/// loads late, hides itself or opens its editor. The width that decides is
/// this widget's own, never the window's: the page is also drawn in the
/// pane beside the gear list.
///
/// Each section keeps its state when the page crosses the width where the
/// rail opens, so a card being edited is not rebuilt by a window resize.
class EquipmentDetailColumns extends StatefulWidget {
  const EquipmentDetailColumns({super.key, required this.sections});

  final List<EquipmentDetailSectionWidgets> sections;

  @override
  State<EquipmentDetailColumns> createState() => _EquipmentDetailColumnsState();
}

class _EquipmentDetailColumnsState extends State<EquipmentDetailColumns> {
  /// One key per section, so a section moved between the single column and
  /// its own column is the same element.
  final _keys = <EquipmentDetailSectionId, GlobalKey>{};

  Widget _column(Iterable<EquipmentDetailSectionId> ids) {
    final widgets = {for (final s in widget.sections) s.id: s.widgets};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final id in ids)
          KeyedSubtree(
            key: _keys.putIfAbsent(id, GlobalKey.new),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: widgets[id]!,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = [for (final s in widget.sections) s.id];
    final split = splitEquipmentDetailSections(shown);
    return LayoutBuilder(
      builder: (context, constraints) {
        final railWidth = equipmentDetailRailWidth(constraints.maxWidth);
        if (railWidth == null || split.rail.isEmpty) return _column(shown);
        // Tab order by position would take the rail's first card before
        // the rest of the main column: each column is walked whole, the
        // main one first.
        return FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(0),
                  child: FocusTraversalGroup(child: _column(split.main)),
                ),
              ),
              const SizedBox(width: Spacing.s16),
              SizedBox(
                width: railWidth,
                child: FocusTraversalOrder(
                  order: const NumericFocusOrder(1),
                  child: FocusTraversalGroup(child: _column(split.rail)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
