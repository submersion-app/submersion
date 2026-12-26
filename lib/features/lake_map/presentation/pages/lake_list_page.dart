import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_country_groups.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_list_folds_provider.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_pack_pending_message.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/collapsible_group_header.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// The lakes of the lake pack, each opening its 3D lake map, grouped by
/// country (issue #6007). Every country starts folded; the ones the diver
/// opens stay open.
class LakeListPage extends ConsumerWidget {
  const LakeListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final manifest = ref.watch(lakeScreenManifestProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.lakeMap_lakes_title)),
      // The list stays while the background check reloads it, and a retry
      // shows the spinner although it still holds the old error.
      body: manifest.hasValue
          ? _lakes(context, manifest.value)
          : manifest.isLoading
          // The list waits for the lake pack on a first start (issue #6036).
          ? const LakePackPendingMessage(
              // A failed load shows as this page's own error, with its retry.
              offerRetry: false,
              child: Center(child: CircularProgressIndicator()),
            )
          : LakeMapMessage(
              text: l10n.lakeMap_error_load,
              onRetry: () => ref.invalidate(lakeScreenManifestProvider),
            ),
    );
  }

  Widget _lakes(BuildContext context, LakePackManifest? manifest) {
    if (manifest == null || manifest.waters.isEmpty) {
      return LakeMapMessage(text: context.l10n.lakeMap_error_noPack);
    }
    final language = Localizations.localeOf(context).languageCode;
    return _LakeCountryList(
      groups: groupLakesByCountry(
        manifest.waters,
        (code) => lakeCountryName(code, language),
      ),
    );
  }
}

/// One row of the list: a country's header or one of its lakes.
sealed class _Row {
  const _Row();
}

class _CountryRow extends _Row {
  const _CountryRow(this.group, {required this.isOpen});
  final LakeCountryGroup group;
  final bool isOpen;
}

class _LakeRow extends _Row {
  const _LakeRow(this.water, {required this.country});
  final LakeWater water;

  /// The code of the group the row is in: a border lake has a row in each
  /// of its countries.
  final String country;
}

class _LakeCountryList extends ConsumerWidget {
  const _LakeCountryList({required this.groups});

  final List<LakeCountryGroup> groups;

  /// Lakes sit under their country's label: past the header's start
  /// padding, chevron and gap.
  static const double _lakeIndent = Spacing.s16 + Spacing.s24 + Spacing.s12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(lakeListOpenCountriesProvider);
    final rows = <_Row>[
      for (final group in groups) ...[
        _CountryRow(group, isOpen: open.contains(group.code)),
        if (open.contains(group.code))
          for (final water in group.waters)
            _LakeRow(water, country: group.code),
      ],
    ];
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        _CountryRow(:final group, :final isOpen) => _header(
          context,
          ref,
          group,
          isOpen,
        ),
        _LakeRow(:final water, :final country) => ListTile(
          key: ValueKey('lake_${country}_${water.id}'),
          contentPadding: const EdgeInsetsDirectional.only(
            start: _lakeIndent,
            end: Spacing.s16,
          ),
          leading: const Icon(Icons.water),
          title: Text(water.name),
          onTap: () => context.push('/sites/lakes/${water.id}'),
        ),
      },
    );
  }

  Widget _header(
    BuildContext context,
    WidgetRef ref,
    LakeCountryGroup group,
    bool isOpen,
  ) {
    final flag = shownFlagCode(
      ref,
      section: FlagSection.sites,
      country: null,
      code: group.code,
    );
    return CollapsibleGroupHeader(
      key: ValueKey('lakeCountry_${group.code}'),
      label: group.name,
      countLabel: context.l10n.lakeMap_lakes_count(group.waters.length),
      isExpanded: isOpen,
      isHeading: true,
      leading: flag == null ? null : CountryFlag(code: flag),
      onTap: () =>
          ref.read(lakeListOpenCountriesProvider.notifier).toggle(group.code),
    );
  }
}
