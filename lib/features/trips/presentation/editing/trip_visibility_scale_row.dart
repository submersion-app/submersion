import 'package:flutter/material.dart';

import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/visibility_scale_picker.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The trip header's Visibility scale row (issue #5543): what the trip's
/// dives are rated on, "Use my default" or a preset, picked from the same
/// list Settings shows, with Custom typed in the same form.
class TripVisibilityScaleRow extends ConsumerWidget {
  const TripVisibilityScaleRow({super.key, required this.session});

  final EditSession<Trip> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final choice = session.valueOf(tripVisibilityScaleField);
        return ListTile(
          key: const Key('trip-edit-visibility-scale'),
          leading: const Icon(Icons.visibility_outlined),
          title: Text(l10n.trips_edit_label_visibilityScale),
          subtitle: Text(tripVisibilityChoiceLabel(l10n, choice.preset)),
          trailing: const Icon(Icons.edit),
          contentPadding: EdgeInsets.zero,
          onTap: () => _pick(context, ref, choice),
        );
      },
    );
  }

  void _pick(
    BuildContext context,
    WidgetRef ref,
    TripVisibilityScaleChoice choice,
  ) {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // The explained list is taller than a landscape phone.
        scrollable: true,
        title: Text(l10n.trips_edit_label_visibilityScale),
        content: VisibilityScalePresetList(
          selected: choice.preset,
          units: UnitFormatter(settings),
          custom: _retained(choice),
          intro: l10n.trips_visibilityScale_intro,
          inheritRow: (
            title: l10n.trips_visibilityScale_useDefault,
            subtitle: l10n.trips_visibilityScale_useDefaultSubtitle,
          ),
          onSelected: (preset) {
            Navigator.of(dialogContext).pop();
            if (preset == VisibilityScalePreset.custom) {
              _pickCustom(context, settings, choice);
              return;
            }
            session.set(tripVisibilityScaleField, (
              preset: preset,
              excellentM: choice.excellentM,
              goodM: choice.goodM,
              moderateM: choice.moderateM,
            ));
          },
        ),
      ),
    );
  }

  /// The Custom form, seeded from the trip's kept thresholds, else from
  /// the diver's salt scale.
  void _pickCustom(
    BuildContext context,
    AppSettings settings,
    TripVisibilityScaleChoice choice,
  ) {
    final retained = _retained(choice);
    final seed = retained ?? settings.visibilityScales.salt;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(context.l10n.settings_visibilityScale_preset_custom),
        content: CustomVisibilityScaleForm(
          initial: seed,
          units: UnitFormatter(settings),
          wholeUnits: retained == null && isNamedVisibilityScale(seed),
          onCancel: () => Navigator.of(dialogContext).pop(),
          onSubmit: (scale) {
            session.set(tripVisibilityScaleField, (
              preset: VisibilityScalePreset.custom,
              excellentM: scale.excellentAtOrAboveM,
              goodM: scale.goodAtOrAboveM,
              moderateM: scale.moderateAtOrAboveM,
            ));
            Navigator.of(dialogContext).pop();
          },
        ),
      ),
    );
  }

  /// The trip's kept Custom thresholds, or null when incomplete or invalid.
  static VisibilityScale? _retained(TripVisibilityScaleChoice choice) {
    final (:excellentM, :goodM, :moderateM, preset: _) = choice;
    if (excellentM == null || goodM == null || moderateM == null) return null;
    final scale = VisibilityScale(
      excellentAtOrAboveM: excellentM,
      goodAtOrAboveM: goodM,
      moderateAtOrAboveM: moderateM,
    );
    return scale.isValid ? scale : null;
  }
}

/// The name of a trip's visibility scale choice: a preset's, or
/// "Use my default" for none.
String tripVisibilityChoiceLabel(
  AppLocalizations l10n,
  VisibilityScalePreset? preset,
) => preset == null
    ? l10n.trips_visibilityScale_useDefault
    : visibilityPresetLabel(l10n, preset);
