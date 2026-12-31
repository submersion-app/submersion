import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_edit_routes.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_label.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_stamp.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A titled page area of certification stamps, each opening its own page,
/// where it is edited, and a button that adds one.
class PassportStampSection extends ConsumerStatefulWidget {
  final String title;
  final List<Certification> certifications;

  /// How many stamps show before the rest are asked for; null shows all.
  final int? limit;

  const PassportStampSection({
    super.key,
    required this.title,
    required this.certifications,
    this.limit,
  });

  @override
  ConsumerState<PassportStampSection> createState() =>
      _PassportStampSectionState();
}

class _PassportStampSectionState extends ConsumerState<PassportStampSection> {
  bool _showAll = false;

  /// The narrowest a stamp gets, at normal text size, before a column goes.
  static const double _minStampWidth = 140;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = widget.certifications;
    final limit = widget.limit;
    final shown = limit == null || _showAll || all.length <= limit
        ? all
        : all.sublist(0, limit);
    final catalog = ref.watch(certificationCatalogSyncProvider);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s8,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  widget.title.toUpperCase(),
                  style: passportLabelStyle(context),
                ),
              ),
            ),
            if (offersLogbookChanges)
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: l10n.certifications_list_fab_addCertification,
                onPressed: () => openNewCertification(context),
              ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = math.max(
              1,
              (width + Spacing.s12) ~/ (_minStampWidth * scale + Spacing.s12),
            );
            final stampWidth = (width - Spacing.s12 * (columns - 1)) / columns;
            return Wrap(
              spacing: Spacing.s12,
              runSpacing: Spacing.s16,
              children: [
                for (final (index, certification) in shown.indexed)
                  SizedBox(
                    width: stampWidth,
                    child: PassportStamp(
                      certification: certification,
                      catalog: catalog,
                      index: index,
                      onTap: () =>
                          context.push('/certifications/${certification.id}'),
                    ),
                  ),
              ],
            );
          },
        ),
        if (shown.length < all.length)
          TextButton(
            onPressed: () => setState(() => _showAll = true),
            child: Text(l10n.diverPassport_showAll(all.length)),
          ),
      ],
    );
  }
}
