import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/widgets/diver_switcher_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';

/// The active diver's switcher in Home's hero band, just left of the logo:
/// the avatar alone on a phone, or with [showName] a pill holding the avatar
/// and the diver's full name, tappable to switch diver.
///
/// Shown with any number of profiles (#4985): one tap behaviour whatever the
/// count, and the switcher sheet's Add new diver row is the way to a second
/// profile. A small swap badge (or, with the name, a drop-down mark) marks it
/// as a control rather than decoration. The widget owns the gap to what
/// precedes it, so it collapses to nothing when there is no diver to show.
class HeroDiverAvatar extends ConsumerWidget {
  /// Draws the diver's full name beside the avatar, for wide screens.
  final bool showName;

  const HeroDiverAvatar({this.showName = false, super.key});

  /// The widest the name is drawn before it ellipsizes, so a long name never
  /// crowds the status lights out of the row.
  static const double maxNameWidth = 200;

  /// Touch target. The visual avatar is smaller ([_radius] * 2) so the
  /// band's row keeps room for the lights on a 390-wide phone; the
  /// difference is transparent hit area.
  static const double tapSize = 44;
  static const double _radius = 18;
  static const double _badgeSize = 16;
  static const double _gap = 8;

  /// Darkest tone of the ocean gradient; the badge glyph and its ring use it
  /// so the white disc reads on both the light (cyan) and dark (navy) hero.
  static const Color _oceanDeep = Color(0xFF0B2540);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `value`, not the project's `valueOrNull` polyfill: switching diver
    // re-runs the provider through its watched id, and the polyfill returns
    // null for that reload, which would blank the avatar for a frame or two.
    // `value` keeps the previous diver until the new one has loaded.
    final diverAsync = ref.watch(dashboardDiverProvider);
    final diver = diverAsync.value;
    // Reserve the slot on first load so the row does not jump right when
    // the avatar lands. With no diver to show (none stored, or a load
    // that failed, even one Riverpod is retrying) the slot collapses.
    if (diver == null) {
      return diverAsync.isLoading && !diverAsync.hasError
          ? const SizedBox(width: tapSize + _gap, height: tapSize)
          : const SizedBox.shrink();
    }

    final label = context.l10n.settings_profileHub_switchDiver;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: _gap),
      child: showName
          ? _pill(context, diver, label)
          : _button(context, diver, label),
    );
  }

  /// The avatar and the full name in a pill outlined on the ocean, with a
  /// drop-down mark: one 44-point-high tap target that opens the switcher.
  Widget _pill(BuildContext context, Diver diver, String label) {
    final theme = Theme.of(context);
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: () => showDiverSwitcherSheet(context),
        borderRadius: BorderRadius.circular(tapSize / 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: tapSize),
          child: Center(
            child: Container(
              padding: const EdgeInsetsDirectional.fromSTEB(3, 3, 6, 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProfileAvatar(
                    photo: diver.photo,
                    initials: diver.initials,
                    radius: 14,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    foregroundColor: Colors.white,
                    textStyle: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: maxNameWidth),
                    child: Text(
                      diver.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.arrow_drop_down,
                    size: 20,
                    color: Colors.white,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, Diver diver, String label) {
    return IconButton(
      tooltip: label,
      onPressed: () => showDiverSwitcherSheet(context),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(tapSize),
        fixedSize: const Size.square(tapSize),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          ProfileAvatar(
            photo: diver.photo,
            initials: diver.initials,
            radius: _radius,
            backgroundColor: Colors.white.withValues(alpha: 0.18),
            foregroundColor: Colors.white,
            ringColor: Colors.white.withValues(alpha: 0.7),
            textStyle: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: _badgeSize,
              height: _badgeSize,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: _oceanDeep, width: 1.5),
              ),
              child: const Icon(Icons.swap_horiz, size: 10, color: _oceanDeep),
            ),
          ),
        ],
      ),
    );
  }
}
