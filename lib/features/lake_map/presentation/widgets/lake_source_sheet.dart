import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';
import 'package:submersion/features/lake_map/domain/services/lake_source_licence.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Hands a link to another app; true when it was taken.
typedef LakeSourceLinkLauncher = Future<bool> Function(Uri uri);

/// How the source sheet opens a licence or a dataset. A seam, so tests can
/// see what would open.
final lakeSourceLinkLauncherProvider = Provider<LakeSourceLinkLauncher>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// The sources of the depth data on screen (issue #6003): per source the
/// dataset, its credit, the licence with a link to its text, the note on
/// what was changed and a link to the dataset. Nothing opens for an empty
/// list.
Future<void> showLakeSourceSheet(
  BuildContext context,
  List<LakeSource> sources,
) async {
  if (sources.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => LakeSourceSheet(sources: sources),
  );
}

class LakeSourceSheet extends StatelessWidget {
  const LakeSourceSheet({super.key, required this.sources});

  final List<LakeSource> sources;

  @override
  Widget build(BuildContext context) {
    final seen = <String>{};
    final unique = [
      for (final s in sources)
        if (seen.add(s.id)) s,
    ];
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        // Several sources with long notes scroll inside the sheet instead
        // of covering the whole map.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s16,
                Spacing.s8,
              ),
              child: Text(
                context.l10n.lakeMap_sources_title,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: Spacing.s16),
                itemCount: unique.length,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (context, i) =>
                    _LakeSourceEntry(source: unique[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LakeSourceEntry extends ConsumerWidget {
  const _LakeSourceEntry({required this.source});

  final LakeSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final licence = LakeSourceLicence.parse(source.license);
    final licenceUrl = licence.url;
    final changes = licence.changes;
    return Column(
      key: ValueKey('lakeSource_${source.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s16,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source.name, style: theme.textTheme.titleSmall),
              const SizedBox(height: Spacing.s4),
              Text(source.attribution, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        if (licence.name.isNotEmpty || licenceUrl != null)
          ListTile(
            key: ValueKey('lakeSourceLicence_${source.id}'),
            leading: const Icon(Icons.policy_outlined),
            title: Text(
              l10n.lakeMap_sources_licence(licence.name),
              style: theme.textTheme.bodyMedium,
            ),
            trailing: licenceUrl == null
                ? null
                : const Icon(Icons.open_in_new, size: 18),
            onTap: licenceUrl == null
                ? null
                : () => _open(context, ref, licenceUrl),
          ),
        if (changes != null)
          ListTile(
            key: ValueKey('lakeSourceChanges_${source.id}'),
            leading: const Icon(Icons.edit_note),
            title: Text(changes, style: theme.textTheme.bodySmall),
          ),
        ListTile(
          key: ValueKey('lakeSourceDataset_${source.id}'),
          leading: const Icon(Icons.dataset_outlined),
          title: Text(
            l10n.lakeMap_sources_dataset,
            style: theme.textTheme.bodyMedium,
          ),
          subtitle: Text(
            _displayUrl(source.url),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => _open(context, ref, source.url),
        ),
      ],
    );
  }

  /// Opens [uri], saying so when no app takes it. `launchUrl` refuses by
  /// returning false as often as by throwing.
  Future<void> _open(BuildContext context, WidgetRef ref, Uri uri) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final message = context.l10n.lakeMap_sources_linkFailed;
    bool launched;
    try {
      launched = await ref.read(lakeSourceLinkLauncherProvider)(uri);
    } catch (_) {
      launched = false;
    }
    if (!launched) {
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// A link as shown: host and path, no scheme, no trailing slash.
  static String _displayUrl(Uri uri) => Uri.decodeFull(
    uri.toString(),
  ).replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/$'), '');
}

/// Makes a depth source caption open the source sheet when its grid comes
/// from the lake pack (issue #6003); any other grid leaves [child] as it is.
class LakeSourceCaptionTap extends StatelessWidget {
  const LakeSourceCaptionTap({
    super.key,
    required this.gridId,
    required this.borderRadius,
    required this.child,
  });

  /// The bathymetry grid's source id, `lakepack:...` for the lake pack.
  final String gridId;

  /// The caption's corners, so the ink stays inside them.
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sources = lakePackSourcesOfGrid(gridId);
    if (sources.isEmpty) return child;
    return Semantics(
      button: true,
      hint: context.l10n.lakeMap_sources_show,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('lakeSourceCaptionTap'),
          borderRadius: borderRadius,
          onTap: () => showLakeSourceSheet(context, sources),
          child: child,
        ),
      ),
    );
  }
}
