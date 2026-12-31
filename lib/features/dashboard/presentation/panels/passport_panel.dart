import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/certification_title_l10n.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/diver_passport/presentation/passport_card_numbers.dart';
import 'package:submersion/features/diver_passport/presentation/providers/diver_passport_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The certifications and specialties in the diver's passport, each opening
/// its own page; the rest of the panel opens the passport.
///
/// It shows every card, so its row grows with the list (see
/// `HomePanelSpec.growsWithContent`), and builds nothing without any.
class PassportPanel extends ConsumerWidget {
  const PassportPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(passportCertificationsProvider).value;
    if (cards == null || cards.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final count = cards.levels.length + cards.specialties.length;
    return HomePanel(
      icon: Icons.badge_outlined,
      accentKey: HomeAccentKeys.courses,
      title: l10n.diverPassport_title,
      semanticsValue: '$count',
      onTap: () => context.push('/settings/diver-profile/passport'),
      fit: HomePanelFit.clip,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: Spacing.s8,
        children: [
          if (cards.levels.isNotEmpty)
            _Group(title: l10n.nav_certifications, cards: cards.levels),
          if (cards.specialties.isNotEmpty)
            _Group(
              title: l10n.certifications_edit_group_specialties,
              cards: cards.specialties,
            ),
        ],
      ),
    );
  }
}

/// A headed list of cards, in as many columns as the panel has room for.
class _Group extends ConsumerWidget {
  final String title;
  final List<Certification> cards;

  const _Group({required this.title, required this.cards});

  /// The narrowest a card gets, at normal text size, before a column goes.
  static const double _minCardWidth = 280;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final catalog = ref.watch(certificationCatalogSyncProvider);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = math.max(
              1,
              (width + Spacing.s12) ~/ (_minCardWidth * scale + Spacing.s12),
            );
            final cardWidth = (width - Spacing.s12 * (columns - 1)) / columns;
            return Wrap(
              spacing: Spacing.s12,
              children: [
                for (final card in cards)
                  SizedBox(
                    key: ValueKey(card.id),
                    width: cardWidth,
                    child: _CardRow(certification: card, catalog: catalog),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// One card: the agency's logo, then the title, the agency, the card numbers
/// with the issue date, and the expiry once it has passed or is near.
class _CardRow extends ConsumerWidget {
  final Certification certification;
  final CertificationCatalog catalog;

  const _CardRow({required this.certification, required this.catalog});

  static const double _logoSize = 40;

  /// How near an expiry is worth a word, as in the certification list.
  static const int _expiringDays = 90;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final issued = certification.issueDate;
    final facts = [
      ...passportCardNumberLines(certification, l10n, catalog),
      if (issued != null)
        l10n.certifications_currency_anchor_cardIssue(units.formatDate(issued)),
    ].join(' · ');
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => context.push('/certifications/${certification.id}'),
          borderRadius: BorderRadius.circular(Radii.r8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Spacing.s12,
              children: [
                AgencyLogoTile(
                  agency: catalog.agency(certification.agency),
                  width: _logoSize,
                  height: _logoSize,
                  radius: Radii.r8,
                  badgeFontSize: 10,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        certificationTitleL10n(
                          certification,
                          l10n,
                          catalog: catalog,
                        ),
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        certificationCredentialsLineL10n(
                          certification,
                          l10n,
                          catalog: catalog,
                        ),
                        style: muted,
                      ),
                      if (facts.isNotEmpty) Text(facts, style: muted),
                      ?_expiry(context, units),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _expiry(BuildContext context, UnitFormatter units) {
    final date = certification.expiryDate;
    if (date == null) return null;
    final expired = certification.isExpired;
    if (!expired && !certification.expiresWithin(_expiringDays)) return null;
    final l10n = context.l10n;
    final status = StatusColors.of(context);
    final day = units.formatDate(date);
    return Row(
      spacing: Spacing.s4,
      children: [
        Icon(
          expired ? Icons.event_busy : Icons.schedule,
          size: Spacing.s16,
          color: (expired ? status.alert : status.warn).accent,
        ),
        Flexible(
          child: Text(
            expired
                ? l10n.certifications_detail_status_expiredOn(day)
                : l10n.certifications_detail_status_expiresOn(day),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
