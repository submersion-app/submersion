import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/screen_awake.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/nav_track/presentation/pages/nav_track_import_review_page.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_import_flow_providers.dart';
import 'package:submersion/features/seacraft_enc/data/enc_ble_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_route_listing.dart';
import 'package:submersion/features/seacraft_enc/presentation/enc_download_controller.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest the page's content grows: on a desktop window a route's status
/// otherwise sits a screen away from its name.
const double _maxContentWidth = 720;

/// The icon above a full-page message (Bluetooth off, nothing found).
const double _messageIconSize = 48;

/// The console's icon beside its name in the route list's header.
const double _headerIconSize = 20;

/// The icon beside a route's status word.
const double _statusIconSize = 18;

/// The console link the download page uses; tests replace it.
final encConsoleConnectorProvider = Provider<EncConsoleConnector>(
  (ref) => const EncBleConnector(),
);

/// Opens the Seacraft ENC download page.
Future<void> openEncDownloadPage(BuildContext context) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => const EncDownloadPage()));

/// Downloads routes straight from a Seacraft ENC console over Bluetooth
/// (design spec 2026-12-09-seacraft-enc-ble-import-design.md, D8 to D14):
/// find the console, pick routes (new ones preselected), download them one
/// after another and review each as soon as it is in.
class EncDownloadPage extends ConsumerStatefulWidget {
  const EncDownloadPage({super.key});

  @override
  ConsumerState<EncDownloadPage> createState() => _EncDownloadPageState();
}

class _EncDownloadPageState extends ConsumerState<EncDownloadPage> {
  late final EncDownloadController _controller;
  ScreenAwakeHold? _awake;

  @override
  void initState() {
    super.initState();
    final service = ref.read(navTrackImportServiceProvider);
    _controller = EncDownloadController(
      connector: ref.read(encConsoleConnectorProvider),
      storedPointCounts: service.storedEncPointCounts,
    )..addListener(_onChange);
    _controller.start();
  }

