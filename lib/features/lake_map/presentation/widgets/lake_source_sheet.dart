import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_labels.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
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
/// dataset, its credit, the licence with links to its text, the note on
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

class _LakeSourceEntry extends ConsumerStatefulWidget {
  const _LakeSourceEntry({required this.source});

  final LakeSource source;

  @override
  ConsumerState<_LakeSourceEntry> createState() => _LakeSourceEntryState();
}

class _LakeSourceEntryState extends ConsumerState<_LakeSourceEntry> {
  /// A link of this entry found no app. Said inside the sheet: a snack bar
  /// would land on the page's scaffold, under the sheet.
  bool _linkFailed = false;

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final licence = LakeSourceLicence.parse(source.license);
    // The link the pack names, else the one in the licence text. A text with
    // several gets a row for each: the name naming them all would open one.
    final several = licence.urls.length > 1;
    final licenceUrl = several ? null : source.licenseUrl ?? licence.url;
    final licenceTexts = several
        ? {?source.licenseUrl, ...licence.urls}
        : const <Uri>{};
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
            onTap: licenceUrl == null ? null : () => _open(licenceUrl),
          ),
        for (final (i, uri) in licenceTexts.indexed)
          ListTile(
            key: ValueKey('lakeSourceLicenceText${i}_${source.id}'),
            // In line with the licence it belongs to.
            leading: const SizedBox.shrink(),
            title: Text(_displayUrl(uri), style: theme.textTheme.bodyMedium),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _open(uri),
          ),
        if (changes != null)
          ListTile(
            key: ValueKey('lakeSourceChanges_${source.id}'),
            leading: const Icon(Icons.edit_note),
            title: Text(changes, style: theme.textTheme.bodySmall),
          ),
        // A source the app has no entry for is named without a link.
        if (source.url.hasScheme)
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
            onTap: () => _open(source.url),
          ),
        if (_linkFailed)
          Padding(
            key: ValueKey('lakeSourceLinkFailed_${source.id}'),
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              0,
              Spacing.s16,
              Spacing.s8,
            ),
            child: Text(
              l10n.lakeMap_sources_linkFailed,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  /// Opens [uri], saying so when no app takes it. `launchUrl` refuses by
  /// returning false as often as by throwing.
  Future<void> _open(Uri uri) async {
    bool launched;
    try {
      launched = await ref.read(lakeSourceLinkLauncherProvider)(uri);
    } catch (_) {
      launched = false;
    }
    if (mounted) setState(() => _linkFailed = !launched);
  }

  /// A link as shown: host and path, no scheme, no trailing slash. Escapes
  /// that do not decode to text stay as they are.
  static String _displayUrl(Uri uri) {
    var text = uri.toString();
    try {
      text = Uri.decodeFull(text);
    } on FormatException {
      // Keep the escaped form.
    } on ArgumentError {
      // Keep the escaped form.
    }
    return text
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceFirst(RegExp(r'/$'), '');
  }
}

/// A depth source caption: names the grid's source to [builder], and opens the
/// source sheet when the grid comes from the lake pack (issue #6003).
///
/// A grid read from an outdated offline copy of its lake is credited from the
/// entry kept with that copy, as the lake map credits it: the published
/// release may name another survey or licence by now.
class LakeSourceCaptionTap extends ConsumerWidget {
  const LakeSourceCaptionTap({
    super.key,
    required this.gridId,
    required this.borderRadius,
    required this.builder,
  });

  /// The bathymetry grid's source id, `lakepack:...` for the lake pack.
  final String gridId;

  /// The caption's corners, so the ink stays inside them.
  final BorderRadius borderRadius;

  /// Builds the caption around the name of its source.
  final Widget Function(BuildContext context, String sourceName) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!gridId.startsWith('lakepack:')) {
      return builder(context, bathymetrySourceDisplayName(gridId));
    }
    // A cached grid can be shown before the manifest is read; reading it
    // fills the sources and builds the caption again.
    ref.watch(lakePackManifestProvider);
    final copyOf = LakePackCoverage.waterOfOtherArchive(gridId);
    final copy = copyOf == null
        ? null
        : ref.watch(offlineLakeCopyProvider(copyOf)).value;
    final fromCopy = copy == null
        ? const <LakeSource>[]
        : LakePackCoverage.sourcesOfCopyGrid(gridId, copy);
    final sources = fromCopy.isEmpty
        ? LakePackCoverage.sourcesOfGrid(gridId)
        : fromCopy;
    final child = builder(
      context,
      fromCopy.isEmpty
          ? bathymetrySourceDisplayName(gridId)
          : LakePackCoverage.captionFor(fromCopy.first),
    );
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
