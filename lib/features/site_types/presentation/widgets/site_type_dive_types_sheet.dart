import 'package:flutter/material.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/utils/dive_type_autofill.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/features/site_types/presentation/site_type_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the sheet that edits which dive types [siteType] adds when a site
/// of that type is assigned to a dive (issue #2026).
Future<void> showSiteTypeDiveTypesSheet(
  BuildContext context,
  SiteTypeEntity siteType,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => SiteTypeDiveTypesSheet(siteType: siteType),
);

/// The dive types [siteType] adds, as chips the diver ticks. It opens on
/// the effective mapping (name matches plus the diver's edits) and Save
/// stores only what differs from the name match.
class SiteTypeDiveTypesSheet extends ConsumerStatefulWidget {
  const SiteTypeDiveTypesSheet({super.key, required this.siteType});

  final SiteTypeEntity siteType;

  @override
  ConsumerState<SiteTypeDiveTypesSheet> createState() =>
      _SiteTypeDiveTypesSheetState();
}

class _SiteTypeDiveTypesSheetState
    extends ConsumerState<SiteTypeDiveTypesSheet> {
  /// The ticked dive type ids; null until the mapping has been read.
  Set<String>? _selected;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final diveTypesAsync = ref.watch(diveTypesProvider);
    final linksAsync = ref.watch(siteTypeDiveTypeLinksProvider);
    final hidden = ref.watch(
      hiddenBuiltInIdsProvider(BuiltInCatalog.diveTypes),
    );
    // Without either there is no true mapping to show or to save from.
    if (diveTypesAsync.hasError || linksAsync.hasError) {
      return Padding(
        padding: const EdgeInsets.all(Spacing.s32),
        child: Center(
          child: Text(l10n.common_error_tryAgain, textAlign: TextAlign.center),
        ),
      );
    }
    final diveTypes = diveTypesAsync.value;
    final links = linksAsync.value;
    if (diveTypes == null || links == null) {
      return const Padding(
        padding: EdgeInsets.all(Spacing.s32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final selected = _selected ??= mappedDiveTypeIds(
      siteType: widget.siteType,
      diveTypes: diveTypes,
      links: links,
    );
    final matched = diveTypeIdsForSiteTypes(
      siteTypes: [widget.siteType],
      diveTypes: diveTypes,
    ).toSet();
    // A hidden type stays offered while it is ticked, so the sheet shows
    // everything the mapping adds and the diver can untick it.
    final shown = [
      for (final type in diveTypes)
        if (!hidden.contains(type.id) || selected.contains(type.id)) type,
    ];
    final matchedNames = [
      for (final type in diveTypes)
        if (matched.contains(type.id)) type.localizedName(l10n),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s16,
          0,
          Spacing.s16,
          Spacing.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.siteTypes_mappingSheet_title(
                widget.siteType.localizedName(l10n),
              ),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: Spacing.s8),
            Text(
              l10n.siteTypes_mappingSheet_hint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Spacing.s16),
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: Spacing.s8,
                  runSpacing: Spacing.s8,
                  children: [
                    for (final type in shown)
                      FilterChip(
                        avatar: matched.contains(type.id)
                            ? const Icon(Icons.link)
                            : null,
                        label: Text(_label(type, hidden.contains(type.id))),
                        selected: selected.contains(type.id),
                        onSelected: _saving
                            ? null
                            : (on) => setState(() {
                                _selected = on
                                    ? {...selected, type.id}
                                    : selected.difference({type.id});
                              }),
                      ),
                  ],
                ),
              ),
            ),
            if (matchedNames.isNotEmpty) ...[
              const SizedBox(height: Spacing.s12),
              Row(
                children: [
                  Icon(
                    Icons.link,
                    size: theme.textTheme.bodySmall?.fontSize,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: Spacing.s4),
                  Expanded(
                    child: Text(
                      l10n.siteTypes_mappingSheet_matchesByName(
                        matchedNames.join(', '),
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Spacing.s16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: Text(l10n.common_action_cancel),
                ),
                const SizedBox(width: Spacing.s8),
                FilledButton(
                  onPressed: _saving ? null : () => _save(diveTypes, selected),
                  child: Text(l10n.common_action_save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _label(DiveTypeEntity type, bool isHidden) {
    final name = type.localizedName(context.l10n);
    return isHidden
        ? context.l10n.siteTypes_mappingSheet_hiddenType(name)
        : name;
  }

  Future<void> _save(
    List<DiveTypeEntity> diveTypes,
    Set<String> selected,
  ) async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      // The mapping is a diver's own: with no active diver there is no one
      // to store it for, which the error below says.
      if (diverId == null) throw StateError('no active diver');
      await ref
          .read(siteTypeDiveTypeRepositoryProvider)
          .setMapping(
            diverId: diverId,
            siteType: widget.siteType,
            diveTypes: diveTypes,
            selectedDiveTypeIds: selected,
          );
      navigator.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.siteTypes_snackbar_error('$error')),
        ),
      );
    }
  }
}