  void _onChange() {
    // A phone that locks during a long transfer suspends the app and drops
    // the link (D14).
    if (_controller.isDownloading) {
      _awake ??= ScreenAwake.acquire();
    } else {
      _awake?.release();
      _awake = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _awake?.release();
    _controller
      ..removeListener(_onChange)
      ..dispose();
    super.dispose();
  }

  Future<void> _review(EncRoute route) async {
    final bundle = _controller.downloadOf(route.number)?.bundle;
    if (bundle == null) return;
    final saved = await navigateToNavTrackReviewAndClose(
      context,
      bundle,
      fileName: route.datName,
    );
    if (saved == true) await _controller.markSaved(route.number);
  }

  /// Connects [console], first asking when that would drop routes another
  /// console downloaded that the diver has not reviewed.
  Future<void> _connect(EncConsoleSighting console) async {
    if (_controller.wouldDropUnreviewed(console)) {
      final l10n = context.l10n;
      final previous = _controller.console?.name ?? '';
      final switchConsole = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.seacraftEnc_download_switchTitle),
          content: Text(l10n.seacraftEnc_download_switchMessage(previous)),
          actions: [
            TextButton(
              key: const ValueKey('enc-switch-stay'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.seacraftEnc_download_stay),
            ),
            FilledButton(
              key: const ValueKey('enc-switch-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.seacraftEnc_download_switch),
            ),
          ],
        ),
      );
      if (switchConsole != true || !mounted) return;
    }
    await _controller.connect(console);
  }

  Future<bool> _confirmLeave() async {
    final l10n = context.l10n;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.seacraftEnc_download_leaveTitle),
        content: Text(l10n.seacraftEnc_download_leaveMessage),
        actions: [
          TextButton(
            key: const ValueKey('enc-leave-stay'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.seacraftEnc_download_stay),
          ),
          FilledButton(
            key: const ValueKey('enc-leave-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.seacraftEnc_download_leave),
          ),
        ],
      ),
    );
    return leave == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_controller.hasUnfinishedWork,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!await _confirmLeave()) return;
        // Disposing the page's controller stops the console and disconnects.
        navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.seacraftEnc_download_title)),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: _body(context, l10n),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n) {
    final c = _controller;
    switch (c.phase) {
      case EncDownloadPhase.preparing:
        return const Center(child: CircularProgressIndicator());
      case EncDownloadPhase.bluetoothUnavailable:
        return _Message(
          icon: Icons.bluetooth_disabled,
          text: switch (c.bluetooth) {
            EncBluetoothState.off => l10n.seacraftEnc_download_bluetoothOff,
            EncBluetoothState.unauthorized =>
              l10n.seacraftEnc_download_bluetoothUnauthorized,
            _ => l10n.seacraftEnc_download_bluetoothUnsupported,
          },
          action: l10n.seacraftEnc_download_tryAgain,
          onAction: c.start,
        );
      case EncDownloadPhase.scanning:
        if (c.error != null && c.consoles.isEmpty) {
          return _Message(
            icon: Icons.error_outline,
            text: l10n.seacraftEnc_download_scanFailed,
            action: l10n.seacraftEnc_download_searchAgain,
            onAction: c.rescan,
          );
        }
        return _Scanning(controller: c, onConnect: _connect);
      case EncDownloadPhase.connecting:
        return _Message(
          icon: Icons.bluetooth_searching,
          text: l10n.seacraftEnc_download_connecting(c.console?.name ?? ''),
          busy: true,
        );
      case EncDownloadPhase.connectFailed:
        return _Message(
          icon: Icons.error_outline,
          text: l10n.seacraftEnc_download_connectFailed,
          action: l10n.seacraftEnc_download_searchAgain,
          onAction: c.rescan,
        );
      case EncDownloadPhase.connected:
      case EncDownloadPhase.disconnected:
        final units = ref.watch(unitFormatterProvider);
        return _RouteList(
          controller: c,
          onReview: _review,
          formatRecordedAt: (at) =>
              units.formatDateTime(at.toLocal(), l10n: l10n),
        );
    }
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
    this.busy = false,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: _messageIconSize,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: Spacing.s16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            if (busy) ...[
              const SizedBox(height: Spacing.s16),
              const CircularProgressIndicator(),
            ],
            if (action != null) ...[
              const SizedBox(height: Spacing.s16),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Scanning extends StatelessWidget {
  const _Scanning({required this.controller, required this.onConnect});

  final EncDownloadController controller;
  final void Function(EncConsoleSighting console) onConnect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(Spacing.s16),
      children: [
        Text(
          l10n.seacraftEnc_download_scanHint,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: Spacing.s16),
        const LinearProgressIndicator(),
        const SizedBox(height: Spacing.s8),
        if (controller.consoles.isEmpty)
          Text(
            l10n.seacraftEnc_download_searching,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        for (final console in controller.consoles)
          ListTile(
            key: ValueKey('enc-console-${console.deviceId}'),
            leading: const Icon(Icons.bluetooth),
            title: Text(console.name),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onConnect(console),
          ),
      ],
    );
  }
}

class _RouteList extends StatelessWidget {
  const _RouteList({
    required this.controller,
    required this.onReview,
    required this.formatRecordedAt,
  });

  final EncDownloadController controller;
  final void Function(EncRoute route) onReview;

  /// A route's recording time as the diver's settings show dates.
  final String Function(DateTime at) formatRecordedAt;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final c = controller;
    final selectedCount = c.selected.length;
    return Column(
      children: [
        if (c.phase == EncDownloadPhase.disconnected)
          MaterialBanner(
            key: const ValueKey('enc-disconnected'),
            leading: const Icon(Icons.bluetooth_disabled),
            content: Text(l10n.seacraftEnc_download_disconnected),
            actions: [
              TextButton(
                onPressed: c.rescan,
                child: Text(l10n.seacraftEnc_download_searchAgain),
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s12,
            Spacing.s16,
            Spacing.s4,
          ),
          child: Row(
            children: [
              const Icon(Icons.bluetooth_connected, size: _headerIconSize),
              const SizedBox(width: Spacing.s8),
              Expanded(
                child: Text(
                  c.console?.name ?? '',
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // A full console holds 50 routes: one tap, not 50.
              if (c.routes.any(c.isSelectable))
                TextButton(
                  key: const ValueKey('enc-select-all'),
                  onPressed: c.isDownloading
                      ? null
                      : (c.allSelected ? c.selectNone : c.selectAll),
                  child: Text(
                    c.allSelected
                        ? l10n.seacraftEnc_download_selectNone
                        : l10n.seacraftEnc_download_selectAll,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: c.routes.isEmpty
              ? Center(child: Text(l10n.seacraftEnc_download_noRoutes))
              : ListView.builder(
                  itemCount: c.routes.length,
                  itemBuilder: (context, i) => _RouteRow(
                    route: c.routes[i],
                    controller: c,
                    onReview: onReview,
                    formatRecordedAt: formatRecordedAt,
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(Spacing.s16),
          child: SizedBox(
            width: double.infinity,
            // While routes download the button stops them; the routes
            // already in stay, and so does the console.
            child: c.isDownloading
                ? FilledButton.tonalIcon(
                    key: const ValueKey('enc-download-stop'),
                    onPressed: c.stop,
                    icon: const Icon(Icons.stop),
                    label: Text(l10n.seacraftEnc_download_stop),
                  )
                : FilledButton.icon(
                    key: const ValueKey('enc-download-start'),
                    onPressed:
                        selectedCount == 0 ||
                            c.phase != EncDownloadPhase.connected
                        ? null
                        : c.downloadSelected,
                    icon: const Icon(Icons.download),
                    label: Text(l10n.seacraftEnc_download_start(selectedCount)),
                  ),
          ),
        ),
      ],
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.route,
    required this.controller,
    required this.onReview,
    required this.formatRecordedAt,
  });

  final EncRoute route;
  final EncDownloadController controller;
  final void Function(EncRoute route) onReview;
  final String Function(DateTime at) formatRecordedAt;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final download = controller.downloadOf(route.number);
    final selectable = controller.isSelectable(route);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final recordedAt = download?.recordedAt;
    final failure = download?.status == EncRouteStatus.failed
        ? _failureText(l10n, download?.failure)
        : null;
    final details = <String>[
      if (recordedAt != null)
        l10n.seacraftEnc_download_recordedAt(formatRecordedAt(recordedAt)),
      if (route.hasRecording)
        l10n.seacraftEnc_download_routeDetails(
          formatBytes(route.totalBytes),
          _duration(l10n, route.estimatedDuration),
        ),
      if (!route.hasRecording) l10n.seacraftEnc_download_gpsOnly,
      if (route.hasRecording && route.hasGps) l10n.seacraftEnc_download_withGps,
      if (controller.isImported(route)) l10n.seacraftEnc_download_imported,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: ValueKey('enc-route-${route.number}'),
          enabled: route.hasRecording,
          leading: Checkbox(
            key: ValueKey('enc-route-check-${route.number}'),
            value: controller.selected.contains(route.number),
            onChanged: selectable && !controller.isDownloading
                ? (_) => controller.toggle(route.number)
                : null,
          ),
          title: Text(l10n.seacraftEnc_download_routeTitle(route.number)),
          subtitle: failure == null
              ? Text(details.join(' · '), style: muted)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(details.join(' · '), style: muted),
                    Text(
                      failure,
                      style: muted?.copyWith(color: theme.colorScheme.error),
                    ),
                  ],
                ),
          trailing: _status(context, l10n, download),
          onTap: selectable && !controller.isDownloading
              ? () => controller.toggle(route.number)
              : null,
        ),
        if (download?.status == EncRouteStatus.downloading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            child: LinearProgressIndicator(
              value: route.totalBytes == 0
                  ? null
                  : download!.received / route.totalBytes,
            ),
          ),
      ],
    );
  }

  Widget? _status(
    BuildContext context,
    AppLocalizations l10n,
    EncRouteDownload? download,
  ) {
    final theme = Theme.of(context);
    switch (download?.status) {
      case null:
        return null;
      case EncRouteStatus.waiting:
        return _Label(
          icon: Icons.schedule,
          text: l10n.seacraftEnc_download_waiting,
        );
      case EncRouteStatus.downloading:
        final percent = route.totalBytes == 0
            ? 0
            : (download!.received * 100 ~/ route.totalBytes);
        return _Label(
          icon: Icons.downloading,
          text: l10n.seacraftEnc_download_progress(percent),
        );
      case EncRouteStatus.ready:
        return FilledButton.tonal(
          key: ValueKey('enc-route-review-${route.number}'),
          onPressed: () => onReview(route),
          child: Text(l10n.seacraftEnc_download_review),
        );
      case EncRouteStatus.saved:
        return _Label(
          icon: Icons.check_circle_outline,
          text: l10n.seacraftEnc_download_saved,
        );
      case EncRouteStatus.failed:
        return _Label(
          icon: Icons.error_outline,
          text: l10n.seacraftEnc_download_failed,
          color: theme.colorScheme.error,
        );
    }
  }

  /// What the diver can do about a failed route, or null when there is
  /// nothing more to say than "Failed".
  static String? _failureText(AppLocalizations l10n, EncFailure? failure) =>
      switch (failure) {
        EncFailure.damaged => l10n.seacraftEnc_download_failedDamaged,
        EncFailure.noAnswer => l10n.seacraftEnc_download_failedNoAnswer,
        EncFailure.connectionLost => l10n.seacraftEnc_download_failedConnection,
        EncFailure.other || null => null,
      };

  static String _duration(AppLocalizations l10n, Duration duration) {
    final minutes = duration.inSeconds <= 60
        ? 1
        : (duration.inSeconds / 60).ceil();
    return minutes >= 60
        ? l10n.navTrack_list_durationHours(minutes ~/ 60, minutes % 60)
        : l10n.navTrack_list_durationMinutes(minutes);
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: color ?? theme.colorScheme.onSurfaceVariant,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: _statusIconSize, color: style?.color),
        const SizedBox(width: Spacing.s4),
        Text(text, style: style),
      ],
    );
  }
}
