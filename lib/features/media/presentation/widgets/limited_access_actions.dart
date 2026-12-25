import 'package:flutter/material.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/photo_access_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/widgets/first_tap_detector.dart';
import 'package:submersion/features/media/presentation/widgets/media_nav_arrows.dart';
import 'package:submersion/features/media/presentation/widgets/unavailable_media_placeholder.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Allow full access" and "Choose photo again", for a photo outside the
/// user's limited selection (media sync program spec 6.3). Each hands off
/// to the system, and [onChanged] fires once the user is back, so the
/// caller can look for the photo again.
class LimitedAccessActions extends ConsumerStatefulWidget {
  const LimitedAccessActions({
    super.key,
    required this.onChanged,
    this.overPhoto = false,
  });

  /// Called once the user is back from either action, whether or not it
  /// succeeded: they may have changed access in the meantime.
  final VoidCallback onChanged;

  /// On a full-size viewer page, whose own tap layer would take their taps
  /// otherwise (see [FirstTapDetector]).
  final bool overPhoto;

  @override
  ConsumerState<LimitedAccessActions> createState() =>
      _LimitedAccessActionsState();
}

class _LimitedAccessActionsState extends ConsumerState<LimitedAccessActions> {
  /// Armed while the user is in the system settings. Opening them returns at
  /// once, with the user still there, so the refresh waits for the app to
  /// come back to the foreground, once per trip.
  AppLifecycleListener? _returning;

  final _log = LoggerService.forClass(
    LimitedAccessActions,
    category: LogCategory.media,
  );

  @override
  void dispose() {
    _returning?.dispose();
    super.dispose();
  }

  void _disarm() {
    _returning?.dispose();
    _returning = null;
  }

  void _changed() {
    if (!mounted) return;
    // The shared gallery queries show the library as it was; a selection
    // changed under the same permission would stay invisible behind them.
    ref.read(assetResolutionServiceProvider).forgetGalleryQueries();
    widget.onChanged();
  }

  Future<void> _openSettings() async {
    _disarm();
    // Armed before the hand-off, so a quick return cannot slip past it.
    _returning = AppLifecycleListener(
      onResume: () {
        _disarm();
        _changed();
      },
    );
    try {
      await ref.read(photoAccessActionsProvider).openSettings();
    } on Object catch (e, stackTrace) {
      // The settings never opened, so there is no return to wait for.
      _log.warning('Could not open settings', error: e, stackTrace: stackTrace);
      _disarm();
      _changed();
    }
  }

  Future<void> _chooseMorePhotos() async {
    try {
      // Returns when the selection sheet closes.
      await ref.read(photoAccessActionsProvider).chooseMorePhotos();
    } on Object catch (e, stackTrace) {
      // An OS without the limited-selection sheet, or a platform channel
      // failure. The buttons are an offer; a failure is logged, not shown.
      _log.warning(
        'Could not open the photo selection',
        error: e,
        stackTrace: stackTrace,
      );
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        _button(l10n.media_limitedAccess_allowFullAccess, _openSettings),
        _button(l10n.media_limitedAccess_choosePhotoAgain, _chooseMorePhotos),
      ],
    );
  }

  Widget _button(String label, VoidCallback onPressed) {
    final button = TextButton(
      onPressed: onPressed,
      child: Text(label, textAlign: TextAlign.center),
    );
    return widget.overPhoto
        ? FirstTapDetector(
            onTap: onPressed,
            excludeFromSemantics: true,
            child: button,
          )
        : button;
  }
}

/// A full-size viewer page for a photo outside the user's limited selection:
/// what is wrong, with the ways back right below it. In the middle of the
/// page, since the viewers lay their date and tags over its bottom edge, and
/// between their arrows.
class LimitedAccessPage extends StatelessWidget {
  const LimitedAccessPage({
    super.key,
    required this.data,
    required this.onChanged,
  });

  final UnavailableData data;

  /// As [LimitedAccessActions.onChanged].
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    alignment: Alignment.center,
    child: SafeArea(
      minimum: const EdgeInsets.symmetric(vertical: Spacing.s8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MediaNavArrows.reach),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: Spacing.s8,
          children: [
            UnavailableMediaMessage(data: data),
            LimitedAccessActions(onChanged: onChanged, overPhoto: true),
          ],
        ),
      ),
    ),
  );
}
