import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_value_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/visibility_scale_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const String kVisibilityScalesRoute = '/settings/visibility-scales';

/// A visibility scale per water type (issue #5212): ten metres is excellent
/// in a lake and middling in the sea, so salt, fresh and brackish water each
/// have their own. Fresh and brackish follow salt until set.
class VisibilityScalesPage extends ConsumerWidget {
  const VisibilityScalesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    // Only what the rows show, so an unrelated settings edit does not
    // rebuild the page.
    final shown = ref.watch(
      settingsProvider.select(
        (s) => (
          scales: s.visibilityScales,
          salt: _appliedPreset(s, WaterType.salt),
          fresh: _appliedPreset(s, WaterType.fresh),
          brackish: _appliedPreset(s, WaterType.brackish),
        ),
      ),
    );
    final scales = shown.scales;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_visibilityScales_title)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s16,
              Spacing.s16,
              Spacing.s8,
            ),
            child: Text(
              l10n.settings_visibilityScales_intro,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final water in WaterType.values)
            Builder(
              builder: (context) {
                final preset = switch (water) {
                  WaterType.salt => shown.salt,
                  WaterType.fresh => shown.fresh,
                  WaterType.brackish => shown.brackish,
                };
                final scale = scales.forWaterType(water);
                return SettingsValueTile(
                  key: ValueKey('visibility_scale_${water.name}'),
                  title: water.localizedName(l10n),
                  subtitle: preset == null
                      ? l10n.settings_visibilityScale_usesSalt
                      : _bandLines(
                          visibilityScaleBandLabels(
                            scale,
                            l10n,
                            units,
                            wholeUnits: preset != VisibilityScalePreset.custom,
                          ),
                        ),
                  value: preset == null
                      ? l10n.settings_visibilityScale_sameAsSalt
                      : visibilityPresetLabel(l10n, preset),
                  onTap: () => showVisibilityScalePicker(
                    context,
                    ref,
                    ref.read(settingsProvider),
                    waterType: water,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// [water]'s preset as applied. A custom fresh or brackish scale whose
/// thresholds are missing or out of order applies the salt scale, so it
/// reads as Same as salt (null), the scale that applies.
VisibilityScalePreset? _appliedPreset(AppSettings settings, WaterType water) {
  final stored = visibilityPresetFor(settings, water);
  final broken =
      water != WaterType.salt &&
      stored == VisibilityScalePreset.custom &&
      retainedCustomVisibilityScale(settings, waterType: water) == null;
  return broken ? null : stored;
}

/// The four bands as two lines, Excellent and Good over Moderate and Poor,
/// as the picker lays them out. Each band's own spaces are non-breaking, so
/// a narrow row breaks only between bands, never inside one ("Poor under" /
/// "2 m").
String _bandLines(List<String> labels) {
  String keep(String label) => label.replaceAll(' ', '\u00a0');
  return '${keep(labels[0])} · ${keep(labels[1])}\n'
      '${keep(labels[2])} · ${keep(labels[3])}';
}
