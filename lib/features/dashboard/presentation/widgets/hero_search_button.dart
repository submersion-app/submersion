import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:submersion/core/accessibility/app_shortcuts.dart';
import 'package:submersion/core/accessibility/shortcut_registry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/global_search_location.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/features/global_search/presentation/providers/global_search_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Global search from the welcome banner on desktop: a magnifying glass by
/// the logo at every width (issue #5475). It opens the same page as the nav
/// entry and Cmd/Ctrl+F, with the caret in its field, and its tooltip names
/// that shortcut where there is a keyboard.
class HeroSearchButton extends ConsumerWidget {
  const HeroSearchButton({super.key});

  /// Faint white glass, with no outline, so the button sits as quietly as
  /// the stats beside it (issue #5258).
  static const Color fill = Color(0x24FFFFFF);

  /// The glass: the stats' 85% white.
  static const Color iconColor = Color(0xD9FFFFFF);

  static const double _size = 44;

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = context.l10n.dashboard_hero_search;
    final shortcut = shortcutLabel(defaultTargetPlatform);
    return IconButton(
      tooltip: shortcut == null
          ? label
          : context.l10n.dashboard_hero_searchWithShortcut(label, shortcut),
      onPressed: () {
        ref.read(globalSearchFocusPendingProvider.notifier).state = true;
        context.pushOrReturnTo(kGlobalSearchLocation);
      },
      style: IconButton.styleFrom(
        backgroundColor: fill,
        minimumSize: const Size.square(_size),
        fixedSize: const Size.square(_size),
      ),
      icon: const Icon(Icons.search, color: iconColor),
    );
  }
}
