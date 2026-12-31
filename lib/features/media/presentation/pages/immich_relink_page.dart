import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const double _thumbSize = 48;

/// The photos an Immich scan found on their dives already, attached from the
/// gallery or a file, each beside the server's copy (issue #6293). The diver
/// picks which to relink; the certain ones start ticked. A photo left
/// unticked stays as it is, and the next scan offers it again.
class ImmichRelinkPage extends ConsumerStatefulWidget {
  const ImmichRelinkPage({
    super.key,
    required this.account,
    required this.relinks,
    required this.dives,
  });

  final ConnectedAccount account;
  final List<ConnectorRelink> relinks;

  /// The dives scanned, to name the one each photo is on.
  final List<Dive> dives;

  @override
  ConsumerState<ImmichRelinkPage> createState() => _ImmichRelinkPageState();
}

class _ImmichRelinkPageState extends ConsumerState<ImmichRelinkPage> {
  static const _log = LoggerService('ImmichRelinkPage');

  late final List<ConnectorRelink> _certain = [
    for (final relink in _byTime)
      if (relink.certain) relink,
  ];
  late final List<ConnectorRelink> _unsure = [
    for (final relink in _byTime)
      if (!relink.certain) relink,
  ];
  late final List<ConnectorRelink> _byTime = [...widget.relinks]
    ..sort((a, b) => a.item.takenAt.compareTo(b.item.takenAt));
  late final Map<String, Dive> _dives = {
    for (final dive in widget.dives) dive.id: dive,
  };
  late Set<ConnectorRelink> _ticked = _certain.toSet();
  bool _applying = false;

  /// Ticking one pair of a photo or an asset unticks its others: a photo has
  /// one source, and an asset stands for one photo.
  void _toggle(ConnectorRelink relink) => setState(() {
    _ticked = _ticked.contains(relink)
        ? _ticked.difference({relink})
        : {
            for (final other in _ticked)
              if (other.item.id != relink.item.id &&
                  other.asset.id != relink.asset.id)
                other,
            relink,
          };
  });

  Future<void> _apply() async {
    final service = ref.read(connectorRelinkServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final l10n = context.l10n;
    setState(() => _applying = true);
    String text;
    var relinked = false;
    try {
      final count = await service.apply([
        for (final relink in _byTime)
          if (_ticked.contains(relink)) relink,
      ], account: widget.account);
      relinked = true;
      text = l10n.media_immichRelink_done(count);
    } on Object catch (e, stackTrace) {
      _log.error('Immich relink failed', error: e, stackTrace: stackTrace);
      text = l10n.common_error_tryAgain;
    }
    if (messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
    if (!mounted) return;
    if (relinked) {
      navigator.pop();
    } else {
      setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Built as they scroll in: a library moved to Immich lists hundreds.
    final rows = <Widget Function(BuildContext)>[
      (_) => Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Text(l10n.media_immichRelink_intro),
      ),
      for (final (title, relinks) in [
        (l10n.media_immichRelink_certain, _certain),
        (l10n.media_immichRelink_check, _unsure),
      ])
        if (relinks.isNotEmpty) ...[
          (context) => _GroupTitle('$title (${relinks.length})'),
          for (final relink in relinks)
            (_) => _RelinkTile(
              relink: relink,
              accountId: widget.account.id,
              dive: _dives[relink.diveId],
              ticked: _ticked.contains(relink),
              onToggle: _applying ? null : () => _toggle(relink),
            ),
        ],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.media_immichRelink_title)),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) => rows[index](context),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s12),
              child: FilledButton(
                onPressed: _ticked.isEmpty || _applying ? null : _apply,
                child: Text(l10n.media_immichRelink_apply(_ticked.length)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    ),
  );
}

/// One photo: as it is now, the server's copy, its name, dive and time, and
/// for an unsure one what there is to check.
class _RelinkTile extends ConsumerWidget {
  const _RelinkTile({
    required this.relink,
    required this.accountId,
    required this.dive,
    required this.ticked,
    required this.onToggle,
  });

  final ConnectorRelink relink;
  final String accountId;
  final Dive? dive;
  final bool ticked;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final item = relink.item;
    final number = dive?.diveNumber;
    final where = [
      if (number != null) '#$number',
      _time(units, item.takenAt),
    ].join(' ');
    final check = _check(l10n, units);
    return CheckboxListTile(
      value: ticked,
      onChanged: onToggle == null ? null : (_) => onToggle!(),
      secondary: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Thumb(
              child: MediaItemView(
                item: item,
                thumbnail: true,
                targetSize: const Size.square(_thumbSize),
                fit: BoxFit.cover,
              ),
            ),
            const Icon(Icons.arrow_forward, size: Spacing.s16),
            _Thumb(
              child: _ServerThumbnail(
                accountId: accountId,
                assetId: relink.asset.id,
                isVideo: relink.asset.isVideo,
              ),
            ),
          ],
        ),
      ),
      title: Text(
        _nameOf(item, relink.asset),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(check == null ? where : '$where\n$check'),
    );
  }

  static String _nameOf(MediaItem item, ConnectorAsset asset) {
    final name = item.originalFilename;
    return name == null || name.isEmpty ? asset.fileName ?? '' : name;
  }

  /// With seconds: they alone may tell two photos apart.
  static String _time(UnitFormatter units, DateTime time) =>
      '${units.formatDate(time)} ${units.formatTimeWithSeconds(time)}';

  /// What keeps the pair from being certain; null for a certain one.
  String? _check(AppLocalizations l10n, UnitFormatter units) {
    if (relink.certain) return null;
    final taken = relink.asset.takenAt!;
    final sameSecond =
        taken.difference(relink.item.takenAt).abs() <
        const Duration(seconds: 1);
    return [
      if (!sameSecond)
        l10n.media_immichRelink_otherTime(_time(units, taken))
      else if (relink.match == CaptureMatch.possible)
        l10n.media_immichRelink_timeOnly,
      if (relink.several) l10n.media_immichRelink_several,
    ].join('\n');
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(Radii.r4),
    child: SizedBox.square(dimension: _thumbSize, child: child),
  );
}

class _ServerThumbnail extends ConsumerWidget {
  const _ServerThumbnail({
    required this.accountId,
    required this.assetId,
    required this.isVideo,
  });

  final String accountId;
  final String assetId;
  final bool isVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        isVideo ? Icons.videocam_outlined : Icons.photo_outlined,
        color: scheme.onSurfaceVariant,
      ),
    );
    final bytes = ref
        .watch(
          immichThumbnailProvider((accountId: accountId, assetId: assetId)),
        )
        .value;
    return bytes == null
        ? placeholder
        : Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => placeholder,
          );
  }
}
