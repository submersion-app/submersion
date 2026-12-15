import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/domain/data_health/media_health.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_marked_title.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The album dialog's width, as Lightroom's.
const double _albumDialogWidth = 360;

/// The album list's tallest: a server with hundreds of albums scrolls
/// inside the dialog instead of overflowing it.
const double _albumListMaxHeight = 420;

/// An Immich account's scan choices on its settings page: the albums a
/// scan reads (none chosen: the timeline and every shared album), the
/// startup poll with its last failure, and whether partners' photos count.
/// All sync with the library.
class ImmichScanSettings extends ConsumerStatefulWidget {
  const ImmichScanSettings({required this.account, super.key});

  final domain.ConnectedAccount account;

  @override
  ConsumerState<ImmichScanSettings> createState() => _ImmichScanSettingsState();
}

class _ImmichScanSettingsState extends ConsumerState<ImmichScanSettings> {
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(immichConnectorStateProvider(widget.account.id));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.photo_album_outlined),
          title: Text(l10n.settings_immich_albums_title),
          subtitle: FutureBuilder<List<String>>(
            future: state.albumIds(),
            builder: (_, snapshot) {
              final count = snapshot.data?.length ?? 0;
              return Text(
                count == 0
                    ? l10n.settings_immich_albums_all
                    : l10n.settings_immich_albums_count(count),
              );
            },
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: _editAlbums,
        ),
        FutureBuilder<(bool, String?)>(
          future: _pollState(state),
          builder: (_, snapshot) {
            final (enabled, error) = snapshot.data ?? (true, null);
            return SwitchListTile(
              secondary: const Icon(Icons.autorenew),
              // Marked while this account's last check here was refused or
              // failed. The finding names one account of all, so the row's
              // own error decides: another account's leaves this one alone.
              title: error == null
                  ? Text(l10n.settings_immich_autoPoll_title)
                  : HealthMarkedTitle(
                      title: Text(l10n.settings_immich_autoPoll_title),
                      feature: DataFeature.media,
                      reasons: const {
                        HealthReason.mediaImmichKeyRejected,
                        HealthReason.mediaImmichFailing,
                      },
                      subjectId: mediaSetupImmich,
                    ),
              subtitle: Text(
                error == null
                    ? l10n.settings_immich_autoPoll_subtitle
                    : l10n.settings_immich_autoPoll_failed,
              ),
              value: enabled,
              onChanged: (value) async {
                // Read before the first await: a closed page's ref throws.
                final container = ProviderScope.containerOf(
                  context,
                  listen: false,
                );
                await state.setAutoPollEnabled(value);
                // A check turned off makes no more checks, so its kept
                // failure, and its mark, would never clear.
                if (!value && error != null) {
                  await state.setLastError(null);
                  container.invalidate(immichPollProblemsProvider);
                }
                if (mounted) setState(() {});
              },
            );
          },
        ),
        _partnersTile(state),
      ],
    );
  }

  /// Whether scans read the photos of partners who share their library.
  /// Shown only when someone does, and the key may list them.
  Widget _partnersTile(ConnectorScanState state) {
    final l10n = context.l10n;
    final partners =
        ref.watch(immichPartnersProvider(widget.account.id)).value ??
        const <ImmichPartner>[];
    if (partners.isEmpty) return const SizedBox.shrink();
    // Immich's search returns only the partners shown in the timeline.
    final shown = sortedByText([
      for (final partner in partners)
        if (partner.inTimeline) partner.name,
    ], (name) => name);
    return FutureBuilder<bool>(
      future: state.includePartners(),
      builder: (_, snapshot) => SwitchListTile(
        secondary: const Icon(Icons.people_outline),
        title: Text(l10n.settings_immich_partners_title),
        subtitle: Text(
          shown.isEmpty
              ? l10n.settings_immich_partners_noneInTimeline
              : l10n.settings_immich_partners_subtitle(
                  shown.join(l10n.settings_immich_partners_listSeparator),
                ),
        ),
        value: snapshot.data ?? true,
        onChanged: (value) async {
          await state.setIncludePartners(value);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  static Future<(bool, String?)> _pollState(ConnectorScanState state) async =>
      (await state.autoPollEnabled(), await state.lastError());

  Future<void> _editAlbums() async {
    final l10n = context.l10n;
    final account = widget.account;
    // Read before the first await: a closed page's ref throws.
    final state = ref.read(immichConnectorStateProvider(account.id));
    final adapter = ref.read(immichAccountAdapterProvider);
    final selected = (await state.albumIds()).toSet();
    final client = await adapter.clientFor(account);
    if (!mounted || client == null) return;
    final albums = client.allAlbums();
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.settings_immich_albums_title),
        content: SizedBox(
          width: _albumDialogWidth,
          child: FutureBuilder<List<ImmichAlbum>>(
            future: albums,
            builder: (ctx, snapshot) {
              if (snapshot.hasError) {
                return Text(immichErrorText(l10n, snapshot.error!));
              }
              final list = snapshot.data;
              if (list == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (list.isEmpty) return Text(l10n.settings_immich_albums_none);
              final sorted = sortedByText(
                list,
                (a) => a.name.isEmpty ? a.id : a.name,
              );
              return ConstrainedBox(
                constraints: const BoxConstraints(
                  maxHeight: _albumListMaxHeight,
                ),
                child: StatefulBuilder(
                  builder: (ctx, setDialogState) => ListView(
                    shrinkWrap: true,
                    children: [
                      for (final album in sorted)
                        CheckboxListTile(
                          title: Text(
                            album.name.isEmpty ? album.id : album.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          value: selected.contains(album.id),
                          onChanged: (checked) => setDialogState(() {
                            if (checked == true) {
                              selected.add(album.id);
                            } else {
                              selected.remove(album.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(selected),
            child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
          ),
        ],
      ),
    );
    if (result == null) return;
    // An album gone from the server (deleted, or no longer shared) is not
    // listed, so it could never be unticked: keep only the listed ones. A
    // list that failed to load changes nothing.
    final listed = await albums.then<Set<String>?>(
      (list) => {for (final album in list) album.id},
      onError: (Object _) => null,
    );
    await state.setAlbumIds(
      (listed == null ? result : result.intersection(listed)).toList(),
    );
    if (mounted) setState(() {});
  }
}
