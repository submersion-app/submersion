import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:submersion/core/accessibility/app_shortcuts.dart';
import 'package:submersion/core/accessibility/shortcut_registry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/global_search_location.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/features/global_search/presentation/providers/global_search_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Global search from the welcome banner on desktop: a pill naming what it
/// finds, with the keyboard shortcut where there is a keyboard, or a search
/// icon where the banner has no room for the pill. Either opens the same
/// page as the nav entry and Cmd/Ctrl+F, with the caret in its field.
class HeroSearchButton extends ConsumerWidget {
  /// The icon alone, whatever the room.
  final bool compact;

  const HeroSearchButton({this.compact = false, super.key});

  /// Narrower than this, the pill would cut its label short: the icon shows.
  static const double pillMinWidth = 240;

  /// The pill's widest, so it reads as a field and not a bar: room for its
  /// label and the Cmd+F hint, and no more (it was 440, issue #5258).
  static const double pillMaxWidth = 300;

  /// Faint white glass, with no outline, so the pill sits as quietly as the
  /// stats beside it (issue #5258). Its label reads at about 2.1:1 on the
  /// light ocean's brightest stop, under the 4.5:1 the UI conventions ask
  /// for: a choice the maintainer made knowing that number.
  /// The dark ocean clears 4.5:1.
  static const Color pillFill = Color(0x24FFFFFF);

  /// The label, icon and hint: the stats' 85% white.
  static const Color labelColor = Color(0xD9FFFFFF);

  /// The pill's drawn height, inside a [_tapHeight] band that answers taps
  /// so it stays as easy to hit as before.
  static const double _pillHeight = 36;
  static const double _tapHeight = 44;

  /// The Cmd/Ctrl+F hint for [platform], or null where a keyboard is not a
  /// given (phones and tablets).
  static String? shortcutLabel(TargetPlatform platform) {
    final mac = platform == TargetPlatform.macOS;
    if (!mac &&
        platform != TargetPlatform.windows &&
        platform != TargetPlatform.linux) {
      return null;
    }
    return ShortcutEntry(
      label: '',
      category: '',
      activator: SingleActivator(
        AppShortcuts.globalSearchKey,
        meta: mac,
        control: !mac,
      ),
    ).displayKey(platform);
  }

  void _open(BuildContext context, WidgetRef ref) {
    ref.read(globalSearchFocusPendingProvider.notifier).state = true;
    context.pushOrReturnTo(kGlobalSearchLocation);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = context.l10n.dashboard_hero_search;
    if (compact) return _icon(context, ref, label);
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < pillMinWidth
          ? _icon(context, ref, label)
          : _pill(context, ref, label),
    );
  }

  Widget _icon(BuildContext context, WidgetRef ref, String label) => IconButton(
    tooltip: label,
    onPressed: () => _open(context, ref),
    style: IconButton.styleFrom(
      backgroundColor: pillFill,
      minimumSize: const Size.square(_tapHeight),
    ),
    icon: const Icon(Icons.search, color: labelColor),
  );

  Widget _pill(BuildContext context, WidgetRef ref, String label) {
    final theme = Theme.of(context);
    final shortcut = shortcutLabel(defaultTargetPlatform);
    void open() => _open(context, ref);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: pillMaxWidth),
      child: Semantics(
        button: true,
        label: label,
        // The whole band answers a tap, the pill's ripple only the pill. The
        // pill's InkWell gives the button its tap and focus actions, so the
        // band adds none of its own.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: open,
          child: SizedBox(
            height: _tapHeight,
            child: Center(
              child: SizedBox(
                height: _pillHeight,
                child: Material(
                  color: pillFill,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: open,
                    // The label is spoken once, by the button above.
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search,
                              size: 18,
                              color: labelColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: labelColor,
                                ),
                              ),
                            ),
                            if (shortcut != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                shortcut,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
