import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_card_ids.dart';
import 'package:submersion/features/diver_passport/presentation/providers/diver_passport_providers.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_label.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/equipment/domain/services/equipment_usage_builder.dart';
import 'package:submersion/features/equipment/presentation/widgets/exposure_usage_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

/// The data page's top: the passport photo beside the name, highest level
/// and last dive, over the logbook's totals.
class PassportIdentity extends ConsumerWidget {
  final DiverPassport passport;

  /// The highest level held with each agency, as it reads; empty with none.
  final List<String> highestLevels;

  const PassportIdentity({
    super.key,
    required this.passport,
    required this.highestLevels,
  });

  /// Narrower than this, at normal text size, the fields sit under the photo.
  static const double _besidePhotoWidth = 300;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final diver = passport.diver;
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Spacing.s12,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Spacing.s8,
          children: [
            Expanded(
              child: PassportField(
                label: passportLabel(context, (l) => l.buddyShare_name),
                value: diver.name,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            RecordCardPencil(
              cardTitle: PassportCardId.header.localizedDisplayName(
                context.l10n,
              ),
            ),
          ],
        ),
        if (highestLevels.isNotEmpty)
          PassportField(
            label: passportLabel(context, (l) => l.diverPassport_highestLevel),
            value: highestLevels.join('\n'),
          ),
        if (passport.lastDive case final lastDive?)
          PassportField(
            label: passportLabel(context, (l) => l.dashboard_key_lastDive),
            value:
                '${units.formatDate(lastDive)} · '
                '${lastDivedText(context.l10n, lastDivedAgo(lastDive: lastDive, today: passport.today))}',
          ),
      ],
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s16,
      children: [
        LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth >= _besidePhotoWidth * scale
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Spacing.s16,
                  children: [
                    _Photo(diver: diver),
                    Expanded(child: fields),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Spacing.s16,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _Photo(diver: diver),
                    ),
                    fields,
                  ],
                ),
        ),
        _Totals(passport: passport),
      ],
    );
  }
}

/// A rectangular passport photo, or the initials without one.
class _Photo extends StatelessWidget {
  final Diver diver;

  const _Photo({required this.diver});

  static const double _width = 112;
  static const double _height = 144;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initials = Center(
      child: Text(
        diver.initials,
        style: theme.textTheme.headlineMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final photo = diver.photo;
    return Container(
      width: _width,
      height: _height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: photo == null
          ? initials
          : Image.memory(
              photo,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => initials,
            ),
    );
  }
}

class _Totals extends StatelessWidget {
  final DiverPassport passport;

  const _Totals({required this.passport});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final totals = passport.totals;
    final value = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.bold,
    );
    final rule = BorderSide(color: theme.colorScheme.outlineVariant);
    final breakdown = [
      if (totals.hasPriorDives)
        l10n.insights_priorBreakdown(
          '${totals.loggedDives}',
          '${totals.priorDives}',
        ),
      if (totals.hasPriorTime)
        l10n.insights_priorBreakdown(
          totals.loggedTimeFormatted,
          totals.priorTimeFormatted,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s4,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: rule, bottom: rule),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: Spacing.s16,
              runSpacing: Spacing.s8,
              children: [
                PassportField(
                  label: passportLabel(
                    context,
                    (l) => l.dashboard_hero_statDives,
                  ),
                  value: '${totals.combinedDives}',
                  style: value,
                ),
                PassportField(
                  label: passportLabel(
                    context,
                    (l) => l.insights_focus_metric_bottomTime,
                  ),
                  value: totals.combinedTimeFormatted,
                  style: value,
                ),
                PassportField(
                  label: passportLabel(
                    context,
                    (l) => l.dashboard_hero_statSites,
                  ),
                  value: '${passport.siteCount}',
                  style: value,
                ),
              ],
            ),
          ),
        ),
        for (final line in breakdown)
          Text(line, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
