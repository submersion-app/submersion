import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/connections/domain/views/connections_view_state.dart';
import 'package:submersion/features/connections/domain/views/highlight_mode.dart';
import 'package:submersion/features/connections/presentation/info/connections_info.dart';
import 'package:submersion/features/connections/presentation/panel/display_section.dart';
import 'package:submersion/features/connections/presentation/panel/highlight_mode_control.dart';
import 'package:submersion/features/connections/presentation/providers/connections_display_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_view_provider.dart';
import 'package:submersion/features/connections/presentation/widgets/highlight_key.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// How the map is drawn: Color by and the drawing settings, folded under
/// one row so they never stand between a diver and the choice of map.
/// Open or closed is remembered with the display. While closed, the key for
/// Groups or Recency stays under the row: the wide layout has no legend on
/// the canvas, so the colours would otherwise go unexplained.
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key, this.groupCount = 0});

  /// Groups label propagation found in the graph, for the key.
  final int groupCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final open = ref.watch(
      connectionsDisplayProvider.select((d) => d.appearanceOpen),
    );
    final highlight = ref.watch(
      connectionsViewProvider.select((v) => v.highlight),
    );
    final around = ref.watch(
      connectionsViewProvider.select((v) => v.mode == ConnectionsMode.around),
    );
    final title = l10n.connections_appearance_title;
    return Column(
      key: const ValueKey('appearance'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('appearance-toggle'),
                borderRadius: BorderRadius.circular(Radii.r8),
                onTap: () => ref
                    .read(connectionsDisplayProvider.notifier)
                    .update(
                      (d) => d.copyWith(appearanceOpen: !d.appearanceOpen),
                    ),
                child: Semantics(
                  button: true,
                  expanded: open,
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: kMinInteractiveDimension,
                    ),
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: theme.textTheme.titleSmall),
                              if (!open)
                                Text(
                                  l10n.connections_appearance_subtitle,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(open ? Icons.expand_less : Icons.expand_more),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            InfoButton(
              title: title,
              content: (context) => connectionsInfo(
                context.l10n,
                infoUnits(context),
                showsHops: around,
              ),
            ),
          ],
        ),
        if (open) ...[
          const SizedBox(height: Spacing.s8),
          HighlightModeControl(groupCount: groupCount),
          const SizedBox(height: Spacing.s16),
          const DisplaySection(),
        ] else if (highlight != HighlightMode.byKind) ...[
          const SizedBox(height: Spacing.s4),
          HighlightKey(mode: highlight, groupCount: groupCount),
        ],
      ],
    );
  }
}
