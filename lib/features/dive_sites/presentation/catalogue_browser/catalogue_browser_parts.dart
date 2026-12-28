import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens a record from a browse list. [ownSiteId] is the diver's site
/// that stands for it, when they have one.
typedef CatalogueRecordOpener =
    void Function(CatalogueBrowseRecord record, String? ownSiteId);

/// A line naming the section and how many records are listed.
class CatalogueCountLine extends StatelessWidget {
  const CatalogueCountLine({
    super.key,
    required this.section,
    required this.count,
  });

  final CatalogueSection section;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(
        l10n.siteCatalogue_sectionCount(
          catalogueSectionLabel(l10n, section),
          localeNumberFormat().format(count),
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A short message in place of a list.
class CatalogueBrowserMessage extends StatelessWidget {
  const CatalogueBrowserMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

/// The least height a level of the browser is laid out in: its field, its
/// chips on two lines, and a couple of rows.
const double kCatalogueLevelMinHeight = 280;

/// A level of the browser (a field, and chips or a count line, over a
/// list) in a window that may be too short for it: a phone held sideways
/// with the keyboard up, or a window dragged very short.
///
/// With less than [kCatalogueLevelMinHeight] the level keeps that height
/// and scrolls as a whole, so the list under the field can still be
/// reached. With more it fills the window and only its list scrolls.
class CatalogueShortWindow extends StatelessWidget {
  const CatalogueShortWindow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight;
      if (!room.isFinite) return child;
      final short = room < kCatalogueLevelMinHeight;
      // One tree either way, so the level keeps its state (what was typed,
      // where its list was scrolled) when the keyboard comes and goes.
      return SingleChildScrollView(
        // The level's own list is the page's primary scrollable.
        primary: false,
        physics: short ? null : const NeverScrollableScrollPhysics(),
        child: SizedBox(
          height: short ? kCatalogueLevelMinHeight : room,
          child: child,
        ),
      );
    },
  );
}
