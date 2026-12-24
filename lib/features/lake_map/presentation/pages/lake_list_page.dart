import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_pack_pending_message.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The lakes of the lake pack, each opening its 3D lake map.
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
    final waters = [...manifest.waters]
      ..sort((a, b) => compareTextForSort(a.name, b.name));
    return ListView.builder(
      itemCount: waters.length,
      itemBuilder: (context, i) {
        final water = waters[i];
        return ListTile(
          key: ValueKey('lake_${water.id}'),
          leading: const Icon(Icons.water),
          title: Text(water.name),
          subtitle: Text(water.country),
          onTap: () => context.push('/sites/lakes/${water.id}'),
        );
      },
    );
  }
}
